import Foundation
import Observation
import TTDomain
import TTFoundation
import TTRepositoryInterfaces

/// A trip summarised for the home list.
public struct TripSummary: Sendable, Identifiable, Equatable {
    public let id: TripID
    public let name: String
    public let dateRange: CalendarDateRange
    public let homeTimeZoneID: String
    public let destinationSummary: String
    public let daysUntilDeparture: Int?
    public let isUnderway: Bool
    public let baseCurrency: Currency

    public init(
        id: TripID, name: String, dateRange: CalendarDateRange, homeTimeZoneID: String,
        destinationSummary: String, daysUntilDeparture: Int?, isUnderway: Bool,
        baseCurrency: Currency
    ) {
        self.id = id
        self.name = name
        self.dateRange = dateRange
        self.homeTimeZoneID = homeTimeZoneID
        self.destinationSummary = destinationSummary
        self.daysUntilDeparture = daysUntilDeparture
        self.isUnderway = isUnderway
        self.baseCurrency = baseCurrency
    }
}

/// Drives the home screen list of trips.
@Observable
@MainActor
public final class TripListModel {
    public private(set) var trips: [TripSummary] = []
    public private(set) var errorMessage: String?

    private let repo: any TripRepository
    private let clock: any TTClock
    private var query: TripQuery

    public init(
        repo: any TripRepository,
        clock: any TTClock,
        query: TripQuery = TripQuery()
    ) {
        self.repo = repo
        self.clock = clock
        self.query = query
    }

    public func start() async {
        for await trips in repo.observeTrips(matching: query) {
            present(trips)
        }
    }

    /// Loads once, for contexts that do not want a live subscription (e.g. previews).
    public func load() async {
        do {
            present(try await repo.trips(matching: query))
        } catch {
            errorMessage = "Couldn't load trips."
        }
    }

    public func createTrip(_ trip: Trip) async {
        do {
            try await repo.upsert(trip)
            errorMessage = nil
        } catch {
            errorMessage = "Couldn't create the trip."
        }
    }

    private func present(_ trips: [Trip]) {
        let now = clock.now
        let visible = trips
            .filter { !$0.metadata.isDeleted && (query.includeArchived || !$0.isArchived) }

        self.trips = visible.map { trip in
            TripSummary(
                id: trip.id,
                name: trip.name,
                dateRange: trip.dateRange,
                homeTimeZoneID: trip.homeTimeZoneID,
                destinationSummary: destinationSummary(trip.destinations),
                daysUntilDeparture: trip.daysUntilDeparture(now: now),
                isUnderway: trip.isUnderway(now: now),
                baseCurrency: trip.baseCurrency
            )
        }
    }

    private func destinationSummary(_ destinations: [Destination]) -> String {
        let names = destinations.map(\.name)
        switch names.count {
        case 0: return "No destinations yet"
        case 1, 2, 3: return names.joined(separator: " · ")
        default: return names.prefix(2).joined(separator: " · ") + " +\(names.count - 2) more"
        }
    }
}
