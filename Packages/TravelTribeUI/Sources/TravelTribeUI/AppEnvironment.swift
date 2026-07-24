import Foundation
import Observation
import SwiftUI
import TTDomain
import TTFoundation
import TTPersistenceSwiftData
import TTRepositoryInterfaces
import TTTestSupport

/// The composition root: the single place concrete repositories, the clock, and the
/// current user are wired together. Every view reaches its dependencies through this, so
/// nothing below needs to know whether the store is SwiftData, in-memory, or a future
/// synced backend.
@Observable
@MainActor
public final class AppEnvironment {
    public let tripRepository: any TripRepository
    public let itineraryRepository: any ItineraryRepository
    public let clock: any TTClock

    /// One expense repository instance per trip, cached.
    ///
    /// This matters: a SwiftData repository broadcasts change notifications only to its
    /// own subscribers, so the expense list and the add-expense action must share one
    /// instance or the list would not refresh live after a write. Caching by trip keeps
    /// that invariant without a global singleton.
    private var expenseRepositories: [TripID: any ExpenseRepository] = [:]

    /// The signed-in traveller. Milestone 1 has a single local identity; accounts and
    /// invitations arrive with the sync backend.
    public let currentUser: Traveler

    private let container: PersistenceContainer

    public init(inMemory: Bool = false) {
        // A fixed "today" inside the sample trip window, so the demo shows a live
        // countdown and an in-progress trip rather than dates in the past.
        let clock: any TTClock = FixedClock(iso8601: "2027-06-08T09:00:00Z") ?? SampleClock()
        self.clock = clock

        do {
            container = try PersistenceContainer(inMemory: inMemory)
        } catch {
            // A store that cannot open is unrecoverable; fail loudly rather than limp on
            // with no persistence.
            fatalError("Could not open the Travel Tribe store: \(error)")
        }

        tripRepository = container.tripRepository()
        itineraryRepository = container.itineraryRepository()

        currentUser = SampleData.traveler(9_001, name: "You")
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
}

/// Fallback clock if the ISO literal ever fails to parse (it will not, but `FixedClock?`
/// forces the question).
struct SampleClock: TTClock {
    var now: Date { Date(timeIntervalSince1970: 1_812_531_600) }
}
