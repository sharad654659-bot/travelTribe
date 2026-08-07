import Foundation
import Observation
import TTDomain
import TTFoundation
import TTItineraryEngine
import TTRepositoryInterfaces

// Pure view model — no SwiftUI. Backs the itinerary tab: the day-grouped agenda plus
// adding, editing, and removing items.

/// A flat, form-friendly item type. `ItineraryKind` carries associated details (flight
/// numbers, hotel names) that a simple add/edit form does not collect; this enum is the
/// pickable surface, and it maps to and from the richer domain kind.
public enum ItineraryItemType: String, Sendable, CaseIterable, Identifiable {
    case flight, hotel, carRental, cruise, train, activity, restaurant, shopping, attraction, freeTime

    public var id: String { rawValue }

    public init(kind: ItineraryKind) {
        switch kind {
        case .flight: self = .flight
        case .lodging: self = .hotel
        case .carRental: self = .carRental
        case .cruise: self = .cruise
        case .train: self = .train
        case .activity: self = .activity
        case .restaurant: self = .restaurant
        case .shopping: self = .shopping
        case .attraction: self = .attraction
        case .freeTime: self = .freeTime
        }
    }

    /// A domain kind for this type, with empty details. Used when a new item is created or
    /// an item's type is changed; existing details are preserved when the type is unchanged.
    public var defaultKind: ItineraryKind {
        switch self {
        case .flight: .flight(FlightDetails(airline: "", flightNumber: "", departureAirport: "", arrivalAirport: ""))
        case .hotel: .lodging(LodgingDetails(propertyName: ""))
        case .carRental: .carRental(TransportDetails(operatorName: ""))
        case .cruise: .cruise(TransportDetails(operatorName: ""))
        case .train: .train(TransportDetails(operatorName: ""))
        case .activity: .activity
        case .restaurant: .restaurant
        case .shopping: .shopping
        case .attraction: .attraction
        case .freeTime: .freeTime
        }
    }

    public var label: String { defaultKind.label }
    public var emoji: String { defaultKind.emoji }
}

/// The unsaved form of an itinerary item, for both adding and editing.
public struct ItineraryDraft: Sendable {
    public var id: ItineraryItemID
    public var tripID: TripID
    public var type: ItineraryItemType
    public var title: String
    public var day: CalendarDate
    public var startsAt: Date
    public var endsAt: Date?
    public var timeZoneID: String
    public var notes: String
    /// Tribe members taking part in this item.
    public var participants: [TravelerID]

    // Carried through on edit so unchanged details, cost, and provenance survive.
    var originalKind: ItineraryKind?
    var originalMetadata: RecordMetadata?
    var cost: Money?
    public var place: PlaceRef?
    var originSuggestionID: SuggestionID?

    public var isEditing: Bool { originalMetadata != nil }

    /// A blank draft for a new item on the given day.
    public init(
        tripID: TripID,
        day: CalendarDate,
        startsAt: Date,
        timeZoneID: String,
        type: ItineraryItemType = .activity
    ) {
        self.id = ItineraryItemID.generate()
        self.tripID = tripID
        self.type = type
        self.title = ""
        self.day = day
        self.startsAt = startsAt
        self.endsAt = startsAt.addingTimeInterval(3_600)
        self.timeZoneID = timeZoneID
        self.notes = ""
        self.participants = []
    }

    /// A draft pre-filled from an existing item, for editing.
    public init(editing item: ItineraryItem) {
        self.id = item.id
        self.tripID = item.tripID
        self.type = ItineraryItemType(kind: item.kind)
        self.title = item.title
        self.day = item.day
        self.startsAt = item.startsAt
        self.endsAt = item.endsAt
        self.timeZoneID = item.timeZoneID
        self.notes = item.notes
        self.participants = item.participants
        self.originalKind = item.kind
        self.originalMetadata = item.metadata
        self.cost = item.cost
        self.place = item.place
        self.originSuggestionID = item.originSuggestionID
    }

    /// Builds the domain item. `orderKey` is supplied by the model, which places the item
    /// at the right spot in time.
    func makeItem(orderKey: LexoRank, author: TravelerID, now: Date) -> ItineraryItem {
        // Keep the original rich kind (with its details) when the type has not changed.
        let kind: ItineraryKind
        if let originalKind, ItineraryItemType(kind: originalKind) == type {
            kind = originalKind
        } else {
            kind = type.defaultKind
        }

        var metadata = originalMetadata ?? RecordMetadata.created(by: author, at: now)
        if originalMetadata != nil { metadata.touch(by: author, at: now) }

        return ItineraryItem(
            id: id,
            tripID: tripID,
            kind: kind,
            title: title.trimmingCharacters(in: .whitespaces),
            startsAt: startsAt,
            endsAt: endsAt,
            timeZoneID: timeZoneID,
            day: day,
            place: place,
            cost: cost,
            notes: notes,
            participants: participants,
            orderKey: orderKey,
            originSuggestionID: originSuggestionID,
            metadata: metadata
        )
    }
}

/// Drives the itinerary tab: the grouped agenda, conflict flags, and mutations.
@Observable
@MainActor
public final class ItineraryModel {
    public private(set) var days: [ItineraryDay] = []
    public private(set) var conflictIDs: Set<ItineraryItemID> = []
    public private(set) var loaded = false
    public private(set) var errorMessage: String?

    private var items: [ItineraryItem] = []
    private let repo: any ItineraryRepository
    private let tripID: TripID
    private let author: TravelerID
    private let clock: any TTClock

    public init(
        repo: any ItineraryRepository,
        tripID: TripID,
        author: TravelerID,
        clock: any TTClock
    ) {
        self.repo = repo
        self.tripID = tripID
        self.author = author
        self.clock = clock
    }

    public func start() async {
        for await items in repo.observeItems(tripID: tripID) {
            present(items)
        }
    }

    public var isEmpty: Bool { days.allSatisfy(\.items.isEmpty) }

    // MARK: - Mutations

    /// Creates or updates an item, placing it at the correct position in time.
    public func save(_ draft: ItineraryDraft) async {
        guard !draft.title.trimmingCharacters(in: .whitespaces).isEmpty else {
            errorMessage = "Give this plan a title."
            return
        }
        // Place against the repository's authoritative list, not the local `items` cache:
        // the observation stream overwrites that cache with snapshots that can arrive a
        // step stale (a buffered initial `[]` or an intermediate value delivered late),
        // and computing an order key against a regressed cache drops a neighbour and
        // appends the new item at the end instead of slotting it in by time.
        let existing = (try? await repo.items(tripID: tripID)) ?? items
        let orderKey = orderKeyForTime(draft.startsAt, excluding: draft.id, among: existing)
        let item = draft.makeItem(orderKey: orderKey, author: author, now: clock.now)
        do {
            try await repo.upsert(item)
            applyLocally(item)
            errorMessage = nil
        } catch {
            errorMessage = "Couldn't save this plan."
        }
    }

    public func delete(_ id: ItineraryItemID) async {
        do {
            try await repo.softDelete(id: id, by: author, at: clock.now)
            if var item = items.first(where: { $0.id == id }) {
                item.metadata.markDeleted(by: author, at: clock.now)
                applyLocally(item)
            }
            errorMessage = nil
        } catch {
            errorMessage = "Couldn't remove this plan."
        }
    }

    // MARK: - Ordering

    /// A fractional order key that inserts an item at `startsAt` in the timeline, so the
    /// agenda stays time-ordered. Order keys stay monotonic with time because every insert
    /// and edit routes through here.
    private func orderKeyForTime(_ startsAt: Date, excluding: ItineraryItemID, among source: [ItineraryItem]) -> LexoRank {
        let sorted = source
            .filter { $0.id != excluding && !$0.metadata.isDeleted }
            .sorted { $0.startsAt < $1.startsAt }
        var lower: LexoRank?
        var upper: LexoRank?
        for item in sorted {
            if item.startsAt <= startsAt {
                lower = item.orderKey
            } else {
                upper = item.orderKey
                break
            }
        }
        return LexoRank.between(lower, upper)
    }

    // MARK: - Presentation

    private func present(_ items: [ItineraryItem]) {
        self.items = items
        loaded = true
        recompute()
    }

    /// Merges a single item into the local cache right after a successful write, so the
    /// agenda reflects it immediately rather than waiting for the observation stream to
    /// echo the write back (which lags a step). Order-key placement no longer relies on
    /// this — `save` reads the repository's authoritative list directly for that.
    private func applyLocally(_ item: ItineraryItem) {
        if let index = items.firstIndex(where: { $0.id == item.id }) {
            items[index] = item
        } else {
            items.append(item)
        }
        recompute()
    }

    private func recompute() {
        let live = items.filter { !$0.metadata.isDeleted }
        if let earliest = live.map(\.day).min(), let latest = live.map(\.day).max(),
           let range = CalendarDateRange(start: earliest, end: latest) {
            days = ItineraryOrganizer.groupByDay(items, across: range)
        } else {
            days = []
        }
        conflictIDs = Set(ConflictDetector.conflicts(in: items).flatMap { [$0.first, $0.second] })
    }
}
