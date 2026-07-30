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
        membershipRepository: any MembershipRepository,
        chatRepository: any ChatRepository,
        suggestionRepository: any SuggestionRepository,
        currentUser: Traveler,
        clock: any TTClock
    ) async throws {
        let now = clock.now
        var trip = SampleData.italyTrip()
        let tz = trip.homeTimeZoneID

        // Anchor the whole sample to real "today" so the demo always looks current: the
        // trip departs two days out (a live "2 days to go" countdown) and runs ten days.
        let today = CalendarDate(instant: now, timeZoneIdentifier: tz)
            ?? CalendarDate(year: 2027, month: 6, day: 8)!
        let start = today.adding(days: 2)
        if let range = CalendarDateRange(start: start, end: start.adding(days: 10)) {
            trip.dateRange = range
        }

        try await tripRepository.upsert(trip)

        // Travellers: you plus three friends.
        let you = currentUser.id
        let mia = SampleData.traveler(2, name: "Mia").id
        let leo = SampleData.traveler(3, name: "Leo").id
        let ava = SampleData.traveler(4, name: "Ava").id
        let party = [you, mia, leo, ava]

        // Seed the tribe as real Membership records (you own the trip; friends travel).
        let roster: [(TravelerID, String, TripRole, TravelRoleLabel, String, String?)] = [
            (you, "You", .owner, .chiefNavigator, "🧭", nil),
            (mia, "Mia", .traveler, .memoryMaker, "📷", "+39 320 111 2233"),
            (leo, "Leo", .traveler, .foodHunter, "🍕", "+1 415 555 0134"),
            (ava, "Ava", .traveler, .partyStarter, "🎉", "+44 7700 900123"),
        ]
        for (index, member) in roster.enumerated() {
            var seed = DeterministicIDs(seed: 50_000 + UInt64(index))
            let membership = Membership(
                id: seed.next(),
                tripID: trip.id,
                travelerID: member.0,
                role: member.2,
                profile: TripProfile(
                    nickname: member.1, favoriteEmoji: member.4,
                    travelRole: member.3, phoneNumber: member.5
                ),
                joinedAt: now.addingTimeInterval(TimeInterval(index)),
                metadata: RecordMetadata.created(by: you, at: now)
            )
            try await membershipRepository.upsert(membership)
        }

        try await seedItinerary(trip: trip, start: start, party: party, into: itineraryRepository, author: you, now: now)
        try await seedExpenses(trip: trip, start: start, party: party, payer: you, into: expenseRepository, now: now)
        try await seedChat(trip: trip, mia: mia, leo: leo, into: chatRepository, now: now)
        try await seedSuggestions(
            trip: trip, mia: mia, leo: leo, ava: ava, you: you, into: suggestionRepository, now: now
        )
    }

    private static func seedSuggestions(
        trip: Trip, mia: TravelerID, leo: TravelerID, ava: TravelerID, you: TravelerID,
        into repo: any SuggestionRepository, now: Date
    ) async throws {
        var idSeed = DeterministicIDs(seed: 70_000)

        let gelato = Suggestion(
            id: idSeed.next(), tripID: trip.id, authorID: mia, kind: .hiddenGem,
            title: "Gelateria dei Gracchi", details: "Tiny place near the Vatican, incredible pistachio 🍨",
            estimatedCost: Money(minorUnits: 500, currency: .eur), estimatedDuration: 1_200,
            place: PlaceRef(name: "Gelateria dei Gracchi, Rome", latitude: 0, longitude: 0),
            metadata: RecordMetadata.created(by: mia, at: now)
        )
        let market = Suggestion(
            id: idSeed.next(), tripID: trip.id, authorID: leo, kind: .shopping,
            title: "Campo de' Fiori Market", details: "Morning market for produce and souvenirs",
            estimatedDuration: 3_600,
            place: PlaceRef(name: "Campo de' Fiori, Rome", latitude: 0, longitude: 0),
            metadata: RecordMetadata.created(by: leo, at: now)
        )
        let sunset = Suggestion(
            id: idSeed.next(), tripID: trip.id, authorID: ava, kind: .scenicRoute,
            title: "Sunset at Gianicolo Hill", details: "Best skyline view in Rome, free!",
            estimatedDuration: 2_700,
            metadata: RecordMetadata.created(by: ava, at: now)
        )
        for suggestion in [gelato, market, sunset] {
            try await repo.upsert(suggestion)
        }

        // A few votes so the board opens with a visible ranking rather than all zeros.
        let votes: [(SuggestionID, TravelerID, VoteValue)] = [
            (gelato.id, you, .up), (gelato.id, leo, .up), (gelato.id, ava, .up),
            (market.id, you, .up),
            (sunset.id, you, .up), (sunset.id, mia, .up), (sunset.id, leo, .down),
        ]
        for (index, entry) in votes.enumerated() {
            var seed = DeterministicIDs(seed: 71_000 + UInt64(index))
            let vote = Vote(
                id: seed.next(), suggestionID: entry.0, travelerID: entry.1, value: entry.2,
                metadata: RecordMetadata.created(by: entry.1, at: now)
            )
            try await repo.upsert(vote)
        }

        let comment = Comment(
            id: idSeed.next(), suggestionID: gelato.id, authorID: leo,
            body: "Yes! Been there before, it's amazing",
            metadata: RecordMetadata.created(by: leo, at: now)
        )
        try await repo.upsert(comment)
    }

    private static func seedChat(
        trip: Trip, mia: TravelerID, leo: TravelerID,
        into repo: any ChatRepository, now: Date
    ) async throws {
        let messages: [(TravelerID, String, TimeInterval)] = [
            (mia, "So excited for Rome! 🇮🇹", -7_200),
            (leo, "Same! Who's up for pizza the first night? 🍕", -6_900),
            (mia, "Obviously 😄 I'll find a good spot near the hotel", -6_600),
        ]
        for (index, entry) in messages.enumerated() {
            var seed = DeterministicIDs(seed: 60_000 + UInt64(index))
            let sentAt = now.addingTimeInterval(entry.2)
            let message = ChatMessage(
                id: seed.next(),
                tripID: trip.id,
                authorID: entry.0,
                body: entry.1,
                sentAt: sentAt,
                metadata: RecordMetadata.created(by: entry.0, at: sentAt)
            )
            try await repo.send(message)
        }
    }

    /// A Date at `dayOffset` days after the trip start, at the given local hour/minute.
    private static func instant(
        start: CalendarDate, dayOffset: Int, hour: Int, minute: Int, tz: String
    ) -> Date {
        let base = start.adding(days: dayOffset).startOfDay(timeZoneIdentifier: tz) ?? Date()
        return base.addingTimeInterval(TimeInterval(hour * 3_600 + minute * 60))
    }

    private static func seedItinerary(
        trip: Trip, start: CalendarDate, party: [TravelerID], into repo: any ItineraryRepository,
        author: TravelerID, now: Date
    ) async throws {
        let tz = trip.homeTimeZoneID
        // A couple of items show a subset going, the rest the whole tribe.
        let everyone = party
        let subset = Array(party.prefix(2))

        // (title, kind, dayOffset, hour, minute, place, participants)
        let items: [(String, ItineraryKind, Int, Int, Int, PlaceRef?, [TravelerID])] = [
            ("Flight to Rome", .flight(FlightDetails(airline: "ITA", flightNumber: "AZ601",
                departureAirport: "JFK", arrivalAirport: "FCO")), 0, 8, 0,
             PlaceRef(name: "Rome Fiumicino", latitude: 41.8003, longitude: 12.2389), everyone),
            ("Hotel Artemide", .lodging(LodgingDetails(propertyName: "Hotel Artemide")),
             0, 15, 0, PlaceRef(name: "Hotel Artemide", latitude: 41.9038, longitude: 12.4949), everyone),
            ("Colosseum tour", .attraction, 1, 9, 30,
             PlaceRef(name: "Colosseum", latitude: 41.8902, longitude: 12.4922), everyone),
            ("Lunch at Roscioli", .restaurant, 1, 13, 0,
             PlaceRef(name: "Roscioli", latitude: 41.8946, longitude: 12.4718), subset),
            ("Train to Florence", .train(TransportDetails(operatorName: "Trenitalia", reference: "FR9520")),
             3, 10, 0, nil, everyone),
            ("Uffizi Gallery", .attraction, 4, 10, 0,
             PlaceRef(name: "Uffizi", latitude: 43.7677, longitude: 11.2554), subset),
        ]

        let ranks = LexoRank.initialRanks(count: items.count)
        var built: [ItineraryItem] = []
        for (index, entry) in items.enumerated() {
            var seed = DeterministicIDs(seed: 30_000 + UInt64(index))
            let startsAt = instant(start: start, dayOffset: entry.2, hour: entry.3, minute: entry.4, tz: tz)
            built.append(
                ItineraryItem(
                    id: seed.next(),
                    tripID: trip.id,
                    kind: entry.1,
                    title: entry.0,
                    startsAt: startsAt,
                    endsAt: startsAt.addingTimeInterval(5_400),
                    timeZoneID: tz,
                    day: start.adding(days: entry.2),
                    place: entry.5,
                    participants: entry.6,
                    orderKey: ranks[index],
                    metadata: RecordMetadata.created(by: author, at: now)
                )
            )
        }
        try await repo.upsert(built)
    }

    private static func seedExpenses(
        trip: Trip, start: CalendarDate, party: [TravelerID], payer: TravelerID,
        into repo: any ExpenseRepository, now: Date
    ) async throws {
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
                incurredOn: start.adding(days: index),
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
