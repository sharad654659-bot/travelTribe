import Foundation
import Testing
import TTDomain
import TTFoundation
import TTItineraryEngine
import TTRepositoryInterfaces
import TTTestSupport

@testable import TTApplication

/// Proves the itinerary tab's behaviour end-to-end against the in-memory repository — no
/// simulator: adding shows an item, editing updates it, removing takes it away, and the
/// agenda stays time-ordered.
@MainActor
@Suite("Itinerary model")
struct ItineraryModelTests {

    private let tz = "Europe/Rome"

    private func makeModel(_ repo: any ItineraryRepository, tripID: TripID) -> ItineraryModel {
        var ids = DeterministicIDs(seed: 1)
        return ItineraryModel(
            repo: repo,
            tripID: tripID,
            author: ids.next(),
            clock: FixedClock(iso8601: "2027-06-01T09:00:00Z")!
        )
    }

    /// Runs the model's subscription while `body` executes, then lets the stream settle.
    private func withRunning(_ model: ItineraryModel, _ body: () async -> Void) async {
        let task = Task { await model.start() }
        await body()
        try? await Task.sleep(nanoseconds: 30_000_000)
        task.cancel()
    }

    private func draft(tripID: TripID, day: Int, hour: Int, title: String) -> ItineraryDraft {
        let calDay = CalendarDate(year: 2027, month: 6, day: day)!
        let startsAt = calDay.startOfDay(timeZoneIdentifier: tz)!.addingTimeInterval(TimeInterval(hour * 3_600))
        var d = ItineraryDraft(tripID: tripID, day: calDay, startsAt: startsAt, timeZoneID: tz, type: .activity)
        d.title = title
        return d
    }

    @Test("Adding an item makes it appear in the agenda")
    func addShowsItem() async {
        var ids = DeterministicIDs(seed: 2)
        let tripID: TripID = ids.next()
        let repo = InMemoryItineraryRepository(observing: tripID)
        let model = makeModel(repo, tripID: tripID)

        await withRunning(model) {
            await model.save(draft(tripID: tripID, day: 10, hour: 9, title: "Colosseum"))
        }

        let titles = model.days.flatMap { $0.items.map(\.title) }
        #expect(titles == ["Colosseum"])
        #expect(model.errorMessage == nil)
        #expect(!model.isEmpty)
    }

    @Test("A blank title is rejected")
    func blankTitleRejected() async {
        var ids = DeterministicIDs(seed: 3)
        let tripID: TripID = ids.next()
        let repo = InMemoryItineraryRepository(observing: tripID)
        let model = makeModel(repo, tripID: tripID)

        await withRunning(model) {
            var d = draft(tripID: tripID, day: 10, hour: 9, title: "   ")
            d.title = "   "
            await model.save(d)
        }
        #expect(model.errorMessage != nil)
    }

    @Test("Items on the same day are ordered by time, whatever order they are added")
    func sameDayTimeOrdered() async {
        var ids = DeterministicIDs(seed: 4)
        let tripID: TripID = ids.next()
        let repo = InMemoryItineraryRepository(observing: tripID)
        let model = makeModel(repo, tripID: tripID)

        await withRunning(model) {
            await model.save(draft(tripID: tripID, day: 10, hour: 18, title: "Dinner"))
            await model.save(draft(tripID: tripID, day: 10, hour: 9, title: "Museum"))
            await model.save(draft(tripID: tripID, day: 10, hour: 13, title: "Lunch"))
        }

        let day = model.days.first { !$0.items.isEmpty }
        #expect(day?.items.map(\.title) == ["Museum", "Lunch", "Dinner"])
    }

    @Test("Editing an item updates it in place")
    func editUpdates() async {
        var ids = DeterministicIDs(seed: 5)
        let tripID: TripID = ids.next()
        let repo = InMemoryItineraryRepository(observing: tripID)
        let model = makeModel(repo, tripID: tripID)

        var original = draft(tripID: tripID, day: 10, hour: 9, title: "Museum")
        await withRunning(model) {
            await model.save(original)
        }

        // Load the stored item and edit its title.
        let stored = try! await repo.items(tripID: tripID).first!
        var edit = ItineraryDraft(editing: stored)
        edit.title = "Vatican Museums"

        await withRunning(model) {
            await model.save(edit)
        }

        let titles = model.days.flatMap { $0.items.map(\.title) }
        #expect(titles == ["Vatican Museums"])
        // Still one item — an edit, not an insert.
        #expect(model.days.flatMap(\.items).count == 1)
        _ = original
    }

    @Test("Removing an item takes it out of the agenda")
    func removeDeletes() async {
        var ids = DeterministicIDs(seed: 6)
        let tripID: TripID = ids.next()
        let repo = InMemoryItineraryRepository(observing: tripID)
        let model = makeModel(repo, tripID: tripID)

        await withRunning(model) {
            await model.save(draft(tripID: tripID, day: 10, hour: 9, title: "Museum"))
        }
        let stored = try! await repo.items(tripID: tripID).first!

        await withRunning(model) {
            await model.delete(stored.id)
        }

        #expect(model.isEmpty)
    }

    @Test("Participants are saved and survive an edit round-trip")
    func participantsRoundTrip() async {
        var ids = DeterministicIDs(seed: 8)
        let tripID: TripID = ids.next()
        let alice: TravelerID = ids.next()
        let bob: TravelerID = ids.next()
        let repo = InMemoryItineraryRepository(observing: tripID)
        let model = makeModel(repo, tripID: tripID)

        await withRunning(model) {
            var d = draft(tripID: tripID, day: 10, hour: 9, title: "Colosseum")
            d.participants = [alice, bob]
            await model.save(d)
        }
        let stored = try! await repo.items(tripID: tripID).first!
        #expect(Set(stored.participants) == [alice, bob])

        // Editing keeps them unless changed.
        let edit = ItineraryDraft(editing: stored)
        #expect(Set(edit.participants) == [alice, bob])
    }

    @Test("Editing to a different type keeps a single item")
    func changeType() async {
        var ids = DeterministicIDs(seed: 7)
        let tripID: TripID = ids.next()
        let repo = InMemoryItineraryRepository(observing: tripID)
        let model = makeModel(repo, tripID: tripID)

        await withRunning(model) {
            await model.save(draft(tripID: tripID, day: 10, hour: 9, title: "Somewhere"))
        }
        let stored = try! await repo.items(tripID: tripID).first!
        var edit = ItineraryDraft(editing: stored)
        edit.type = .restaurant

        await withRunning(model) {
            await model.save(edit)
        }

        let items = model.days.flatMap(\.items)
        #expect(items.count == 1)
        #expect(ItineraryItemType(kind: items.first!.kind) == .restaurant)
    }
}
