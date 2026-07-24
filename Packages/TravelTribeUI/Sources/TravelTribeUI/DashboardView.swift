import SwiftUI
import TTDesignSystem
import TTDomain
import TTFoundation
import TTItineraryEngine
import TTRepositoryInterfaces

/// The "Today" tab: a countdown hero plus the next few itinerary items and the trip's
/// travel tribe, so the trip's status is legible at a glance.
struct DashboardView: View {
    @Environment(AppEnvironment.self) private var environment
    let tripID: TripID
    let tripName: String

    @State private var upcoming: [ItineraryItem] = []

    var body: some View {
        NavigationStack {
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
        TTCard {
            VStack(alignment: .leading, spacing: TTTheme.Spacing.sm) {
                Text("Your travel tribe").font(.headline)
                HStack(spacing: TTTheme.Spacing.md) {
                    ForEach(SampleRoster.members(currentUser: environment.currentUser.id), id: \.self) { member in
                        VStack {
                            TTAvatar(
                                emoji: SampleRoster.emoji(for: member, currentUser: environment.currentUser.id),
                                initials: SampleRoster.initials(for: member, currentUser: environment.currentUser.id),
                                size: 52
                            )
                            Text(SampleRoster.name(for: member, currentUser: environment.currentUser.id))
                                .font(.caption)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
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
