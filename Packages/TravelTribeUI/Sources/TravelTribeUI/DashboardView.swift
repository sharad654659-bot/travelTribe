import SwiftUI
import TTApplication
import TTDesignSystem
import TTDomain
import TTFoundation
import TTItineraryEngine
import TTRepositoryInterfaces

/// The "Today" tab: a photo hero (falling back to a plain plate until the trip has a
/// cover photo) plus the next few itinerary items and the trip's travel tribe, so the
/// trip's status is legible at a glance.
struct DashboardView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(TribeModel.self) private var tribe
    let tripID: TripID
    let tripName: String
    let dateRange: CalendarDateRange
    let homeTimeZoneID: String
    /// Closes the whole trip screen (the fullScreenCover owned by the trip list), for use
    /// after the trip itself is deleted from within Members.
    let onTripDeleted: () -> Void

    @State private var upcoming: [ItineraryItem] = []
    @State private var coverImage: MediaRef?
    @State private var isFavorite = false

    var body: some View {
        // Lives inside the trip's TabView / shared navigation stack — no inner stack.
        ScrollView {
            VStack(spacing: 0) {
                ZStack(alignment: .bottomTrailing) {
                    heroPhoto
                        .frame(height: 280)
                        .clipped()
                    TTCircleButton(systemImage: isFavorite ? "star.fill" : "star", size: 56) {
                        Task { await toggleFavorite() }
                    }
                    .overlay(Circle().strokeBorder(TTTheme.background, lineWidth: 2.5))
                    .padding(.trailing, 22)
                    .offset(y: 28)
                }
                .zIndex(1)

                VStack(alignment: .leading, spacing: TTTheme.Spacing.lg) {
                    tribeCard
                    if !upcoming.isEmpty { upcomingCard }
                }
                .padding(TTTheme.Spacing.md)
                .padding(.top, TTTheme.Spacing.xl)
            }
        }
        .navigationTitle("Today")
        .background(TTTheme.background)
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
        .task {
            if let trip = try? await environment.tripRepository.trip(id: tripID) {
                coverImage = trip.coverImage
                isFavorite = trip.isFavorite
            }
        }
    }

    private func toggleFavorite() async {
        isFavorite.toggle()
        try? await toggleTripFavorite(
            tripID: tripID, currentUserID: environment.currentUser.id,
            repo: environment.tripRepository, clock: environment.clock
        )
    }

    private var statusText: String {
        guard let today = CalendarDate(instant: environment.clock.now, timeZoneIdentifier: homeTimeZoneID) else {
            return "Ready for the adventure"
        }
        if dateRange.contains(today) { return "Underway" }
        let days = today.days(until: dateRange.start)
        if days > 0 { return "\(days) days to go" }
        return "Ready for the adventure"
    }

    @ViewBuilder
    private var heroPhoto: some View {
        ZStack(alignment: .bottomLeading) {
            Group {
                if let remoteURL = coverImage?.remoteURL, let url = URL(string: remoteURL) {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFill()
                        } else {
                            TTTheme.surfaceSecondary
                        }
                    }
                } else {
                    TTTheme.surfaceSecondary
                }
            }
            TTTheme.scrimTop
            TTTheme.scrimBottom
            VStack(alignment: .leading, spacing: TTTheme.Spacing.sm) {
                TTPhotoBadge(statusText.uppercased())
                Text(tripName)
                    .font(TTTheme.Typography.screenTitle)
                    .foregroundStyle(.white)
            }
            .padding(TTTheme.Spacing.lg)
        }
    }

    private var tribeCard: some View {
        NavigationLink {
            MembersView(tripID: tripID, tripName: tripName, onTripDeleted: onTripDeleted)
        } label: {
            TTCard {
                VStack(alignment: .leading, spacing: TTTheme.Spacing.sm) {
                    HStack {
                        Text("Your travel tribe").font(TTTheme.Typography.sectionTitle)
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                    }
                    HStack(spacing: TTTheme.Spacing.md) {
                        ForEach(tribe.members) { member in
                            VStack {
                                TTAvatar(
                                    emoji: member.emoji, initials: member.initials, size: 56,
                                    isCurrentUser: member.id == environment.currentUser.id
                                )
                                Text(member.name).font(TTTheme.Typography.meta)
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
                Text("Up next").font(TTTheme.Typography.sectionTitle)
                ForEach(upcoming) { item in
                    HStack {
                        Text(item.kind.emoji)
                        VStack(alignment: .leading) {
                            Text(item.title).font(TTTheme.Typography.rowTitle)
                            Text(Display.time(item.startsAt, timeZoneID: item.timeZoneID))
                                .font(TTTheme.Typography.meta).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
