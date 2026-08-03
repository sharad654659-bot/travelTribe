import SwiftUI
import TTApplication
import TTDesignSystem
import TTDomain
import TTFoundation
import TTPermissions

/// Collaborative Planning: the trip's suggestion board. Anyone can propose a place; the
/// group likes, votes, and comments; the owner or organizer accepts, rejects, or saves a
/// suggestion for later. An accepted suggestion writes straight onto the itinerary.
struct SuggestionsView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(TribeModel.self) private var tribe
    let tripID: TripID
    let dateRange: CalendarDateRange
    let homeTimeZoneID: String
    let baseCurrency: Currency

    @State private var model: SuggestionsModel?
    @State private var showingAdd = false

    var body: some View {
        Group {
            if let model {
                content(model)
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Suggestions")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showingAdd = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("Add suggestion")
            }
        }
        .sheet(isPresented: $showingAdd) {
            AddSuggestionView(baseCurrency: baseCurrency) { draft in
                Task { await model?.submit(draft) }
            }
        }
        .task {
            guard model == nil else { return }
            let membership = Membership(
                id: MembershipID.generate(), tripID: tripID, travelerID: environment.currentUser.id,
                role: tribe.currentUserRole, joinedAt: environment.clock.now,
                metadata: RecordMetadata.created(by: environment.currentUser.id, at: environment.clock.now)
            )
            let model = SuggestionsModel(
                repo: environment.suggestionRepository(for: tripID),
                itineraryRepo: environment.itineraryRepository,
                tripID: tripID,
                currentUser: environment.currentUser.id,
                permissionContext: PermissionContext(membership: membership, tripIsArchived: false),
                clock: environment.clock
            )
            self.model = model
            await model.start()
        }
    }

    @ViewBuilder
    private func content(_ model: SuggestionsModel) -> some View {
        if model.open.isEmpty && model.savedForLater.isEmpty && model.decided.isEmpty {
            TTEmptyState(
                emoji: "🗳️",
                title: "No suggestions yet",
                message: "Tap + to propose a restaurant, sight, or hidden gem for the group to vote on."
            )
        } else {
            List {
                if let message = model.errorMessage {
                    Section {
                        Label(message, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(TTTheme.warning)
                    }
                }
                section("Open", rows: model.open, model: model)
                section("Saved for later", rows: model.savedForLater, model: model)
                section("Decided", rows: model.decided, model: model)
            }
            .scrollContentBackground(.hidden)
            .background(TTTheme.background)
        }
    }

    @ViewBuilder
    private func section(_ title: String, rows: [SuggestionRow], model: SuggestionsModel) -> some View {
        if !rows.isEmpty {
            Section(title) {
                ForEach(rows) { row in
                    NavigationLink {
                        SuggestionDetailView(
                            model: model, suggestionID: row.id,
                            dateRange: dateRange, homeTimeZoneID: homeTimeZoneID
                        )
                    } label: {
                        SuggestionRowView(row: row)
                    }
                }
            }
        }
    }
}

private struct SuggestionRowView: View {
    @Environment(TribeModel.self) private var tribe
    let row: SuggestionRow

    var body: some View {
        HStack(alignment: .top, spacing: TTTheme.Spacing.md) {
            Text(row.kind.emoji).font(.title2)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.title).font(.body.weight(.medium))
                Text("by \(tribe.name(for: row.authorID))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                HStack(spacing: TTTheme.Spacing.sm) {
                    if let cost = row.estimatedCost {
                        Label(Display.money(cost), systemImage: "dollarsign.circle")
                    }
                    if let duration = row.estimatedDuration {
                        Label(durationText(duration), systemImage: "clock")
                    }
                    if row.commentCount > 0 {
                        Label("\(row.commentCount)", systemImage: "bubble.left")
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(spacing: 2) {
                Image(systemName: "arrow.up")
                    .foregroundStyle(row.myVote == .up ? TTTheme.success : .secondary)
                Text("\(row.score)").font(.caption.weight(.semibold))
                Image(systemName: "arrow.down")
                    .foregroundStyle(row.myVote == .down ? TTTheme.danger : .secondary)
            }
            .font(.caption)
        }
        .padding(.vertical, 2)
    }

    private func durationText(_ interval: TimeInterval) -> String {
        let minutes = Int(interval / 60)
        let hours = minutes / 60
        let remainder = minutes % 60
        if hours == 0 { return "\(minutes)m" }
        if remainder == 0 { return "\(hours)h" }
        return "\(hours)h \(remainder)m"
    }
}
