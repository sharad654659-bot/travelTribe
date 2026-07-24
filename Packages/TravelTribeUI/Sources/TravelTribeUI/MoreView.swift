import SwiftUI
import TTDesignSystem

/// The "More" tab: a grid of the feature areas not yet built for milestone 1, each opening
/// a styled placeholder. This keeps every area from the product vision visible and
/// navigable, so the shape of the whole app is legible even before each is implemented.
struct MoreView: View {
    let tripName: String

    private let features: [PlaceholderFeature] = [
        .init(emoji: "💬", title: "Group Chat", detail: "Messages, photos, polls, and voice notes for the whole tribe."),
        .init(emoji: "🗳️", title: "Suggestions", detail: "Propose places and vote them onto the itinerary together."),
        .init(emoji: "🔐", title: "Travel Vault", detail: "Encrypted boarding passes, passports, and reservations, offline."),
        .init(emoji: "📸", title: "Photo Gallery", detail: "A shared album everyone contributes to, grouped by place and face."),
        .init(emoji: "📔", title: "Experience Journal", detail: "Capture memories with photos, ratings, and location."),
        .init(emoji: "🗺️", title: "Live Map", detail: "See the tribe on a map with meeting points and ETAs."),
        .init(emoji: "🏅", title: "Badges", detail: "Earn playful achievements as the trip unfolds."),
        .init(emoji: "🤖", title: "AI Assistant", detail: "Itineraries, packing lists, and recommendations on demand."),
        .init(emoji: "📖", title: "Trip Yearbook", detail: "An AI-written recap and highlight reel when the trip ends."),
    ]

    private let columns = [GridItem(.adaptive(minimum: 150), spacing: TTTheme.Spacing.md)]

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: columns, spacing: TTTheme.Spacing.md) {
                    ForEach(features) { feature in
                        NavigationLink {
                            PlaceholderDetailView(feature: feature)
                        } label: {
                            FeatureTile(feature: feature)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(TTTheme.Spacing.md)
            }
            .navigationTitle("More")
            .background(Color(.systemGroupedBackground))
        }
    }
}

struct PlaceholderFeature: Identifiable {
    let emoji: String
    let title: String
    let detail: String
    var id: String { title }
}

private struct FeatureTile: View {
    let feature: PlaceholderFeature

    var body: some View {
        VStack(alignment: .leading, spacing: TTTheme.Spacing.sm) {
            Text(feature.emoji).font(.system(size: 40))
            Text(feature.title).font(.headline)
            Text(feature.detail).font(.caption).foregroundStyle(.secondary).lineLimit(3)
        }
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
        .padding(TTTheme.Spacing.md)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: TTTheme.Radius.medium))
    }
}

private struct PlaceholderDetailView: View {
    let feature: PlaceholderFeature

    var body: some View {
        TTEmptyState(
            emoji: feature.emoji,
            title: "\(feature.title) is coming soon",
            message: feature.detail
        )
        .navigationTitle(feature.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
