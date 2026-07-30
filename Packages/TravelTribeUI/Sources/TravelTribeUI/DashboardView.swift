import SwiftUI
import TTApplication
import TTDesignSystem
import TTDomain
import TTFoundation
import TTItineraryEngine
import TTRepositoryInterfaces

/// The "Today" tab: a countdown hero plus the next few itinerary items and the trip's
/// travel tribe, so the trip's status is legible at a glance.
struct DashboardView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(TribeModel.self) private var tribe
    let tripID: TripID
    let tripName: String
    /// Closes the whole trip screen (the fullScreenCover owned by the trip list), for use
    /// after the trip itself is deleted from within Members.
    let onTripDeleted: () -> Void

    @State private var upcoming: [ItineraryItem] = []

    var body: some View {
        // Lives inside the trip's TabView / shared navigation stack — no inner stack.
        ScrollView {
            VStack(spacing: TTTheme.Spacing.lg) {
                heroCard
                tribeCard
                if !upcoming.isEmpty { upcomingCard }
            }
            .padding(TTTheme.Spacing.md)
        }
        .navigationTitle("Today")
        .background(Color(.systemGroupedBackground))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                NavigationLink {
                    MembersView(tripID: tripID, tripName: tripName, onTripDeleted: onTripDeleted)
                } label: {
                    Image(systemName: "person.2")
                }
                .accessibilityLabel("Manage tribe")
            }
        }
        .task {
            for await items in environment.itineraryRepository.observeItems(tripID: tripID) {
                let now = environment.clock.now
                upcoming = ItineraryOrganizer.timeline(items)
                    .filter { $0.effectiveEnd >= now }
                    .prefix(3)
                    .map { $0 }
            }
        }
    }

    private var heroCard: some View {
        ZStack(alignment: .bottomLeading) {
            TTTheme.heroGradient
            VStack(alignment: .leading, spacing: TTTheme.Spacing.xs) {
                Text(tripName).font(.title.weight(.bold)).foregroundStyle(.white)
                Text("Ready for the adventure").font(.subheadline).foregroundStyle(.white.opacity(0.9))
            }
            .padding(TTTheme.Spacing.lg)
        }
        .frame(height: 160)
        .clipShape(RoundedRectangle(cornerRadius: TTTheme.Radius.large))
    }

    private var tribeCard: some View {
        NavigationLink {
            MembersView(tripID: tripID, tripName: tripName, onTripDeleted: onTripDeleted)
        } label: {
            TTCard {
                VStack(alignment: .leading, spacing: TTTheme.Spacing.sm) {
                    HStack {
                        Text("Your travel tribe").font(.headline)
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                    }
                    HStack(spacing: TTTheme.Spacing.md) {
                        ForEach(tribe.members) { member in
                            VStack {
                                TTAvatar(emoji: member.emoji, initials: member.initials, size: 52)
                                Text(member.name).font(.caption)
                            }
                        }
                        if tribe.members.isEmpty {
                            Text("Tap to add your first traveler")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .buttonStyle(.plain)
    }

    private var upcomingCard: some View {
        TTCard {
            VStack(alignment: .leading, spacing: TTTheme.Spacing.md) {
                Text("Up next").font(.headline)
                ForEach(upcoming) { item in
                    HStack {
                        Text(item.kind.emoji)
                        VStack(alignment: .leading) {
                            Text(item.title).font(.subheadline.weight(.medium))
                            Text(Display.time(item.startsAt, timeZoneID: item.timeZoneID))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
