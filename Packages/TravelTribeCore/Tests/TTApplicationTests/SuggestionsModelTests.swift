import Foundation
import Testing
import TTDomain
import TTFoundation
import TTItineraryEngine
import TTPermissions
import TTRepositoryInterfaces
import TTTestSupport

@testable import TTApplication

/// Exercises Collaborative Planning end-to-end against the in-memory repositories — no
/// simulator: submitting, voting, commenting, and deciding (which must write through to
/// the itinerary on accept).
@MainActor
@Suite("Suggestions model")
struct SuggestionsModelTests {

    private let clock = FixedClock(iso8601: "2027-06-01T12:00:00Z")!

    private func context(role: TripRole, me: TravelerID) -> PermissionContext {
        var ids = DeterministicIDs(seed: 900)
        let membership = Membership(
            id: ids.next(), tripID: ids.next(), travelerID: me, role: role,
            joinedAt: clock.now, metadata: RecordMetadata.created(by: me, at: clock.now)
        )
        return PermissionContext(membership: membership, tripIsArchived: false)
    }

    private func withRunning(_ model: SuggestionsModel, _ body: () async -> Void) async {
        let task = Task { await model.start() }
        try? await Task.sleep(nanoseconds: 10_000_000)
        await body()
        try? await Task.sleep(nanoseconds: 30_000_000)
        task.cancel()
    }

    private func fixture(role: TripRole = .owner) -> (
        model: SuggestionsModel, tripID: TripID, me: TravelerID,
        suggestionRepo: InMemorySuggestionRepository, itineraryRepo: InMemoryItineraryRepository
    ) {
        var ids = DeterministicIDs(seed: 1)
        let tripID: TripID = ids.next()
        let me: TravelerID = ids.next()
        let suggestionRepo = InMemorySuggestionRepository(observing: tripID)
        let itineraryRepo = InMemoryItineraryRepository(observing: tripID)
        let model = SuggestionsModel(
            repo: suggestionRepo, itineraryRepo: itineraryRepo, tripID: tripID,
            currentUser: me, permissionContext: context(role: role, me: me), clock: clock
        )
        return (model, tripID, me, suggestionRepo, itineraryRepo)
    }

    @Test("Submitting a suggestion makes it appear as open")
    func submitAppearsOpen() async {
        let (model, _, _, _, _) = fixture()
        await withRunning(model) {
            var draft = SuggestionDraft(kind: .restaurant, title: "Trattoria da Enzo")
            draft.details = "Great pasta near the hotel"
            await model.submit(draft)
        }
        #expect(model.open.count == 1)
        #expect(model.open.first?.title == "Trattoria da Enzo")
        #expect(model.open.first?.kind == .restaurant)
        #expect(model.errorMessage == nil)
    }

    @Test("A blank title is rejected")
    func blankTitleRejected() async {
        let (model, _, _, _, _) = fixture()
        await withRunning(model) {
            await model.submit(SuggestionDraft(title: "   "))
        }
        #expect(model.open.isEmpty)
        #expect(model.errorMessage != nil)
    }

    @Test("Voting up increases the score; voting the same value again retracts it")
    func voteTogglesAndRetracts() async {
        let (model, _, me, _, _) = fixture()
        await withRunning(model) {
            await model.submit(SuggestionDraft(title: "Colosseum at night"))
        }
        let id = try! #require(model.open.first?.id)

        await withRunning(model) { await model.vote(id, value: .up) }
        #expect(model.open.first?.score == 1)
        #expect(model.open.first?.myVote == .up)
        _ = me

        await withRunning(model) { await model.vote(id, value: .up) }
        #expect(model.open.first?.score == 0)
        #expect(model.open.first?.myVote == nil)
    }

    @Test("Changing your vote from up to down flips the tally")
    func voteCanChange() async {
        let (model, _, _, _, _) = fixture()
        await withRunning(model) { await model.submit(SuggestionDraft(title: "Gondola ride")) }
        let id = try! #require(model.open.first?.id)

        await withRunning(model) { await model.vote(id, value: .up) }
        #expect(model.open.first?.upvotes == 1)

        await withRunning(model) { await model.vote(id, value: .down) }
        #expect(model.open.first?.upvotes == 0)
        #expect(model.open.first?.downvotes == 1)
        #expect(model.open.first?.myVote == .down)
    }

    @Test("Suggestions rank by score, most-liked first")
    func rankedByScore() async {
        let (model, _, _, _, _) = fixture()
        await withRunning(model) {
            await model.submit(SuggestionDraft(title: "Quiet cafe"))
            await model.submit(SuggestionDraft(title: "Popular spot"))
        }
        let quiet = try! #require(model.open.first { $0.title == "Quiet cafe" })
        let popular = try! #require(model.open.first { $0.title == "Popular spot" })

        await withRunning(model) {
            await model.vote(popular.id, value: .up)
            await model.vote(popular.id, value: .up)  // idempotent from same user, but harmless
        }
        #expect(model.open.first?.title == "Popular spot")
        _ = quiet
    }

    @Test("A comment is attached and counted on the suggestion")
    func commentsAttachAndCount() async {
        let (model, _, me, _, _) = fixture()
        await withRunning(model) { await model.submit(SuggestionDraft(title: "Hidden gem bar")) }
        let id = try! #require(model.open.first?.id)

        await withRunning(model) { await model.addComment(on: id, body: "Yes please!") }

        #expect(model.open.first?.commentCount == 1)
        let comments = model.comments(for: id)
        #expect(comments.count == 1)
        #expect(comments.first?.body == "Yes please!")
        #expect(comments.first?.authorID == me)
    }

    @Test("A blank comment is ignored")
    func blankCommentIgnored() async {
        let (model, _, _, _, _) = fixture()
        await withRunning(model) { await model.submit(SuggestionDraft(title: "Night market")) }
        let id = try! #require(model.open.first?.id)

        await withRunning(model) { await model.addComment(on: id, body: "   ") }
        #expect(model.comments(for: id).isEmpty)
    }

    @Test("A traveler cannot accept, reject, or save a suggestion for later")
    func travelerCannotDecide() async {
        let (model, _, _, _, _) = fixture(role: .traveler)
        #expect(!model.canDecide)
        await withRunning(model) { await model.submit(SuggestionDraft(title: "Beach day")) }
        let id = try! #require(model.open.first?.id)

        await withRunning(model) { await model.reject(id) }
        #expect(model.open.count == 1, "rejection by a traveler must not go through")
        #expect(model.errorMessage != nil)
    }

    @Test("An organizer rejecting a suggestion moves it out of open")
    func organizerCanReject() async {
        let (model, _, _, _, _) = fixture(role: .organizer)
        await withRunning(model) { await model.submit(SuggestionDraft(title: "Late checkout")) }
        let id = try! #require(model.open.first?.id)

        await withRunning(model) { await model.reject(id) }
        #expect(model.open.isEmpty)
        #expect(model.decided.count == 1)
    }

    @Test("Saving for later moves a suggestion into its own list")
    func saveForLaterMoves() async {
        let (model, _, _, _, _) = fixture(role: .owner)
        await withRunning(model) { await model.submit(SuggestionDraft(title: "Wine tasting")) }
        let id = try! #require(model.open.first?.id)

        await withRunning(model) { await model.saveForLater(id) }
        #expect(model.open.isEmpty)
        #expect(model.savedForLater.count == 1)
        #expect(model.decided.isEmpty, "saved-for-later is a holding state, not a final decision")
    }

    @Test("Accepting a suggestion writes a linked item onto the itinerary")
    func acceptWritesItineraryItem() async {
        let (model, tripID, _, _, itineraryRepo) = fixture(role: .owner)
        await withRunning(model) {
            var draft = SuggestionDraft(kind: .attraction, title: "Trevi Fountain")
            draft.estimatedDurationMinutes = 45
            await model.submit(draft)
        }
        let id = try! #require(model.open.first?.id)
        let day = CalendarDate(year: 2027, month: 6, day: 12)!
        let startsAt = FixedClock(iso8601: "2027-06-12T10:00:00Z")!.now

        var accepted = false
        await withRunning(model) {
            accepted = await model.accept(
                id, as: .attraction, on: day, startingAt: startsAt, timeZoneID: "Europe/Rome"
            )
        }
        #expect(accepted)
        #expect(model.open.isEmpty)
        #expect(model.decided.count == 1)

        let items = try! await itineraryRepo.items(tripID: tripID)
        #expect(items.count == 1)
        #expect(items.first?.title == "Trevi Fountain")
        #expect(items.first?.originSuggestionID == id)
        #expect(items.first?.endsAt == startsAt.addingTimeInterval(45 * 60))
    }

    @Test("A traveler cannot accept a suggestion onto the itinerary")
    func travelerCannotAccept() async {
        let (model, tripID, _, _, itineraryRepo) = fixture(role: .traveler)
        await withRunning(model) { await model.submit(SuggestionDraft(title: "Street food tour")) }
        let id = try! #require(model.open.first?.id)

        var accepted = true
        await withRunning(model) {
            accepted = await model.accept(
                id, as: .activity, on: CalendarDate(year: 2027, month: 6, day: 12)!,
                startingAt: clock.now, timeZoneID: "Europe/Rome"
            )
        }
        #expect(!accepted)
        #expect(model.open.count == 1)
        let items = try! await itineraryRepo.items(tripID: tripID)
        #expect(items.isEmpty)
    }
}
