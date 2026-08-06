import Foundation
import Observation
import SwiftUI
import TTDomain
import TTFoundation
import TTPersistenceSwiftData
import TTRepositoryInterfaces

/// The composition root: the single place concrete repositories, the clock, and the
/// current user are wired together. Every view reaches its dependencies through this, so
/// nothing below needs to know whether the store is SwiftData, in-memory, or a synced
/// backend.
@Observable
@MainActor
public final class AppEnvironment {
    public let tripRepository: any TripRepository
    public let itineraryRepository: any ItineraryRepository
    public let membershipRepository: any MembershipRepository
    public let travelerRepository: any TravelerRepository
    public let syncEngine: SupabaseSyncEngine
    public let clock: any TTClock

    /// One expense repository instance per trip, cached.
    ///
    /// This matters: a SwiftData repository broadcasts change notifications only to its
    /// own subscribers, so the expense list and the add-expense action must share one
    /// instance or the list would not refresh live after a write. Caching by trip keeps
    /// that invariant without a global singleton.
    private var expenseRepositories: [TripID: any ExpenseRepository] = [:]

    /// One chat repository instance per trip, cached for the same live-broadcast reason.
    private var chatRepositories: [TripID: any ChatRepository] = [:]

    /// One suggestion repository instance per trip, cached for the same live-broadcast reason.
    private var suggestionRepositories: [TripID: any SuggestionRepository] = [:]

    /// The signed-in traveller — resolved from the real Supabase Auth session by
    /// `RootView` before this environment is constructed (see `RootView.resolveCurrentUser`),
    /// not built here, since resolving/creating the local `Traveler` record is async.
    public let currentUser: Traveler

    private let container: PersistenceContainer

    /// - Parameters:
    ///   - container: owned by `RootView` and passed in rather than constructed here, so
    ///     the same store backs both the pre-sign-in traveler resolution step and every
    ///     repository this environment hands out.
    public init(container: PersistenceContainer, currentUser: Traveler) {
        // The real wall clock. A trip the user creates with today's dates must read as
        // upcoming — using a fixed demo clock made every new trip look "Completed",
        // because its real dates fell in the past relative to the frozen date. The sample
        // trip is instead seeded with dates relative to *now* (see SampleTripSeeder), so
        // the countdown demo still works.
        self.clock = SystemClock()
        self.container = container

        tripRepository = container.tripRepository()
        itineraryRepository = container.itineraryRepository()
        membershipRepository = container.membershipRepository()
        travelerRepository = container.travelerRepository()
        syncEngine = container.syncEngine()

        self.currentUser = currentUser
    }

    /// Seeds a demo trip on first launch so the app opens onto something to explore rather
    /// than a blank screen.
    public func seedSampleDataIfNeeded() async {
        do {
            let existing = try await tripRepository.trips(matching: TripQuery(includeArchived: true))
            guard existing.isEmpty else { return }
            try await SampleTripSeeder.seed(
                tripRepository: tripRepository,
                itineraryRepository: itineraryRepository,
                expenseRepository: expenseRepository(for: SampleTripSeeder.tripID),
                membershipRepository: membershipRepository,
                chatRepository: chatRepository(for: SampleTripSeeder.tripID),
                suggestionRepository: suggestionRepository(for: SampleTripSeeder.tripID),
                currentUser: currentUser,
                clock: clock
            )
        } catch {
            // Seeding is best-effort; a failure just means an empty first screen.
        }
    }

    /// The shared expense repository for a trip, created once and reused.
    public func expenseRepository(for tripID: TripID) -> any ExpenseRepository {
        if let existing = expenseRepositories[tripID] { return existing }
        let repo = container.expenseRepository()
        expenseRepositories[tripID] = repo
        return repo
    }

    /// The shared chat repository for a trip, created once and reused.
    public func chatRepository(for tripID: TripID) -> any ChatRepository {
        if let existing = chatRepositories[tripID] { return existing }
        let repo = container.chatRepository()
        chatRepositories[tripID] = repo
        return repo
    }

    /// The shared suggestion repository for a trip, created once and reused.
    public func suggestionRepository(for tripID: TripID) -> any SuggestionRepository {
        if let existing = suggestionRepositories[tripID] { return existing }
        let repo = container.suggestionRepository()
        suggestionRepositories[tripID] = repo
        return repo
    }
}
