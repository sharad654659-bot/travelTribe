import Foundation
import Observation
import TTDomain
import TTFoundation
import TTItineraryEngine
import TTPermissions
import TTRepositoryInterfaces

// Pure view model — no SwiftUI. Backs Collaborative Planning: proposing places,
// liking/voting, commenting, and accepting a suggestion straight onto the itinerary.

extension SuggestionKind {
    /// A sensible default itinerary type when this suggestion is accepted. Whoever accepts
    /// it can still change the type before confirming — this just saves the common case a
    /// tap.
    public var defaultItineraryType: ItineraryItemType {
        switch self {
        case .destination: .attraction
        case .restaurant: .restaurant
        case .attraction: .attraction
        case .shopping: .shopping
        case .scenicRoute: .activity
        case .coffeeStop: .restaurant
        case .hiddenGem: .activity
        }
    }
}

/// The unsaved form of a new suggestion. Suggestions are add-only in milestone 1 — the
/// spec calls for proposing, voting, commenting, and deciding, not editing someone else's
/// pitch after the fact.
public struct SuggestionDraft: Sendable {
    public var kind: SuggestionKind
    public var title: String
    public var details: String
    public var estimatedCost: Money?
    public var estimatedDurationMinutes: Int?
    public var place: PlaceRef?
    public var photos: [MediaRef]

    public init(
        kind: SuggestionKind = .destination,
        title: String = "",
        details: String = "",
        estimatedCost: Money? = nil,
        estimatedDurationMinutes: Int? = nil,
        place: PlaceRef? = nil,
        photos: [MediaRef] = []
    ) {
        self.kind = kind
        self.title = title
        self.details = details
        self.estimatedCost = estimatedCost
        self.estimatedDurationMinutes = estimatedDurationMinutes
        self.place = place
        self.photos = photos
    }
}

/// A suggestion shaped for display, with its live vote tally folded in.
public struct SuggestionRow: Sendable, Identifiable, Equatable {
    public let id: SuggestionID
    public let authorID: TravelerID
    public let kind: SuggestionKind
    public let title: String
    public let details: String
    public let estimatedCost: Money?
    public let estimatedDuration: TimeInterval?
    public let place: PlaceRef?
    public let photos: [MediaRef]
    public let status: SuggestionStatus
    public let upvotes: Int
    public let downvotes: Int
    public let score: Int
    public let commentCount: Int
    /// The current user's own active vote, if any (never `.neutral` — a retracted vote
    /// reads as no vote).
    public let myVote: VoteValue?

    public init(
        id: SuggestionID, authorID: TravelerID, kind: SuggestionKind, title: String,
        details: String, estimatedCost: Money?, estimatedDuration: TimeInterval?,
        place: PlaceRef?, photos: [MediaRef], status: SuggestionStatus,
        upvotes: Int, downvotes: Int, score: Int, commentCount: Int, myVote: VoteValue?
    ) {
        self.id = id
        self.authorID = authorID
        self.kind = kind
        self.title = title
        self.details = details
        self.estimatedCost = estimatedCost
        self.estimatedDuration = estimatedDuration
        self.place = place
        self.photos = photos
        self.status = status
        self.upvotes = upvotes
        self.downvotes = downvotes
        self.score = score
        self.commentCount = commentCount
        self.myVote = myVote
    }
}

/// A comment on a suggestion, shaped for display.
public struct SuggestionCommentRow: Sendable, Identifiable, Equatable {
    public let id: CommentID
    public let authorID: TravelerID
    public let body: String
    public let sentAt: Date

    public init(id: CommentID, authorID: TravelerID, body: String, sentAt: Date) {
        self.id = id
        self.authorID = authorID
        self.body = body
        self.sentAt = sentAt
    }
}

/// Drives Collaborative Planning for one trip: the suggestion board, voting, commenting,
/// and — when a suggestion is accepted — writing it straight onto the itinerary.
@Observable
@MainActor
public final class SuggestionsModel {
    /// Open suggestions, ranked by score (highest first), as `SuggestionEngine.ranked` orders them.
    public private(set) var open: [SuggestionRow] = []
    public private(set) var savedForLater: [SuggestionRow] = []
    public private(set) var decided: [SuggestionRow] = []
    public private(set) var errorMessage: String?

    private var rawSuggestions: [Suggestion] = []
    private var rawVotes: [Vote] = []
    private var rawComments: [Comment] = []

    private let repo: any SuggestionRepository
    private let itineraryRepo: any ItineraryRepository
    private let tripID: TripID
    private let currentUser: TravelerID
    private let permissionContext: PermissionContext
    private let clock: any TTClock

    public init(
        repo: any SuggestionRepository,
        itineraryRepo: any ItineraryRepository,
        tripID: TripID,
        currentUser: TravelerID,
        permissionContext: PermissionContext,
        clock: any TTClock
    ) {
        self.repo = repo
        self.itineraryRepo = itineraryRepo
        self.tripID = tripID
        self.currentUser = currentUser
        self.permissionContext = permissionContext
        self.clock = clock
    }

    /// Whether the current user can accept, reject, or save a suggestion for later — the
    /// same check gates the buttons in the UI and the mutations here, so they cannot drift.
    public var canDecide: Bool {
        Permissions.evaluate(.decideSuggestion, in: permissionContext).isAllowed
    }

    /// Subscribes to suggestions, votes, and comments concurrently. `async let` (rather
    /// than a `TaskGroup`) is what makes this compile under Swift 6 strict concurrency
    /// without `self` needing to be `Sendable`: each child task simply calls an
    /// actor-isolated method on `self`, instead of capturing `self` inside a `@Sendable`
    /// closure the way `TaskGroup.addTask` requires.
    public func start() async {
        async let suggestionsLoop: Void = observeSuggestionsLoop()
        async let votesLoop: Void = observeVotesLoop()
        async let commentsLoop: Void = observeCommentsLoop()
        _ = await (suggestionsLoop, votesLoop, commentsLoop)
    }

    private func observeSuggestionsLoop() async {
        for await value in repo.observeSuggestions(tripID: tripID) {
            setSuggestions(value)
        }
    }

    private func observeVotesLoop() async {
        for await value in repo.observeVotes(tripID: tripID) {
            setVotes(value)
        }
    }

    private func observeCommentsLoop() async {
        for await value in repo.observeComments(tripID: tripID) {
            setComments(value)
        }
    }

    // MARK: - Mutations

    public func submit(_ draft: SuggestionDraft) async {
        guard Permissions.evaluate(.createSuggestion, in: permissionContext).isAllowed else {
            errorMessage = "You can't add suggestions on this trip."
            return
        }
        let trimmed = draft.title.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else {
            errorMessage = "Give your suggestion a title."
            return
        }
        let now = clock.now
        let suggestion = Suggestion(
            id: SuggestionID.generate(),
            tripID: tripID,
            authorID: currentUser,
            kind: draft.kind,
            title: trimmed,
            details: draft.details,
            photos: draft.photos,
            estimatedCost: draft.estimatedCost,
            estimatedDuration: draft.estimatedDurationMinutes.map { TimeInterval($0 * 60) },
            place: draft.place,
            metadata: RecordMetadata.created(by: currentUser, at: now)
        )
        do {
            try await repo.upsert(suggestion)
            errorMessage = nil
        } catch {
            errorMessage = "Couldn't add your suggestion."
        }
    }

    /// Casts (or retracts) a vote. Tapping the same value you already cast retracts it
    /// (sets it to `.neutral`) rather than leaving you stuck unable to change your mind
    /// back to "no opinion".
    public func vote(_ suggestionID: SuggestionID, value: VoteValue) async {
        guard Permissions.evaluate(.voteOnSuggestion, in: permissionContext).isAllowed else { return }
        let now = clock.now
        let existing = rawVotes.first {
            $0.suggestionID == suggestionID && $0.travelerID == currentUser && !$0.metadata.isDeleted
        }
        let resolvedValue: VoteValue = (existing?.value == value) ? .neutral : value

        var vote: Vote
        if let existing {
            vote = existing
            vote.value = resolvedValue
            vote.metadata.touch(by: currentUser, at: now)
        } else {
            vote = Vote(
                id: VoteID.generate(), suggestionID: suggestionID, travelerID: currentUser,
                value: resolvedValue, metadata: RecordMetadata.created(by: currentUser, at: now)
            )
        }
        do {
            try await repo.upsert(vote)
            errorMessage = nil
        } catch {
            errorMessage = "Your vote didn't save."
        }
    }

    public func addComment(on suggestionID: SuggestionID, body: String) async {
        guard Permissions.evaluate(.commentOnSuggestion, in: permissionContext).isAllowed else { return }
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let comment = Comment(
            id: CommentID.generate(), suggestionID: suggestionID, authorID: currentUser,
            body: trimmed, metadata: RecordMetadata.created(by: currentUser, at: clock.now)
        )
        do {
            try await repo.upsert(comment)
            errorMessage = nil
        } catch {
            errorMessage = "Your comment didn't send."
        }
    }

    public func reject(_ suggestionID: SuggestionID) async {
        await decide(suggestionID) { $0.status = .rejected }
    }

    public func saveForLater(_ suggestionID: SuggestionID) async {
        await decide(suggestionID) { $0.status = .savedForLater }
    }

    /// Accepts a suggestion and writes it onto the itinerary in one step — "approved
    /// suggestions automatically update the itinerary".
    @discardableResult
    public func accept(
        _ suggestionID: SuggestionID,
        as type: ItineraryItemType,
        on day: CalendarDate,
        startingAt startsAt: Date,
        timeZoneID: String
    ) async -> Bool {
        guard canDecide else {
            errorMessage = "Only the trip's owner or organizer can accept suggestions."
            return false
        }
        guard let suggestion = rawSuggestions.first(where: { $0.id == suggestionID }) else {
            errorMessage = "That suggestion no longer exists."
            return false
        }

        // Order among the CURRENT itinerary. Fetched fresh rather than kept as a live
        // subscription here — accepting is an occasional action, not worth a fourth
        // permanent stream just to compute one insertion point.
        let items = (try? await itineraryRepo.items(tripID: tripID)) ?? []
        let orderKey = Self.orderKey(for: startsAt, among: items)

        do {
            let (item, updatedSuggestion) = try SuggestionEngine.promote(
                suggestion,
                toKind: type.defaultKind,
                on: day,
                startingAt: startsAt,
                timeZoneID: timeZoneID,
                orderKey: orderKey,
                itemID: ItineraryItemID.generate(),
                author: currentUser,
                now: clock.now
            )
            try await itineraryRepo.upsert(item)
            try await repo.upsert(updatedSuggestion)
            errorMessage = nil
            return true
        } catch SuggestionEngine.PromotionError.alreadyDecided {
            errorMessage = "That suggestion has already been decided."
            return false
        } catch {
            errorMessage = "Couldn't add this to the itinerary."
            return false
        }
    }

    private func decide(_ suggestionID: SuggestionID, mutate: (inout Suggestion) -> Void) async {
        guard canDecide else {
            errorMessage = "Only the trip's owner or organizer can decide on suggestions."
            return
        }
        guard var suggestion = rawSuggestions.first(where: { $0.id == suggestionID }) else { return }
        mutate(&suggestion)
        suggestion.metadata.touch(by: currentUser, at: clock.now)
        do {
            try await repo.upsert(suggestion)
            errorMessage = nil
        } catch {
            errorMessage = "Couldn't update the suggestion."
        }
    }

    // MARK: - Reads

    /// The live row for one suggestion, wherever it currently sits (open, saved, or
    /// decided). Views hold onto a `suggestionID` and re-read this rather than a `SuggestionRow`
    /// snapshot, so a detail screen keeps reflecting new votes/comments as they arrive.
    public func row(for suggestionID: SuggestionID) -> SuggestionRow? {
        open.first { $0.id == suggestionID }
            ?? savedForLater.first { $0.id == suggestionID }
            ?? decided.first { $0.id == suggestionID }
    }

    /// Comments on one suggestion, oldest first. Comments are append-only, so this is a
    /// stable chronological thread, never reordered by an edit.
    public func comments(for suggestionID: SuggestionID) -> [SuggestionCommentRow] {
        rawComments
            .filter { $0.suggestionID == suggestionID && !$0.metadata.isDeleted }
            .sorted { ($0.metadata.lamport, $0.id) < ($1.metadata.lamport, $1.id) }
            .map {
                SuggestionCommentRow(id: $0.id, authorID: $0.authorID, body: $0.body, sentAt: $0.metadata.createdAt)
            }
    }

    // MARK: - Ordering

    /// A fractional order key inserting `startsAt` into the existing itinerary timeline.
    /// Mirrors `ItineraryModel`'s own insertion logic; duplicated in miniature here rather
    /// than shared, since this model does not keep a live itinerary cache.
    private static func orderKey(for startsAt: Date, among items: [ItineraryItem]) -> LexoRank {
        let sorted = items.filter { !$0.metadata.isDeleted }.sorted { $0.startsAt < $1.startsAt }
        var lower: LexoRank?
        var upper: LexoRank?
        for item in sorted {
            if item.startsAt <= startsAt {
                lower = item.orderKey
            } else {
                upper = item.orderKey
                break
            }
        }
        return LexoRank.between(lower, upper)
    }

    // MARK: - Presentation

    private func setSuggestions(_ value: [Suggestion]) {
        rawSuggestions = value
        recompute()
    }

    private func setVotes(_ value: [Vote]) {
        rawVotes = value
        recompute()
    }

    private func setComments(_ value: [Comment]) {
        rawComments = value
        recompute()
    }

    private func recompute() {
        let openSuggestions = rawSuggestions.filter {
            guard case .open = $0.status else { return false }
            return true
        }
        open = SuggestionEngine.ranked(suggestions: openSuggestions, votes: rawVotes)
            .map { makeRow($0.suggestion, tally: $0.tally) }

        savedForLater = rank(rawSuggestions.filter {
            guard case .savedForLater = $0.status else { return false }
            return true
        })

        decided = rank(rawSuggestions.filter(\.isDecided))
    }

    private func rank(_ suggestions: [Suggestion]) -> [SuggestionRow] {
        SuggestionEngine.ranked(suggestions: suggestions, votes: rawVotes)
            .map { makeRow($0.suggestion, tally: $0.tally) }
    }

    private func makeRow(_ suggestion: Suggestion, tally: VoteTally) -> SuggestionRow {
        let myVote = rawVotes.first {
            $0.suggestionID == suggestion.id && $0.travelerID == currentUser
                && !$0.metadata.isDeleted && $0.value != .neutral
        }?.value
        let commentCount = rawComments.filter {
            $0.suggestionID == suggestion.id && !$0.metadata.isDeleted
        }.count

        return SuggestionRow(
            id: suggestion.id, authorID: suggestion.authorID, kind: suggestion.kind,
            title: suggestion.title, details: suggestion.details,
            estimatedCost: suggestion.estimatedCost, estimatedDuration: suggestion.estimatedDuration,
            place: suggestion.place, photos: suggestion.photos, status: suggestion.status,
            upvotes: tally.upvotes, downvotes: tally.downvotes, score: tally.score,
            commentCount: commentCount, myVote: myVote
        )
    }
}
