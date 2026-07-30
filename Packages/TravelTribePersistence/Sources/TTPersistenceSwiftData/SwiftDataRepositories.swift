import Foundation
import SwiftData
import TTDomain
import TTFoundation
import TTRepositoryInterfaces

// `@ModelActor` gives each repository its own actor-isolated `ModelContext`. All fetching,
// mapping, and saving happens inside the actor; only pure domain VALUE types are returned,
// so nothing bound to the context ever escapes. That boundary is exactly what keeps the
// persistence layer swappable and Swift-6 data-race-safe.
//
// Change notification is delivered by re-fetching after each write and broadcasting to an
// AsyncStream — deliberately not SwiftData `@Query`, which would couple every SwiftUI view
// to SwiftData and defeat the repository abstraction.

@ModelActor
actor SwiftDataTripRepository: TripRepository {
    private let hub = StreamBroadcaster<[Trip]>()

    func trip(id: TripID) throws(RepositoryError) -> Trip? {
        do {
            let key = id.uuidString
            var descriptor = FetchDescriptor<TripEntity>(
                predicate: #Predicate { $0.tripID == key && !$0.isDeleted }
            )
            descriptor.fetchLimit = 1
            guard let entity = try modelContext.fetch(descriptor).first else { return nil }
            return try Mapping.trip(from: entity)
        } catch {
            throw .storageFailure(description: String(describing: error))
        }
    }

    func trips(matching query: TripQuery) throws(RepositoryError) -> [Trip] {
        do {
            return try fetchTrips(matching: query)
        } catch let error as RepositoryError {
            throw error
        } catch {
            throw .storageFailure(description: String(describing: error))
        }
    }

    func upsert(_ trip: Trip) throws(RepositoryError) {
        do {
            let key = trip.id.uuidString
            var descriptor = FetchDescriptor<TripEntity>(predicate: #Predicate { $0.tripID == key })
            descriptor.fetchLimit = 1
            if let existing = try modelContext.fetch(descriptor).first {
                // Merge, so a late stale copy cannot overwrite a newer one — the same rule
                // the in-memory reference repository follows.
                let merged = Trip.merge(try Mapping.trip(from: existing), trip)
                try Mapping.apply(merged, to: existing)
            } else {
                modelContext.insert(try Mapping.entity(from: trip))
            }
            try modelContext.save()
            broadcast()
        } catch {
            throw .storageFailure(description: String(describing: error))
        }
    }

    func softDelete(id: TripID, by author: TravelerID, at instant: Date) throws(RepositoryError) {
        do {
            let key = id.uuidString
            var descriptor = FetchDescriptor<TripEntity>(predicate: #Predicate { $0.tripID == key })
            descriptor.fetchLimit = 1
            guard let entity = try modelContext.fetch(descriptor).first else {
                throw RepositoryError.notFound
            }
            var trip = try Mapping.trip(from: entity)
            trip.metadata.markDeleted(by: author, at: instant)
            try Mapping.apply(trip, to: entity)
            try modelContext.save()
            broadcast()
        } catch let error as RepositoryError {
            throw error
        } catch {
            throw .storageFailure(description: String(describing: error))
        }
    }

    nonisolated func observeTrips(matching query: TripQuery) -> AsyncStream<[Trip]> {
        let stream = hub.stream()
        Task { await self.broadcast() }
        return stream
    }

    private func fetchTrips(matching query: TripQuery) throws -> [Trip] {
        let includeArchived = query.includeArchived
        let descriptor = FetchDescriptor<TripEntity>(
            predicate: #Predicate { entity in
                !entity.isDeleted && (includeArchived || !entity.isArchived)
            }
        )
        let entities = try modelContext.fetch(descriptor)
        var trips = try entities.map { try Mapping.trip(from: $0) }
        switch query.sort {
        case .startDateAscending:
            trips.sort { $0.dateRange.start < $1.dateRange.start }
        case .startDateDescending:
            trips.sort { $0.dateRange.start > $1.dateRange.start }
        case .nameAscending:
            trips.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
        return trips
    }

    private func broadcast() {
        let all = (try? fetchTrips(matching: TripQuery(includeArchived: true))) ?? []
        hub.broadcast(all)
    }
}

@ModelActor
actor SwiftDataExpenseRepository: ExpenseRepository {
    private let hub = StreamBroadcaster<TripLedger>()
    private var observedTrip: TripID?

    func expenses(tripID: TripID) throws(RepositoryError) -> [Expense] {
        do { return try fetchExpenses(tripID: tripID) }
        catch { throw .storageFailure(description: String(describing: error)) }
    }

    func settlements(tripID: TripID) throws(RepositoryError) -> [Settlement] {
        do { return try fetchSettlements(tripID: tripID) }
        catch { throw .storageFailure(description: String(describing: error)) }
    }

    func upsert(_ expense: Expense) throws(RepositoryError) {
        do {
            let key = expense.id.uuidString
            var descriptor = FetchDescriptor<ExpenseEntity>(predicate: #Predicate { $0.expenseID == key })
            descriptor.fetchLimit = 1
            if let existing = try modelContext.fetch(descriptor).first {
                let merged = Expense.merge(try Mapping.expense(from: existing), expense)
                try Mapping.apply(merged, to: existing)
            } else {
                modelContext.insert(try Mapping.entity(from: expense))
            }
            try modelContext.save()
            broadcast(expense.tripID)
        } catch {
            throw .storageFailure(description: String(describing: error))
        }
    }

    func upsert(_ settlement: Settlement) throws(RepositoryError) {
        do {
            let key = settlement.id.uuidString
            var descriptor = FetchDescriptor<SettlementEntity>(predicate: #Predicate { $0.settlementID == key })
            descriptor.fetchLimit = 1
            if let existing = try modelContext.fetch(descriptor).first {
                let merged = Settlement.merge(try Mapping.settlement(from: existing), settlement)
                try Mapping.apply(merged, to: existing)
            } else {
                modelContext.insert(try Mapping.entity(from: settlement))
            }
            try modelContext.save()
            broadcast(settlement.tripID)
        } catch {
            throw .storageFailure(description: String(describing: error))
        }
    }

    func softDeleteExpense(id: ExpenseID, by author: TravelerID, at instant: Date) throws(RepositoryError) {
        do {
            let key = id.uuidString
            var descriptor = FetchDescriptor<ExpenseEntity>(predicate: #Predicate { $0.expenseID == key })
            descriptor.fetchLimit = 1
            guard let entity = try modelContext.fetch(descriptor).first else {
                throw RepositoryError.notFound
            }
            var expense = try Mapping.expense(from: entity)
            expense.metadata.markDeleted(by: author, at: instant)
            try Mapping.apply(expense, to: entity)
            try modelContext.save()
            broadcast(expense.tripID)
        } catch let error as RepositoryError {
            throw error
        } catch {
            throw .storageFailure(description: String(describing: error))
        }
    }

    nonisolated func observeLedger(tripID: TripID) -> AsyncStream<TripLedger> {
        let stream = hub.stream()
        Task { await self.beginObserving(tripID) }
        return stream
    }

    private func beginObserving(_ tripID: TripID) {
        observedTrip = tripID
        broadcast(tripID)
    }

    private func fetchExpenses(tripID: TripID) throws -> [Expense] {
        let key = tripID.uuidString
        let descriptor = FetchDescriptor<ExpenseEntity>(
            predicate: #Predicate { $0.tripID == key && !$0.isDeleted }
        )
        return try modelContext.fetch(descriptor)
            .map { try Mapping.expense(from: $0) }
            .sorted { $0.id < $1.id }
    }

    private func fetchSettlements(tripID: TripID) throws -> [Settlement] {
        let key = tripID.uuidString
        let descriptor = FetchDescriptor<SettlementEntity>(
            predicate: #Predicate { $0.tripID == key && !$0.isDeleted }
        )
        return try modelContext.fetch(descriptor)
            .map { try Mapping.settlement(from: $0) }
            .sorted { $0.id < $1.id }
    }

    private func broadcast(_ tripID: TripID) {
        guard observedTrip == nil || observedTrip == tripID else { return }
        let ledger = TripLedger(
            tripID: tripID,
            expenses: (try? fetchExpenses(tripID: tripID)) ?? [],
            settlements: (try? fetchSettlements(tripID: tripID)) ?? []
        )
        hub.broadcast(ledger)
    }
}

@ModelActor
actor SwiftDataItineraryRepository: ItineraryRepository {
    private let hub = StreamBroadcaster<[ItineraryItem]>()
    private var observedTrip: TripID?

    func items(tripID: TripID) throws(RepositoryError) -> [ItineraryItem] {
        do { return try fetchItems(tripID: tripID) }
        catch { throw .storageFailure(description: String(describing: error)) }
    }

    func upsert(_ item: ItineraryItem) throws(RepositoryError) {
        do {
            try upsertOne(item)
            try modelContext.save()
            broadcast(item.tripID)
        } catch {
            throw .storageFailure(description: String(describing: error))
        }
    }

    func upsert(_ items: [ItineraryItem]) throws(RepositoryError) {
        do {
            for item in items { try upsertOne(item) }
            try modelContext.save()
            if let tripID = items.first?.tripID { broadcast(tripID) }
        } catch {
            throw .storageFailure(description: String(describing: error))
        }
    }

    func softDelete(id: ItineraryItemID, by author: TravelerID, at instant: Date) throws(RepositoryError) {
        do {
            let key = id.uuidString
            var descriptor = FetchDescriptor<ItineraryItemEntity>(predicate: #Predicate { $0.itemID == key })
            descriptor.fetchLimit = 1
            guard let entity = try modelContext.fetch(descriptor).first else {
                throw RepositoryError.notFound
            }
            var item = try Mapping.item(from: entity)
            item.metadata.markDeleted(by: author, at: instant)
            try Mapping.apply(item, to: entity)
            try modelContext.save()
            broadcast(item.tripID)
        } catch let error as RepositoryError {
            throw error
        } catch {
            throw .storageFailure(description: String(describing: error))
        }
    }

    nonisolated func observeItems(tripID: TripID) -> AsyncStream<[ItineraryItem]> {
        let stream = hub.stream()
        Task { await self.beginObserving(tripID) }
        return stream
    }

    private func beginObserving(_ tripID: TripID) {
        observedTrip = tripID
        broadcast(tripID)
    }

    private func upsertOne(_ item: ItineraryItem) throws {
        let key = item.id.uuidString
        var descriptor = FetchDescriptor<ItineraryItemEntity>(predicate: #Predicate { $0.itemID == key })
        descriptor.fetchLimit = 1
        if let existing = try modelContext.fetch(descriptor).first {
            let merged = ItineraryItem.merge(try Mapping.item(from: existing), item)
            try Mapping.apply(merged, to: existing)
        } else {
            modelContext.insert(try Mapping.entity(from: item))
        }
    }

    private func fetchItems(tripID: TripID) throws -> [ItineraryItem] {
        let key = tripID.uuidString
        let descriptor = FetchDescriptor<ItineraryItemEntity>(
            predicate: #Predicate { $0.tripID == key && !$0.isDeleted }
        )
        return try modelContext.fetch(descriptor)
            .map { try Mapping.item(from: $0) }
            .sorted { $0.orderKey < $1.orderKey }
    }

    private func broadcast(_ tripID: TripID) {
        guard observedTrip == nil || observedTrip == tripID else { return }
        hub.broadcast((try? fetchItems(tripID: tripID)) ?? [])
    }
}

@ModelActor
actor SwiftDataMembershipRepository: MembershipRepository {
    private let hub = StreamBroadcaster<[Membership]>()
    private var observedTrip: TripID?

    func members(tripID: TripID) throws(RepositoryError) -> [Membership] {
        do { return try fetchMembers(tripID: tripID) }
        catch { throw .storageFailure(description: String(describing: error)) }
    }

    func membership(tripID: TripID, travelerID: TravelerID) throws(RepositoryError) -> Membership? {
        do {
            return try fetchMembers(tripID: tripID).first { $0.travelerID == travelerID }
        } catch {
            throw .storageFailure(description: String(describing: error))
        }
    }

    func upsert(_ membership: Membership) throws(RepositoryError) {
        do {
            let key = membership.id.uuidString
            var descriptor = FetchDescriptor<MembershipEntity>(predicate: #Predicate { $0.membershipID == key })
            descriptor.fetchLimit = 1
            if let existing = try modelContext.fetch(descriptor).first {
                let merged = Membership.merge(try Mapping.membership(from: existing), membership)
                try Mapping.apply(merged, to: existing)
            } else {
                modelContext.insert(try Mapping.entity(from: membership))
            }
            try modelContext.save()
            broadcast(membership.tripID)
        } catch {
            throw .storageFailure(description: String(describing: error))
        }
    }

    func softDelete(id: MembershipID, by author: TravelerID, at instant: Date) throws(RepositoryError) {
        do {
            let key = id.uuidString
            var descriptor = FetchDescriptor<MembershipEntity>(predicate: #Predicate { $0.membershipID == key })
            descriptor.fetchLimit = 1
            guard let entity = try modelContext.fetch(descriptor).first else {
                throw RepositoryError.notFound
            }
            var membership = try Mapping.membership(from: entity)
            let tripID = membership.tripID
            membership.metadata.markDeleted(by: author, at: instant)
            try Mapping.apply(membership, to: entity)
            try modelContext.save()
            broadcast(tripID)
        } catch let error as RepositoryError {
            throw error
        } catch {
            throw .storageFailure(description: String(describing: error))
        }
    }

    nonisolated func observeMembers(tripID: TripID) -> AsyncStream<[Membership]> {
        let stream = hub.stream()
        Task { await self.beginObserving(tripID) }
        return stream
    }

    private func beginObserving(_ tripID: TripID) {
        observedTrip = tripID
        broadcast(tripID)
    }

    private func fetchMembers(tripID: TripID) throws -> [Membership] {
        let key = tripID.uuidString
        let descriptor = FetchDescriptor<MembershipEntity>(
            predicate: #Predicate { $0.tripID == key && !$0.isDeleted }
        )
        return try modelContext.fetch(descriptor)
            .map { try Mapping.membership(from: $0) }
            .sorted { $0.joinedAt < $1.joinedAt }
    }

    private func broadcast(_ tripID: TripID) {
        guard observedTrip == nil || observedTrip == tripID else { return }
        hub.broadcast((try? fetchMembers(tripID: tripID)) ?? [])
    }
}

@ModelActor
actor SwiftDataChatRepository: ChatRepository {
    private let hub = StreamBroadcaster<[ChatMessage]>()
    private var observedTrip: TripID?

    func messages(tripID: TripID) throws(RepositoryError) -> [ChatMessage] {
        do { return try fetchMessages(tripID: tripID) }
        catch { throw .storageFailure(description: String(describing: error)) }
    }

    func send(_ message: ChatMessage) throws(RepositoryError) {
        do {
            let key = message.id.uuidString
            var descriptor = FetchDescriptor<ChatMessageEntity>(predicate: #Predicate { $0.messageID == key })
            descriptor.fetchLimit = 1
            if let existing = try modelContext.fetch(descriptor).first {
                let merged = ChatMessage.merge(try Mapping.message(from: existing), message)
                try Mapping.apply(merged, to: existing)
            } else {
                modelContext.insert(try Mapping.entity(from: message))
            }
            try modelContext.save()
            broadcast(message.tripID)
        } catch {
            throw .storageFailure(description: String(describing: error))
        }
    }

    nonisolated func observeMessages(tripID: TripID) -> AsyncStream<[ChatMessage]> {
        let stream = hub.stream()
        Task { await self.beginObserving(tripID) }
        return stream
    }

    private func beginObserving(_ tripID: TripID) {
        observedTrip = tripID
        broadcast(tripID)
    }

    private func fetchMessages(tripID: TripID) throws -> [ChatMessage] {
        let key = tripID.uuidString
        var descriptor = FetchDescriptor<ChatMessageEntity>(
            predicate: #Predicate { $0.tripID == key && !$0.isDeleted },
            sortBy: [SortDescriptor(\.sentAt, order: .forward)]
        )
        descriptor.fetchLimit = 500
        return try modelContext.fetch(descriptor)
            .map { try Mapping.message(from: $0) }
            .sorted { ($0.sentAt, $0.id) < ($1.sentAt, $1.id) }
    }

    private func broadcast(_ tripID: TripID) {
        guard observedTrip == nil || observedTrip == tripID else { return }
        hub.broadcast((try? fetchMessages(tripID: tripID)) ?? [])
    }
}

@ModelActor
actor SwiftDataSuggestionRepository: SuggestionRepository {
    private let suggestionsHub = StreamBroadcaster<[Suggestion]>()
    private let votesHub = StreamBroadcaster<[Vote]>()
    private let commentsHub = StreamBroadcaster<[Comment]>()
    private var observedTrip: TripID?

    // MARK: Reads

    func suggestions(tripID: TripID) throws(RepositoryError) -> [Suggestion] {
        do { return try fetchSuggestions(tripID: tripID) }
        catch { throw .storageFailure(description: String(describing: error)) }
    }

    func votes(tripID: TripID) throws(RepositoryError) -> [Vote] {
        do { return try fetchVotes(tripID: tripID) }
        catch { throw .storageFailure(description: String(describing: error)) }
    }

    func comments(tripID: TripID) throws(RepositoryError) -> [Comment] {
        do { return try fetchComments(tripID: tripID) }
        catch { throw .storageFailure(description: String(describing: error)) }
    }

    // MARK: Writes

    func upsert(_ suggestion: Suggestion) throws(RepositoryError) {
        do {
            let key = suggestion.id.uuidString
            var descriptor = FetchDescriptor<SuggestionEntity>(predicate: #Predicate { $0.suggestionID == key })
            descriptor.fetchLimit = 1
            if let existing = try modelContext.fetch(descriptor).first {
                let merged = Suggestion.merge(try Mapping.suggestion(from: existing), suggestion)
                try Mapping.apply(merged, to: existing)
            } else {
                modelContext.insert(try Mapping.entity(from: suggestion))
            }
            try modelContext.save()
            broadcastSuggestions(suggestion.tripID)
        } catch {
            throw .storageFailure(description: String(describing: error))
        }
    }

    /// `Vote` carries no `tripID` of its own (it is inherently subordinate to a
    /// suggestion), so this looks the suggestion up first to denormalise its trip onto the
    /// vote row — the same trip-scoped read every other repository supports.
    func upsert(_ vote: Vote) throws(RepositoryError) {
        do {
            guard let tripIDString = try suggestionTripID(for: vote.suggestionID) else {
                throw RepositoryError.notFound
            }
            let key = vote.id.uuidString
            var descriptor = FetchDescriptor<VoteEntity>(predicate: #Predicate { $0.voteID == key })
            descriptor.fetchLimit = 1
            if let existing = try modelContext.fetch(descriptor).first {
                let merged = Vote.merge(try Mapping.vote(from: existing), vote)
                try Mapping.apply(merged, to: existing)
            } else {
                modelContext.insert(try Mapping.entity(from: vote, tripID: tripIDString))
            }
            try modelContext.save()
            if let tripID = TripID(uuidString: tripIDString) {
                broadcastVotes(tripID)
            }
        } catch let error as RepositoryError {
            throw error
        } catch {
            throw .storageFailure(description: String(describing: error))
        }
    }

    /// Same trip-resolution-via-suggestion story as `upsert(_ vote:)`.
    func upsert(_ comment: Comment) throws(RepositoryError) {
        do {
            guard let tripIDString = try suggestionTripID(for: comment.suggestionID) else {
                throw RepositoryError.notFound
            }
            let key = comment.id.uuidString
            var descriptor = FetchDescriptor<CommentEntity>(predicate: #Predicate { $0.commentID == key })
            descriptor.fetchLimit = 1
            if let existing = try modelContext.fetch(descriptor).first {
                let merged = Comment.merge(try Mapping.comment(from: existing), comment)
                try Mapping.apply(merged, to: existing)
            } else {
                modelContext.insert(try Mapping.entity(from: comment, tripID: tripIDString))
            }
            try modelContext.save()
            if let tripID = TripID(uuidString: tripIDString) {
                broadcastComments(tripID)
            }
        } catch let error as RepositoryError {
            throw error
        } catch {
            throw .storageFailure(description: String(describing: error))
        }
    }

    // MARK: Observation

    nonisolated func observeSuggestions(tripID: TripID) -> AsyncStream<[Suggestion]> {
        let stream = suggestionsHub.stream()
        Task { await self.beginObserving(tripID) }
        return stream
    }

    nonisolated func observeVotes(tripID: TripID) -> AsyncStream<[Vote]> {
        let stream = votesHub.stream()
        Task { await self.beginObserving(tripID) }
        return stream
    }

    nonisolated func observeComments(tripID: TripID) -> AsyncStream<[Comment]> {
        let stream = commentsHub.stream()
        Task { await self.beginObserving(tripID) }
        return stream
    }

    private func beginObserving(_ tripID: TripID) {
        observedTrip = tripID
        broadcastSuggestions(tripID)
        broadcastVotes(tripID)
        broadcastComments(tripID)
    }

    // MARK: Helpers

    private func suggestionTripID(for suggestionID: SuggestionID) throws -> String? {
        let key = suggestionID.uuidString
        var descriptor = FetchDescriptor<SuggestionEntity>(predicate: #Predicate { $0.suggestionID == key })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first?.tripID
    }

    private func fetchSuggestions(tripID: TripID) throws -> [Suggestion] {
        let key = tripID.uuidString
        let descriptor = FetchDescriptor<SuggestionEntity>(
            predicate: #Predicate { $0.tripID == key && !$0.isDeleted }
        )
        return try modelContext.fetch(descriptor)
            .map { try Mapping.suggestion(from: $0) }
            .sorted { $0.id < $1.id }
    }

    private func fetchVotes(tripID: TripID) throws -> [Vote] {
        let key = tripID.uuidString
        let descriptor = FetchDescriptor<VoteEntity>(
            predicate: #Predicate { $0.tripID == key && !$0.isDeleted }
        )
        return try modelContext.fetch(descriptor)
            .map { try Mapping.vote(from: $0) }
            .sorted { $0.id < $1.id }
    }

    private func fetchComments(tripID: TripID) throws -> [Comment] {
        let key = tripID.uuidString
        let descriptor = FetchDescriptor<CommentEntity>(
            predicate: #Predicate { $0.tripID == key && !$0.isDeleted }
        )
        return try modelContext.fetch(descriptor)
            .map { try Mapping.comment(from: $0) }
            .sorted { ($0.metadata.lamport, $0.id) < ($1.metadata.lamport, $1.id) }
    }

    private func broadcastSuggestions(_ tripID: TripID) {
        guard observedTrip == nil || observedTrip == tripID else { return }
        suggestionsHub.broadcast((try? fetchSuggestions(tripID: tripID)) ?? [])
    }

    private func broadcastVotes(_ tripID: TripID) {
        guard observedTrip == nil || observedTrip == tripID else { return }
        votesHub.broadcast((try? fetchVotes(tripID: tripID)) ?? [])
    }

    private func broadcastComments(_ tripID: TripID) {
        guard observedTrip == nil || observedTrip == tripID else { return }
        commentsHub.broadcast((try? fetchComments(tripID: tripID)) ?? [])
    }
}
