import Foundation
import Testing
import TTDomain
import TTFoundation

@testable import TTItineraryEngine

struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

enum IX {
    /// Derives an id from a random source rather than a shared mutable counter, which
    /// Swift 6 strict concurrency (rightly) forbids in a nonisolated global.
    static func itemID() -> ItineraryItemID {
        var rng = SystemRandomNumberGenerator()
        return ItineraryItemID.generate(millisecondsSinceEpoch: 1_800_000_000_000, using: &rng)
    }

    static let trip: TripID = {
        var rng = SplitMix64(seed: 1)
        return TripID.generate(millisecondsSinceEpoch: 1, using: &rng)
    }()

    static let author: TravelerID = {
        var rng = SplitMix64(seed: 2)
        return TravelerID.generate(millisecondsSinceEpoch: 1, using: &rng)
    }()

    static func day(_ d: Int) -> CalendarDate { CalendarDate(year: 2027, month: 6, day: d)! }
    static func date(_ iso: String) -> Date { FixedClock(iso8601: iso)!.now }

    static let range = CalendarDateRange(start: day(10), end: day(14))!

    static func item(
        title: String,
        kind: ItineraryKind = .activity,
        day: CalendarDate,
        start: Date,
        end: Date? = nil,
        tz: String = "Europe/Rome",
        order: LexoRank,
        id: ItineraryItemID? = nil,
        deleted: Bool = false
    ) -> ItineraryItem {
        var meta = RecordMetadata.created(by: author, at: date("2027-06-01T00:00:00Z"))
        if deleted { meta.deletedAt = date("2027-06-02T00:00:00Z") }
        return ItineraryItem(
            id: id ?? itemID(),
            tripID: trip,
            kind: kind,
            title: title,
            startsAt: start,
            endsAt: end,
            timeZoneID: tz,
            day: day,
            orderKey: order,
            metadata: meta
        )
    }
}

@Suite("Itinerary grouping")
struct GroupingTests {

    @Test("Every day in range appears, even empty ones")
    func emptyDaysIncluded() {
        let ranks = LexoRank.initialRanks(count: 2)
        let items = [
            IX.item(title: "Colosseum", day: IX.day(10),
                    start: IX.date("2027-06-10T09:00:00Z"), order: ranks[0]),
            IX.item(title: "Vatican", day: IX.day(12),
                    start: IX.date("2027-06-12T09:00:00Z"), order: ranks[1]),
        ]
        let days = ItineraryOrganizer.groupByDay(items, across: IX.range)
        #expect(days.count == 5)  // 10..14 inclusive
        #expect(days[0].items.count == 1)
        #expect(days[1].items.isEmpty)   // day 11
        #expect(days[2].items.count == 1)
    }

    @Test("Items are filed by their stored day, immune to the viewer's time zone")
    func dayBucketingIsZoneIndependent() {
        // The item is stored as belonging to 2027-06-13 with a start instant that, in
        // some other zone, lands on the 12th. Bucketing must honour the stored day.
        let rank = LexoRank.initialRanks(count: 1)[0]
        let item = IX.item(
            title: "Sydney Opera House",
            day: IX.day(13),
            start: IX.date("2027-06-12T20:00:00Z"),  // 2027-06-13 06:00 in Sydney
            tz: "Australia/Sydney",
            order: rank
        )
        let range = CalendarDateRange(start: IX.day(12), end: IX.day(13))!
        let days = ItineraryOrganizer.groupByDay([item], across: range)

        #expect(days.first { $0.day == IX.day(12) }?.items.isEmpty == true)
        #expect(days.first { $0.day == IX.day(13) }?.items.count == 1)
    }

    @Test("Deleted items are omitted")
    func deletedOmitted() {
        let ranks = LexoRank.initialRanks(count: 2)
        let items = [
            IX.item(title: "Live", day: IX.day(10), start: IX.date("2027-06-10T09:00:00Z"), order: ranks[0]),
            IX.item(title: "Gone", day: IX.day(10), start: IX.date("2027-06-10T10:00:00Z"),
                    order: ranks[1], deleted: true),
        ]
        let days = ItineraryOrganizer.groupByDay(items, across: IX.range)
        #expect(days[0].items.map(\.title) == ["Live"])
    }

    @Test("Misfiled items outside the range are surfaced, not hidden")
    func outsideRangeSurfaced() {
        let rank = LexoRank.initialRanks(count: 1)[0]
        let stray = IX.item(title: "Wrong month", day: IX.day(28),
                            start: IX.date("2027-06-28T09:00:00Z"), order: rank)
        #expect(ItineraryOrganizer.itemsOutsideRange([stray], range: IX.range).count == 1)
    }

    @Test("Ordering follows the drag key, then time, then id")
    func orderingRules() {
        let ranks = LexoRank.initialRanks(count: 3)
        // Deliberately give them out of chronological order to prove orderKey wins.
        let a = IX.item(title: "A", day: IX.day(10), start: IX.date("2027-06-10T15:00:00Z"), order: ranks[0])
        let b = IX.item(title: "B", day: IX.day(10), start: IX.date("2027-06-10T09:00:00Z"), order: ranks[1])
        let c = IX.item(title: "C", day: IX.day(10), start: IX.date("2027-06-10T12:00:00Z"), order: ranks[2])

        let sorted = ItineraryOrganizer.sorted([c, a, b])
        #expect(sorted.map(\.title) == ["A", "B", "C"])
    }
}

@Suite("Conflict detection")
struct ConflictTests {

    private func at(_ iso: String) -> Date { IX.date(iso) }

    @Test("Overlapping activities are flagged")
    func overlapFlagged() {
        let ranks = LexoRank.initialRanks(count: 2)
        let lunch = IX.item(title: "Lunch", day: IX.day(10),
                            start: at("2027-06-10T12:00:00Z"), end: at("2027-06-10T13:30:00Z"),
                            order: ranks[0])
        let tour = IX.item(title: "Tour", day: IX.day(10),
                           start: at("2027-06-10T13:00:00Z"), end: at("2027-06-10T15:00:00Z"),
                           order: ranks[1])
        #expect(ConflictDetector.hasConflicts(in: [lunch, tour]))
        #expect(ConflictDetector.conflicts(in: [lunch, tour]).count == 1)
    }

    @Test("Back-to-back items that merely touch do not conflict")
    func touchingIsNotConflict() {
        let ranks = LexoRank.initialRanks(count: 2)
        let first = IX.item(title: "Museum", day: IX.day(10),
                            start: at("2027-06-10T10:00:00Z"), end: at("2027-06-10T11:00:00Z"),
                            order: ranks[0])
        let second = IX.item(title: "Lunch", day: IX.day(10),
                             start: at("2027-06-10T11:00:00Z"), end: at("2027-06-10T12:00:00Z"),
                             order: ranks[1])
        #expect(!ConflictDetector.hasConflicts(in: [first, second]))
    }

    @Test("A hotel stay does not conflict with everything during it")
    func lodgingDoesNotConflict() {
        let ranks = LexoRank.initialRanks(count: 2)
        let stay = IX.item(title: "Hotel", kind: .lodging(LodgingDetails(propertyName: "Grand")),
                           day: IX.day(10), start: at("2027-06-10T14:00:00Z"),
                           end: at("2027-06-13T10:00:00Z"), order: ranks[0])
        let dinner = IX.item(title: "Dinner", day: IX.day(10),
                             start: at("2027-06-10T19:00:00Z"), end: at("2027-06-10T21:00:00Z"),
                             order: ranks[1])
        #expect(!ConflictDetector.hasConflicts(in: [stay, dinner]))
    }

    @Test("Conflicts are reported identically regardless of input order")
    func conflictOrderStable() {
        let ranks = LexoRank.initialRanks(count: 2)
        let a = IX.item(title: "A", day: IX.day(10),
                        start: at("2027-06-10T12:00:00Z"), end: at("2027-06-10T14:00:00Z"), order: ranks[0])
        let b = IX.item(title: "B", day: IX.day(10),
                        start: at("2027-06-10T13:00:00Z"), end: at("2027-06-10T15:00:00Z"), order: ranks[1])
        #expect(ConflictDetector.conflicts(in: [a, b]) == ConflictDetector.conflicts(in: [b, a]))
    }
}

@Suite("Reorder planner")
struct ReorderTests {

    private func items(_ count: Int) -> [ItineraryItem] {
        let ranks = LexoRank.initialRanks(count: count)
        return (0..<count).map { index in
            IX.item(title: "Item \(index)", day: IX.day(10),
                    start: IX.date("2027-06-10T09:00:00Z"), order: ranks[index])
        }
    }

    @Test("Dropping between two items yields a key strictly between them")
    func dropBetween() {
        let list = items(3)
        let ordered = ItineraryOrganizer.sorted(list)
        // Move something to index 1 (between item 0 and item 1).
        let key = ReorderPlanner.orderKey(droppingAt: 1, within: [ordered[0], ordered[2]])
        #expect(ordered[0].orderKey < key)
        #expect(key < ordered[2].orderKey)
    }

    @Test("Dropping at the ends produces keys before first and after last")
    func dropAtEnds() {
        let ordered = ItineraryOrganizer.sorted(items(3))
        let firstKey = ReorderPlanner.orderKey(droppingAt: 0, within: ordered)
        let lastKey = ReorderPlanner.orderKey(droppingAt: ordered.count, within: ordered)
        #expect(firstKey < ordered[0].orderKey)
        #expect(ordered.last!.orderKey < lastKey)
    }

    @Test("Repeated insertion into one gap eventually trips the rebalance flag")
    func insertionGrowsKeys() {
        // Confirms the growth path exists at all; the growth is slow by design (base-62
        // leaves lots of room), so this drives it until the flag trips rather than
        // assuming a fixed iteration count.
        var lower = LexoRank.initialRanks(count: 2)[0]
        let upper = LexoRank.initialRanks(count: 2)[1]
        var tripped = false
        for _ in 0..<400 {
            lower = LexoRank.between(lower, upper)
            if lower.needsRebalancing { tripped = true; break }
        }
        #expect(tripped)
    }

    @Test("Rebalancing preserves visible order and clears the long keys")
    func rebalance() {
        // Construct items whose keys are already long (as they would be after heavy
        // reordering), then rebalance and check order is preserved and keys are short.
        let longKeys = [
            LexoRank(value: "A000000000000000000000000000000001")!,
            LexoRank(value: "A000000000000000000000000000000002")!,
            LexoRank(value: "A000000000000000000000000000000003")!,
        ]
        let list = (0..<3).map { index in
            IX.item(title: "Item \(index)", day: IX.day(10),
                    start: IX.date("2027-06-10T09:00:00Z"), order: longKeys[index])
        }
        #expect(ReorderPlanner.needsRebalancing(list))

        let fresh = ReorderPlanner.rebalance(list)
        // Apply and re-sort; order must match the pre-rebalance order.
        let rebalanced = list.map { item -> ItineraryItem in
            var copy = item
            copy.orderKey = fresh[item.id]!
            return copy
        }
        let before = ItineraryOrganizer.sorted(list).map(\.id)
        let after = ItineraryOrganizer.sorted(rebalanced).map(\.id)
        #expect(before == after)
        #expect(!ReorderPlanner.needsRebalancing(rebalanced))
    }
}

@Suite("Suggestion engine")
struct SuggestionTests {

    private func suggestion(id: SuggestionID? = nil, status: SuggestionStatus = .open) -> Suggestion {
        var rng = SplitMix64(seed: 700)
        return Suggestion(
            id: id ?? SuggestionID.generate(millisecondsSinceEpoch: 1, using: &rng),
            tripID: IX.trip,
            authorID: IX.author,
            kind: .restaurant,
            title: "Trattoria",
            estimatedDuration: 5_400,  // 90 minutes
            proposedDay: IX.day(11),
            status: status,
            metadata: RecordMetadata.created(by: IX.author, at: IX.date("2027-06-01T00:00:00Z"))
        )
    }

    private func voter(_ seed: UInt64) -> TravelerID {
        var rng = SplitMix64(seed: seed)
        return TravelerID.generate(millisecondsSinceEpoch: 1, using: &rng)
    }

    private func vote(_ suggestion: SuggestionID, _ voter: TravelerID, _ value: VoteValue, lamport: UInt64 = 1) -> Vote {
        var meta = RecordMetadata.created(by: voter, at: IX.date("2027-06-01T00:00:00Z"))
        meta.lamport = lamport
        var rng = SplitMix64(seed: voter.low &+ lamport)
        return Vote(id: VoteID.generate(millisecondsSinceEpoch: 1, using: &rng),
                    suggestionID: suggestion, travelerID: voter, value: value, metadata: meta)
    }

    @Test("Votes are tallied by value")
    func basicTally() {
        let s = suggestion()
        let votes = [
            vote(s.id, voter(1), .up), vote(s.id, voter(2), .up),
            vote(s.id, voter(3), .down), vote(s.id, voter(4), .neutral),
        ]
        let tally = SuggestionEngine.tally(suggestionID: s.id, votes: votes)
        #expect(tally.upvotes == 2)
        #expect(tally.downvotes == 1)
        #expect(tally.abstentions == 1)
        #expect(tally.score == 1)
    }

    @Test("A voter who changed their mind is counted once, at their latest opinion")
    func changedMindCountedOnce() {
        let s = suggestion()
        let alice = voter(1)
        // Alice voted up, then changed to down (higher lamport).
        let votes = [vote(s.id, alice, .up, lamport: 1), vote(s.id, alice, .down, lamport: 2)]
        let tally = SuggestionEngine.tally(suggestionID: s.id, votes: votes)
        #expect(tally.upvotes == 0)
        #expect(tally.downvotes == 1)
    }

    @Test("Ranking orders by score then id")
    func ranking() {
        let popular = suggestion(id: {
            var r = SplitMix64(seed: 10); return SuggestionID.generate(millisecondsSinceEpoch: 1, using: &r)
        }())
        let unpopular = suggestion(id: {
            var r = SplitMix64(seed: 20); return SuggestionID.generate(millisecondsSinceEpoch: 1, using: &r)
        }())
        let votes = [
            vote(popular.id, voter(1), .up), vote(popular.id, voter(2), .up),
            vote(unpopular.id, voter(1), .down),
        ]
        let ranked = SuggestionEngine.ranked(suggestions: [unpopular, popular], votes: votes)
        #expect(ranked.first?.suggestion.id == popular.id)
    }

    @Test("Accepting a suggestion produces a linked itinerary item")
    func promotion() throws {
        let s = suggestion()
        let itemID = IX.itemID()
        let (item, updated) = try SuggestionEngine.promote(
            s, toKind: .restaurant, on: IX.day(11),
            startingAt: IX.date("2027-06-11T19:00:00Z"),
            timeZoneID: "Europe/Rome",
            orderKey: LexoRank.initialRanks(count: 1)[0],
            itemID: itemID, author: IX.author, now: IX.date("2027-06-05T00:00:00Z")
        )

        #expect(item.title == "Trattoria")
        #expect(item.originSuggestionID == s.id)
        // Duration carried across: 90 minutes after the start.
        #expect(item.endsAt == IX.date("2027-06-11T20:30:00Z"))
        #expect(updated.status == .accepted(itemID))
        #expect(updated.isDecided)
    }

    @Test("An already-decided suggestion cannot be promoted again")
    func cannotRepromote() {
        let decided = suggestion(status: .rejected)
        #expect(throws: SuggestionEngine.PromotionError.alreadyDecided) {
            try SuggestionEngine.promote(
                decided, toKind: .restaurant, on: IX.day(11),
                startingAt: IX.date("2027-06-11T19:00:00Z"), timeZoneID: "Europe/Rome",
                orderKey: LexoRank.initialRanks(count: 1)[0],
                itemID: IX.itemID(), author: IX.author, now: IX.date("2027-06-05T00:00:00Z")
            )
        }
    }
}
