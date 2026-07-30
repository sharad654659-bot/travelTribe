import SwiftUI
import TTApplication
import TTDesignSystem
import TTDomain
import TTFoundation

/// The full pitch for one suggestion: description, photos, location, the live vote tally,
/// the comment thread, and — for an owner or organizer — the accept/reject/save-for-later
/// decision. Reads `model.row(for:)` live (rather than holding a snapshot), so a vote or
/// comment from someone else updates this screen while it's open.
struct SuggestionDetailView: View {
    @Environment(TribeModel.self) private var tribe
    @Environment(\.openURL) private var openURL
    let model: SuggestionsModel
    let suggestionID: SuggestionID
    let dateRange: CalendarDateRange
    let homeTimeZoneID: String

    @State private var commentText = ""
    @State private var showingAccept = false

    var body: some View {
        Group {
            if let row = model.row(for: suggestionID) {
                VStack(spacing: 0) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: TTTheme.Spacing.lg) {
                            header(row)
                            if !row.photos.isEmpty { photosGrid(row) }
                            if !row.details.isEmpty {
                                Text(row.details).font(.body)
                            }
                            metaRow(row)
                            if let place = row.place { mapsButtons(place) }
                            voteRow(row)
                            if statusIsPending(row.status) && model.canDecide {
                                decisionButtons(row)
                            } else {
                                statusBadge(row.status)
                            }
                            Divider()
                            commentsSection
                        }
                        .padding(TTTheme.Spacing.md)
                    }
                    Divider()
                    commentComposer
                }
            } else {
                TTEmptyState(emoji: "🗑️", title: "Suggestion removed", message: "This suggestion is no longer available.")
            }
        }
        .navigationTitle("Suggestion")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingAccept) {
            if let row = model.row(for: suggestionID) {
                AcceptSuggestionView(
                    suggestionTitle: row.title,
                    defaultType: row.kind.defaultItineraryType,
                    dateRange: dateRange,
                    homeTimeZoneID: homeTimeZoneID
                ) { type, day, startsAt in
                    Task {
                        await model.accept(
                            suggestionID, as: type, on: day, startingAt: startsAt, timeZoneID: homeTimeZoneID
                        )
                    }
                }
            }
        }
    }

    // MARK: - Sections

    private func header(_ row: SuggestionRow) -> some View {
        HStack(alignment: .top, spacing: TTTheme.Spacing.md) {
            Text(row.kind.emoji).font(.system(size: 40))
            VStack(alignment: .leading, spacing: 2) {
                Text(row.title).font(.title3.weight(.bold))
                Text("\(row.kind.label) · suggested by \(tribe.name(for: row.authorID))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func photosGrid(_ row: SuggestionRow) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: TTTheme.Spacing.sm) {
                ForEach(row.photos, id: \.id) { ref in
                    if let image = LocalMediaStore.image(for: ref) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 140, height: 140)
                            .clipShape(RoundedRectangle(cornerRadius: TTTheme.Radius.medium))
                    }
                }
            }
        }
    }

    private func metaRow(_ row: SuggestionRow) -> some View {
        HStack(spacing: TTTheme.Spacing.md) {
            if let cost = row.estimatedCost {
                TTChip(Display.money(cost), systemImage: "dollarsign.circle", tint: TTTheme.accentSecondary)
            }
            if let duration = row.estimatedDuration {
                TTChip(durationText(duration), systemImage: "clock", tint: TTTheme.accentSecondary)
            }
        }
    }

    private func mapsButtons(_ place: PlaceRef) -> some View {
        HStack {
            Button {
                if let url = mapsURL(for: place.name, apple: true) { openURL(url) }
            } label: {
                Label(place.name, systemImage: "mappin.and.ellipse")
            }
            Spacer()
            Button {
                if let url = mapsURL(for: place.name, apple: false) { openURL(url) }
            } label: {
                Label("Google Maps", systemImage: "map")
            }
        }
        .font(.subheadline)
    }

    private func voteRow(_ row: SuggestionRow) -> some View {
        HStack(spacing: TTTheme.Spacing.lg) {
            Button {
                Task { await model.vote(suggestionID, value: .up) }
            } label: {
                Label("\(row.upvotes)", systemImage: row.myVote == .up ? "hand.thumbsup.fill" : "hand.thumbsup")
            }
            .tint(row.myVote == .up ? TTTheme.success : .secondary)

            Button {
                Task { await model.vote(suggestionID, value: .down) }
            } label: {
                Label("\(row.downvotes)", systemImage: row.myVote == .down ? "hand.thumbsdown.fill" : "hand.thumbsdown")
            }
            .tint(row.myVote == .down ? TTTheme.accent : .secondary)

            Spacer()
            Text("Score \(row.score)").font(.caption).foregroundStyle(.secondary)
        }
        .buttonStyle(.bordered)
    }

    private func decisionButtons(_ row: SuggestionRow) -> some View {
        HStack(spacing: TTTheme.Spacing.sm) {
            Button {
                showingAccept = true
            } label: {
                Label("Accept", systemImage: "checkmark.circle.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(TTTheme.success)

            Button {
                Task { await model.saveForLater(suggestionID) }
            } label: {
                Label("Save", systemImage: "bookmark")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)

            Button(role: .destructive) {
                Task { await model.reject(suggestionID) }
            } label: {
                Label("Reject", systemImage: "xmark.circle")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
    }

    @ViewBuilder
    private func statusBadge(_ status: SuggestionStatus) -> some View {
        switch status {
        case .accepted:
            TTChip("Added to itinerary", systemImage: "checkmark.circle.fill", tint: TTTheme.success)
        case .rejected:
            TTChip("Not this trip", systemImage: "xmark.circle", tint: .secondary)
        case .savedForLater:
            TTChip("Saved for later", systemImage: "bookmark.fill", tint: TTTheme.accentSecondary)
        case .open:
            EmptyView()
        }
    }

    private var commentsSection: some View {
        VStack(alignment: .leading, spacing: TTTheme.Spacing.sm) {
            Text("Comments").font(.headline)
            let comments = model.comments(for: suggestionID)
            if comments.isEmpty {
                Text("No comments yet.").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(comments) { comment in
                VStack(alignment: .leading, spacing: 2) {
                    Text(tribe.name(for: comment.authorID)).font(.caption.weight(.semibold))
                    Text(comment.body).font(.subheadline)
                }
                .padding(.vertical, 2)
            }
        }
    }

    private var commentComposer: some View {
        HStack(spacing: TTTheme.Spacing.sm) {
            TextField("Add a comment", text: $commentText, axis: .vertical)
                .lineLimit(1...3)
                .padding(.horizontal, TTTheme.Spacing.md)
                .padding(.vertical, TTTheme.Spacing.sm)
                .background(.background.secondary, in: Capsule())
            Button {
                let text = commentText
                commentText = ""
                Task { await model.addComment(on: suggestionID, body: text) }
            } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(TTTheme.accent)
            }
            .disabled(commentText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(TTTheme.Spacing.sm)
    }

    // MARK: - Helpers

    private func statusIsPending(_ status: SuggestionStatus) -> Bool {
        switch status {
        case .open, .savedForLater: true
        case .accepted, .rejected: false
        }
    }

    private func durationText(_ interval: TimeInterval) -> String {
        let minutes = Int(interval / 60)
        let hours = minutes / 60
        let remainder = minutes % 60
        if hours == 0 { return "\(minutes) min" }
        if remainder == 0 { return "\(hours)h" }
        return "\(hours)h \(remainder)m"
    }

    private func mapsURL(for query: String, apple: Bool) -> URL? {
        if apple {
            var components = URLComponents(string: "https://maps.apple.com/")
            components?.queryItems = [URLQueryItem(name: "q", value: query)]
            return components?.url
        } else {
            var components = URLComponents(string: "https://www.google.com/maps/search/")
            components?.queryItems = [URLQueryItem(name: "api", value: "1"), URLQueryItem(name: "query", value: query)]
            return components?.url
        }
    }
}
