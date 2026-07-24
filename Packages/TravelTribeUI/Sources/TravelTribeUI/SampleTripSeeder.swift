import Foundation
import TTApplication
import TTDomain
import TTExpenseEngine
import TTFoundation
import TTRepositoryInterfaces
import TTTestSupport

/// Builds a rich demo trip on first launch — members, a multi-day itinerary, and a set of
/// expenses in two currencies — so the app opens onto something explorable.
///
/// Deterministic ids throughout, so the seeded trip is identical on every fresh install
/// and screenshots/tests are reproducible.
enum SampleTripSeeder {
    /// The seeded trip's id. `italyTrip()` draws an owner id first, then the trip id from
    /// `DeterministicIDs(seed: 1)`, so this mirrors that order to line up exactly.
    static let tripID: TripID = SampleData.italyTrip().id

    static func seed(
        tripRepository: any TripRepository,
        itineraryRepository: any ItineraryRepository,
        expenseRepository: any ExpenseRepository,
        currentUser: Traveler,
        clock: any TTClock
    ) async throws {
        let now = clock.now
        let trip = SampleData.italyTrip()

        try await tripRepository.upsert(trip)

        // Travellers: you plus three friends.
        let you = currentUser.id
        let mia = SampleData.traveler(2, name: "Mia").id
        let leo = SampleData.traveler(3, name: "Leo").id
        let ava = SampleData.traveler(4, name: "Ava").id
        let party = [you, mia, leo, ava]

        try await seedItinerary(trip: trip, into: itineraryRepository, author: you, now: now)
        try await seedExpenses(trip: trip, party: party, payer: you, into: expenseRepository, now: now)
    }

    private static func seedItinerary(
        trip: Trip, into repo: any ItineraryRepository, author: TravelerID, now: Date
    ) async throws {
        let tz = trip.homeTimeZoneID
        func day(_ d: Int) -> CalendarDate { CalendarDate(year: 2027, month: 6, day: d)! }
        func at(_ iso: String) -> Date { FixedClock(iso8601: iso)!.now }

        let ranks = LexoRank.initialRanks(count: 6)
        let items: [(String, ItineraryKind, CalendarDate, String, PlaceRef?)] = [
            ("Flight to Rome", .flight(FlightDetails(airline: "ITA", flightNumber: "AZ601",
                departureAirport: "JFK", arrivalAirport: "FCO")), day(10), "2027-06-10T08:00:00Z",
             PlaceRef(name: "Rome Fiumicino", latitude: 41.8003, longitude: 12.2389)),
            ("Hotel Artemide", .lodging(LodgingDetails(propertyName: "Hotel Artemide")),
             day(10), "2027-06-10T15:00:00Z",
             PlaceRef(name: "Hotel Artemide", latitude: 41.9038, longitude: 12.4949)),
            ("Colosseum tour", .attraction, day(11), "2027-06-11T09:30:00Z",
             PlaceRef(name: "Colosseum", latitude: 41.8902, longitude: 12.4922)),
            ("Lunch at Roscioli", .restaurant, day(11), "2027-06-11T13:00:00Z",
             PlaceRef(name: "Roscioli", latitude: 41.8946, longitude: 12.4718)),
            ("Train to Florence", .train(TransportDetails(operatorName: "Trenitalia", reference: "FR9520")),
             day(13), "2027-06-13T10:00:00Z", nil),
            ("Uffizi Gallery", .attraction, day(14), "2027-06-14T10:00:00Z",
             PlaceRef(name: "Uffizi", latitude: 43.7677, longitude: 11.2554)),
        ]

        var built: [ItineraryItem] = []
        for (index, entry) in items.enumerated() {
            var seed = DeterministicIDs(seed: 30_000 + UInt64(index))
            built.append(
                ItineraryItem(
                    id: seed.next(),
                    tripID: trip.id,
                    kind: entry.1,
                    title: entry.0,
                    startsAt: at(entry.3),
                    endsAt: at(entry.3).addingTimeInterval(5_400),
                    timeZoneID: tz,
                    day: entry.2,
                    place: entry.4,
                    orderKey: ranks[index],
                    metadata: RecordMetadata.created(by: author, at: now)
                )
            )
        }
        try await repo.upsert(built)
    }

    private static func seedExpenses(
        trip: Trip, party: [TravelerID], payer: TravelerID,
        into repo: any ExpenseRepository, now: Date
    ) async throws {
        func day(_ d: Int) -> CalendarDate { CalendarDate(year: 2027, month: 6, day: d)! }

        // A mix: an equal-split hotel in EUR, a meal paid by a friend, and a USD expense to
        // show multi-currency handling.
        let mia = party[1]
        let entries: [(String, Money, TravelerID, ExpenseCategory, ExchangeRate?)] = [
            ("Hotel Artemide (2 nights)", Money(minorUnits: 42_000, currency: .eur), payer, .lodging, nil),
            ("Group dinner", Money(minorUnits: 18_600, currency: .eur), mia, .meals, nil),
            ("Colosseum tickets", Money(minorUnits: 6_400, currency: .eur), payer, .activities, nil),
            ("Airport transfer (USD)", Money(minorUnits: 9_000, currency: .usd), payer, .groundTransport,
             ExchangeRate(from: .usd, to: .eur, numerator: 9, denominator: 10,
                          asOf: now, source: .manualEntry)),
        ]

        for (index, entry) in entries.enumerated() {
            var seed = DeterministicIDs(seed: 40_000 + UInt64(index))
            let draft = ExpenseDraft(
                id: seed.next(),
                tripID: trip.id,
                title: entry.0,
                originalAmount: entry.1,
                paidBy: entry.2,
                method: .equal(participants: party),
                incurredOn: day(10 + index),
                category: entry.3,
                tripCurrency: trip.baseCurrency,
                rateToTripCurrency: entry.4,
                author: entry.2
            )
            let expense = try draft.build(now: now)
            try await repo.upsert(expense)
        }
    }
}
