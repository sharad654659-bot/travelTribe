import Foundation
import Testing
import TTDomain
import TTFoundation
import TTRepositoryInterfaces
import TTTestSupport

@testable import TTApplication

/// Covers the tribe roster's phone-number handling and the WhatsApp deep link built from
/// it — the piece that lets a member be messaged 1:1 from the app.
@MainActor
@Suite("Tribe model")
struct TribeModelTests {

    private let clock = FixedClock(iso8601: "2027-06-01T12:00:00Z")!

    private func fixture() -> (TribeModel, TripID, TravelerID) {
        var ids = DeterministicIDs(seed: 1)
        let tripID: TripID = ids.next()
        let me: TravelerID = ids.next()
        let repo = InMemoryMembershipRepository(observing: tripID)
        let model = TribeModel(repo: repo, tripID: tripID, currentUser: me, clock: clock)
        return (model, tripID, me)
    }

    private func withRunning(_ model: TribeModel, _ body: () async -> Void) async {
        let task = Task { await model.start() }
        try? await Task.sleep(nanoseconds: 10_000_000)
        await body()
        try? await Task.sleep(nanoseconds: 30_000_000)
        task.cancel()
    }

    @Test("Adding a member stores their phone number")
    func addWithPhone() async {
        let (model, _, _) = fixture()
        await withRunning(model) {
            await model.addMember(name: "Mia", role: .traveler, phoneNumber: "+39 320 111 2233")
        }
        let mia = model.members.first { $0.name == "Mia" }
        #expect(mia?.phoneNumber == "+39 320 111 2233")
        #expect(mia?.hasPhone == true)
    }

    @Test("A member's WhatsApp link is digits-only with the country code")
    func whatsAppURL() async {
        let (model, _, _) = fixture()
        await withRunning(model) {
            await model.addMember(name: "Leo", role: .traveler, phoneNumber: "+1 (415) 555-0134")
        }
        let leo = model.members.first { $0.name == "Leo" }
        #expect(leo?.whatsAppURLString == "https://wa.me/14155550134")
    }

    @Test("A member without a phone has no WhatsApp link")
    func noPhoneNoLink() async {
        let (model, _, _) = fixture()
        await withRunning(model) {
            await model.addMember(name: "Ava", role: .traveler)
        }
        let ava = model.members.first { $0.name == "Ava" }
        #expect(ava?.hasPhone == false)
        #expect(ava?.whatsAppURLString == nil)
    }

    @Test("A blank phone number is stored as no phone")
    func blankPhone() async {
        let (model, _, _) = fixture()
        await withRunning(model) {
            await model.addMember(name: "Sam", role: .guest, phoneNumber: "   ")
        }
        let sam = model.members.first { $0.name == "Sam" }
        #expect(sam?.phoneNumber == nil)
    }
}
