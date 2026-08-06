import Foundation
import SwiftData
import TTRepositoryInterfaces

/// Builds the SwiftData `ModelContainer` and hands out repositories bound to it.
///
/// This is the one place the app names concrete persistence types. Everything above it
/// depends only on the repository protocols from `TravelTribeCore`, so the whole store can
/// later be replaced by a synced backend without any feature code changing.
public struct PersistenceContainer: Sendable {
    public let modelContainer: ModelContainer

    /// - Parameter inMemory: when true, nothing is written to disk. Used by tests and by
    ///   SwiftUI previews, so neither touches the user's real database.
    public init(inMemory: Bool = false) throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: inMemory)
        modelContainer = try ModelContainer(
            for: Schema(TravelTribeSchema.models),
            configurations: configuration
        )
    }

    public func tripRepository() -> any TripRepository {
        SwiftDataTripRepository(modelContainer: modelContainer)
    }

    public func expenseRepository() -> any ExpenseRepository {
        SwiftDataExpenseRepository(modelContainer: modelContainer)
    }

    public func itineraryRepository() -> any ItineraryRepository {
        SwiftDataItineraryRepository(modelContainer: modelContainer)
    }

    public func membershipRepository() -> any MembershipRepository {
        SwiftDataMembershipRepository(modelContainer: modelContainer)
    }

    public func chatRepository() -> any ChatRepository {
        SwiftDataChatRepository(modelContainer: modelContainer)
    }

    public func suggestionRepository() -> any SuggestionRepository {
        SwiftDataSuggestionRepository(modelContainer: modelContainer)
    }

    public func travelerRepository() -> any TravelerRepository {
        SwiftDataTravelerRepository(modelContainer: modelContainer)
    }

    public func mutationOutbox() -> any MutationOutbox {
        SwiftDataMutationOutbox(modelContainer: modelContainer)
    }

    public func syncEngine() -> SupabaseSyncEngine {
        SupabaseSyncEngine(outbox: mutationOutbox(), modelContainer: modelContainer)
    }
}
