import Foundation
import SwiftData
import Supabase
import TTDomain
import TTFoundation
import TTRepositoryInterfaces

/// Drains the local `MutationOutbox` to Supabase — the push half of sync. (Pull is a
/// separate concern, added once real auth exists to key it off.)
///
/// Design notes:
/// - **One mutation at a time, not a batch.** Upsert, acknowledge, next; stop (don't
///   throw) on the first failure so the next drain cycle retries from the same spot.
///   Acknowledging a whole batch when a middle item failed would silently drop an
///   earlier mutation forever, since `pending(limit:)` returns oldest-first per entity.
/// - **The server is the actual conflict-resolution backstop, not this engine.** Every
///   trip-scoped table has a `BEFORE INSERT OR UPDATE` trigger (`sync_row_guard`, added
///   in the `create_sync_guard_trigger` migration) that replicates
///   `RecordMetadata.mergeLastWriterWins` in SQL — a losing/stale push is silently
///   dropped server-side, never applied. This engine doesn't need to pre-check anything
///   before pushing.
public actor SupabaseSyncEngine {
    private let client: SupabaseClient
    private let outbox: any MutationOutbox
    private let modelContext: ModelContext
    private var isDraining = false
    private var isPulling = false

    public init(client: SupabaseClient, outbox: any MutationOutbox, modelContainer: ModelContainer) {
        self.client = client
        self.outbox = outbox
        self.modelContext = ModelContext(modelContainer)
    }

    public init(outbox: any MutationOutbox, modelContainer: ModelContainer) {
        self.init(
            client: SupabaseClient(
                supabaseURL: SupabaseConfig.projectURL,
                supabaseKey: SupabaseConfig.publishableKey
            ),
            outbox: outbox,
            modelContainer: modelContainer
        )
    }

    /// Drains everything currently pending. Safe to call repeatedly/concurrently (e.g.
    /// once on enqueue and once on a foreground timer both firing close together) — a
    /// call that arrives while another is already draining just returns immediately
    /// rather than running two drains in parallel against the same queue.
    public func push() async {
        guard !isDraining else { return }
        isDraining = true
        defer { isDraining = false }

        while true {
            guard let mutation = try? await outbox.pending(limit: 1).first else { break }
            do {
                try await pushOne(mutation)
                try await outbox.acknowledge([mutation.id])
            } catch {
                break
            }
        }
    }

    /// `nonisolated` because it touches only `client` (a `let` of `Sendable` type, safe to
    /// read off-actor) and none of the actor's own mutable state — which sidesteps a
    /// Swift 6 strict-concurrency wrinkle: `PostgrestResponse` isn't `Sendable`, so
    /// returning it across an actor-isolation boundary (as it would if this ran
    /// actor-isolated) doesn't type-check.
    private nonisolated func pushOne(_ mutation: Mutation) async throws {
        try await client
            .from(Self.tableName(for: mutation.entityKind))
            .upsert(Self.wireRow(for: mutation))
            .execute()
    }

    /// Which Postgres table a mutation's entity kind pushes to — mirrors the tables
    /// created in the `create_sync_tables` migration.
    static func tableName(for kind: EntityKind) -> String {
        switch kind {
        case .trip: "trips"
        case .membership: "memberships"
        case .traveler: "profiles"
        case .itineraryItem: "itinerary_items"
        case .suggestion: "suggestions"
        case .vote: "votes"
        case .comment: "comments"
        case .expense: "expenses"
        case .settlement: "settlements"
        case .chatMessage: "chat_messages"
        }
    }

    /// Builds the JSON row for a Supabase upsert from a `Mutation` — pure and
    /// network-free on purpose, so the one part of this file with real logic (which
    /// columns a given entity kind needs) is unit-testable without a live project.
    static func wireRow(for mutation: Mutation) -> JSONObject {
        var row: JSONObject = [
            "id": .string(mutation.entityID),
            "lamport": .integer(Int(mutation.lamport)),
            "last_modified_by": .string(mutation.lastModifiedBy),
        ]
        // `payload` is already SyncCoding-encoded JSON bytes — decode straight into
        // `AnyJSON` so it nests as a JSON object in the row, not a base64 string (which
        // is what encoding raw `Data` through a normal `Codable` path would produce).
        if let payloadJSON = try? JSONDecoder().decode(AnyJSON.self, from: mutation.payload) {
            row["payload"] = payloadJSON
        }
        if let tripID = mutation.tripID {
            row["trip_id"] = .string(tripID)
        }
        if let deletedAt = mutation.deletedAt {
            row["deleted_at"] = .string(SyncCoding.isoString(from: deletedAt))
        }
        for (column, value) in mutation.extraColumns {
            row[column] = .string(value)
        }
        return row
    }

    // MARK: - Pull

    /// Fetches everything changed since the last pull, across every entity kind, and
    /// merges it into the local store. No per-trip filtering is needed — Row Level
    /// Security already scopes every table to rows this signed-in user can see, so a
    /// plain "updated since my cursor" query returns exactly the right set.
    ///
    /// Applies changes by writing directly to `modelContext` (via `Mapping`, the same
    /// translation layer every repository uses) rather than going through a repository's
    /// public `upsert`, which would re-enqueue an outbox mutation for a write that only
    /// happened because of an incoming pull — an echo that would ping-pong forever
    /// (pulled → re-pushed → server bumps `updated_at` → pulled again → ...).
    ///
    /// Known simplification: this does not re-broadcast through each repository's own
    /// `StreamBroadcaster`, so a screen already open when a pull lands won't refresh
    /// live from it — only from the app's own local writes. It picks up the change on
    /// its next natural re-fetch (leaving and returning to the screen, or relaunch). Pull
    /// happens at natural transition points (foreground, trip open), not continuously, so
    /// this staleness window is already bounded by that cadence.
    public func pull() async {
        guard !isPulling else { return }
        isPulling = true
        defer { isPulling = false }

        for kind in EntityKind.allCases {
            await pull(kind: kind)
        }
    }

    private func pull(kind: EntityKind) async {
        do {
            let rows = try await fetchChangedRows(kind: kind)
            for row in rows {
                try? applyRemote(row, kind: kind)
            }
            if let latest = rows.last?.updatedAt {
                SyncCursorStore.setCursor(latest, for: kind)
            }
        } catch {
            // Best-effort per entity kind — one table failing to pull (e.g. a transient
            // network error) shouldn't block the others.
        }
    }

    /// `nonisolated` for the same reason `pushOne` is — `PostgrestResponse` isn't
    /// `Sendable`, so decoding it has to happen off-actor; only the already-`Sendable`
    /// decoded `[RemoteRow]` crosses back into actor-isolated code.
    private nonisolated func fetchChangedRows(kind: EntityKind) async throws -> [RemoteRow] {
        try await client
            .from(Self.tableName(for: kind))
            .select()
            .gt("updated_at", value: SyncCursorStore.cursor(for: kind))
            .order("updated_at", ascending: true)
            .execute()
            .value
    }

    private func applyRemote(_ row: RemoteRow, kind: EntityKind) throws {
        let payloadData = try JSONEncoder().encode(row.payload)

        switch kind {
        case .trip:
            let remote = try SyncCoding.decoder.decode(Trip.self, from: payloadData)
            try mergeAndSave(
                remote, id: remote.id.uuidString, merge: Trip.merge,
                fetch: { key in
                    var d = FetchDescriptor<TripEntity>(predicate: #Predicate { $0.tripID == key })
                    d.fetchLimit = 1
                    return try modelContext.fetch(d).first
                },
                decode: Mapping.trip(from:), apply: Mapping.apply, makeEntity: Mapping.entity(from:)
            )
        case .membership:
            let remote = try SyncCoding.decoder.decode(Membership.self, from: payloadData)
            try mergeAndSave(
                remote, id: remote.id.uuidString, merge: Membership.merge,
                fetch: { key in
                    var d = FetchDescriptor<MembershipEntity>(predicate: #Predicate { $0.membershipID == key })
                    d.fetchLimit = 1
                    return try modelContext.fetch(d).first
                },
                decode: Mapping.membership(from:), apply: Mapping.apply, makeEntity: Mapping.entity(from:)
            )
        case .traveler:
            let remote = try SyncCoding.decoder.decode(Traveler.self, from: payloadData)
            try mergeAndSave(
                remote, id: remote.id.uuidString, merge: Traveler.merge,
                fetch: { key in
                    var d = FetchDescriptor<TravelerEntity>(predicate: #Predicate { $0.travelerID == key })
                    d.fetchLimit = 1
                    return try modelContext.fetch(d).first
                },
                decode: Mapping.traveler(from:), apply: Mapping.apply, makeEntity: Mapping.entity(from:)
            )
        case .itineraryItem:
            let remote = try SyncCoding.decoder.decode(ItineraryItem.self, from: payloadData)
            try mergeAndSave(
                remote, id: remote.id.uuidString, merge: ItineraryItem.merge,
                fetch: { key in
                    var d = FetchDescriptor<ItineraryItemEntity>(predicate: #Predicate { $0.itemID == key })
                    d.fetchLimit = 1
                    return try modelContext.fetch(d).first
                },
                decode: Mapping.item(from:), apply: Mapping.apply, makeEntity: Mapping.entity(from:)
            )
        case .suggestion:
            let remote = try SyncCoding.decoder.decode(Suggestion.self, from: payloadData)
            try mergeAndSave(
                remote, id: remote.id.uuidString, merge: Suggestion.merge,
                fetch: { key in
                    var d = FetchDescriptor<SuggestionEntity>(predicate: #Predicate { $0.suggestionID == key })
                    d.fetchLimit = 1
                    return try modelContext.fetch(d).first
                },
                decode: Mapping.suggestion(from:), apply: Mapping.apply, makeEntity: Mapping.entity(from:)
            )
        case .vote:
            let remote = try SyncCoding.decoder.decode(Vote.self, from: payloadData)
            let tripID = row.tripID ?? ""
            try mergeAndSave(
                remote, id: remote.id.uuidString, merge: Vote.merge,
                fetch: { key in
                    var d = FetchDescriptor<VoteEntity>(predicate: #Predicate { $0.voteID == key })
                    d.fetchLimit = 1
                    return try modelContext.fetch(d).first
                },
                decode: Mapping.vote(from:), apply: Mapping.apply,
                makeEntity: { try Mapping.entity(from: $0, tripID: tripID) }
            )
        case .comment:
            let remote = try SyncCoding.decoder.decode(Comment.self, from: payloadData)
            let tripID = row.tripID ?? ""
            try mergeAndSave(
                remote, id: remote.id.uuidString, merge: Comment.merge,
                fetch: { key in
                    var d = FetchDescriptor<CommentEntity>(predicate: #Predicate { $0.commentID == key })
                    d.fetchLimit = 1
                    return try modelContext.fetch(d).first
                },
                decode: Mapping.comment(from:), apply: Mapping.apply,
                makeEntity: { try Mapping.entity(from: $0, tripID: tripID) }
            )
        case .expense:
            let remote = try SyncCoding.decoder.decode(Expense.self, from: payloadData)
            try mergeAndSave(
                remote, id: remote.id.uuidString, merge: Expense.merge,
                fetch: { key in
                    var d = FetchDescriptor<ExpenseEntity>(predicate: #Predicate { $0.expenseID == key })
                    d.fetchLimit = 1
                    return try modelContext.fetch(d).first
                },
                decode: Mapping.expense(from:), apply: Mapping.apply, makeEntity: Mapping.entity(from:)
            )
        case .settlement:
            let remote = try SyncCoding.decoder.decode(Settlement.self, from: payloadData)
            try mergeAndSave(
                remote, id: remote.id.uuidString, merge: Settlement.merge,
                fetch: { key in
                    var d = FetchDescriptor<SettlementEntity>(predicate: #Predicate { $0.settlementID == key })
                    d.fetchLimit = 1
                    return try modelContext.fetch(d).first
                },
                decode: Mapping.settlement(from:), apply: Mapping.apply, makeEntity: Mapping.entity(from:)
            )
        case .chatMessage:
            let remote = try SyncCoding.decoder.decode(ChatMessage.self, from: payloadData)
            try mergeAndSave(
                remote, id: remote.id.uuidString, merge: ChatMessage.merge,
                fetch: { key in
                    var d = FetchDescriptor<ChatMessageEntity>(predicate: #Predicate { $0.messageID == key })
                    d.fetchLimit = 1
                    return try modelContext.fetch(d).first
                },
                decode: Mapping.message(from:), apply: Mapping.apply, makeEntity: Mapping.entity(from:)
            )
        }

        try modelContext.save()
    }

    /// Shared shape every entity kind's pull-apply follows: fetch the existing local
    /// entity (if any), merge with the incoming remote value using the domain type's own
    /// pure `merge`, then either update the existing row or insert a new one — the exact
    /// same merge-on-conflict rule every repository's local `upsert` already follows, just
    /// without the outbox-enqueue step.
    private func mergeAndSave<Domain, Entity: PersistentModel>(
        _ remote: Domain, id: String, merge: (Domain, Domain) -> Domain,
        fetch: (String) throws -> Entity?,
        decode: (Entity) throws -> Domain, apply: (Domain, Entity) throws -> Void,
        makeEntity: (Domain) throws -> Entity
    ) throws {
        if let existing = try fetch(id) {
            let merged = merge(try decode(existing), remote)
            try apply(merged, existing)
        } else {
            modelContext.insert(try makeEntity(remote))
        }
    }
}

/// The shape of a row returned by a pull `select()` — every trip-scoped table's common
/// columns, plus `trip_id` where applicable (`nil` for `trips`/`profiles`, which don't
/// have that column).
private struct RemoteRow: Decodable, Sendable {
    let id: String
    let tripID: String?
    let payload: AnyJSON
    let lamport: Int
    let lastModifiedBy: String
    let deletedAt: String?
    let updatedAt: String

    enum CodingKeys: String, CodingKey {
        case id, payload, lamport
        case tripID = "trip_id"
        case lastModifiedBy = "last_modified_by"
        case deletedAt = "deleted_at"
        case updatedAt = "updated_at"
    }
}

/// Per-entity-kind "last pulled `updated_at`" cursors, so a pull only fetches what's
/// changed since the previous one. `UserDefaults` rather than a SwiftData table: this is
/// a device-local sync bookkeeping detail, not app data — it has no business being
/// backed up, synced, or visible to any repository.
private enum SyncCursorStore {
    private static func key(for kind: EntityKind) -> String { "tt.sync.cursor.\(kind.rawValue)" }

    static func cursor(for kind: EntityKind) -> String {
        UserDefaults.standard.string(forKey: key(for: kind)) ?? "1970-01-01T00:00:00.000Z"
    }

    static func setCursor(_ value: String, for kind: EntityKind) {
        UserDefaults.standard.set(value, forKey: key(for: kind))
    }
}
