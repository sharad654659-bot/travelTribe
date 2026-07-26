import Foundation
import Testing
import TTDomain
import TTFoundation
import TTRepositoryInterfaces
import TTTestSupport

@testable import TTApplication

/// Proves the group-chat model against in-memory repositories — no simulator: sending
/// appends a message, blank messages are ignored, and the WhatsApp link round-trips
/// through the trip.
/// A clock that advances one second on every read, so messages sent in a tight test loop
/// get strictly increasing timestamps (the real app uses the wall clock, which does too).
final class AdvancingClock: TTClock, @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date
    init(start: Date) { current = start }
    var now: Date {
        lock.withLock {
            let value = current
            current = current.addingTimeInterval(1)
            return value
        }
    }
}

@MainActor
@Suite("Chat model")
struct ChatModelTests {

    private let clock = AdvancingClock(start: FixedClock(iso8601: "2027-06-01T12:00:00Z")!.now)

    private func fixture() -> (model: ChatModel, tripID: TripID, me: TravelerID,
                               chatRepo: InMemoryChatRepository, tripRepo: InMemoryTripRepository) {
        var ids = DeterministicIDs(seed: 1)
        let tripID: TripID = ids.next()
        let me: TravelerID = ids.next()
        let owner: TravelerID = ids.next()
        let trip = Trip(
            id: tripID,
            name: "Italy",
            dateRange: CalendarDateRange(
                start: CalendarDate(year: 2027, month: 6, day: 10)!,
                end: CalendarDate(year: 2027, month: 6, day: 20)!
            )!,
            homeTimeZoneID: "Europe/Rome",
            baseCurrency: .eur,
            metadata: RecordMetadata.created(by: owner, at: clock.now)
        )
        let tripRepo = InMemoryTripRepository([trip])
        let chatRepo = InMemoryChatRepository(observing: tripID)
        let model = ChatModel(
            chatRepo: chatRepo, tripRepo: tripRepo, tripID: tripID, currentUser: me, clock: clock
        )
        return (model, tripID, me, chatRepo, tripRepo)
    }

    private func withRunning(_ model: ChatModel, _ body: () async -> Void) async {
        let task = Task { await model.start() }
        try? await Task.sleep(nanoseconds: 10_000_000)
        await body()
        try? await Task.sleep(nanoseconds: 30_000_000)
        task.cancel()
    }

    @Test("Sending a message appends it, attributed to the current user")
    func sendAppends() async {
        let (model, _, me, _, _) = fixture()
        await withRunning(model) {
            await model.send("Hey tribe!")
        }
        #expect(model.rows.count == 1)
        #expect(model.rows.first?.body == "Hey tribe!")
        #expect(model.rows.first?.isCurrentUser == true)
        #expect(model.rows.first?.authorID == me)
    }

    @Test("Messages appear in send order")
    func ordered() async {
        let (model, _, _, _, _) = fixture()
        await withRunning(model) {
            await model.send("first")
            await model.send("second")
            await model.send("third")
        }
        #expect(model.rows.map(\.body) == ["first", "second", "third"])
    }

    @Test("Blank and whitespace-only messages are ignored")
    func blankIgnored() async {
        let (model, _, _, _, _) = fixture()
        await withRunning(model) {
            await model.send("   ")
            await model.send("\n")
            await model.send("")
        }
        #expect(model.rows.isEmpty)
    }

    @Test("The WhatsApp group link round-trips through the trip")
    func whatsAppLink() async {
        let (model, tripID, _, _, tripRepo) = fixture()
        await withRunning(model) {
            await model.setWhatsAppLink("https://chat.whatsapp.com/ABC123")
        }
        #expect(model.whatsAppLink == "https://chat.whatsapp.com/ABC123")
        #expect(model.hasValidWhatsAppLink)

        // A fresh model on the same trip (sharing the trip repo) loads the persisted link.
        var ids = DeterministicIDs(seed: 9)
        let reloaded = ChatModel(
            chatRepo: InMemoryChatRepository(observing: tripID),
            tripRepo: tripRepo,
            tripID: tripID,
            currentUser: ids.next(),
            clock: clock
        )
        await withRunning(reloaded) {}
        #expect(reloaded.whatsAppLink == "https://chat.whatsapp.com/ABC123")
    }

    @Test("A blank WhatsApp link clears the stored value")
    func clearWhatsAppLink() async {
        let (model, _, _, _, _) = fixture()
        await withRunning(model) {
            await model.setWhatsAppLink("https://chat.whatsapp.com/ABC123")
            await model.setWhatsAppLink("  ")
        }
        #expect(model.whatsAppLink == nil)
        #expect(!model.hasValidWhatsAppLink)
    }
}
