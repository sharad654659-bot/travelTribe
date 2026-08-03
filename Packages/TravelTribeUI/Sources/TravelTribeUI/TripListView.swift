import SwiftUI
import TTApplication
import TTDesignSystem
import TTDomain
import TTFoundation

/// The home screen: every trip the user is part of, with a live departure countdown.
struct TripListView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var model: TripListModel?
    @State private var showingCreate = false
    /// The trip opened full-screen. A trip's detail is its own TabView with per-tab
    /// navigation, so it is presented as a cover rather than pushed — that keeps each
    /// tab's toolbar (the "+" buttons) working instead of being swallowed by an outer stack.
    @State private var openedTrip: TripSummary?

    var body: some View {
        NavigationStack {
            Group {
                if let model {
                    content(model)
                } else {
                    ProgressView()
                }
            }
            .background(TTTheme.background)
            .navigationTitle("Travel Tribe")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showingCreate = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                    }
                    .accessibilityLabel("New trip")
                }
            }
            .sheet(isPresented: $showingCreate) {
                CreateTripView { trip in
                    Task { await model?.createTrip(trip) }
                }
            }
        }
        .fullScreenCover(item: $openedTrip) { trip in
            TripDetailView(
                tripID: trip.id,
                tripName: trip.name,
                baseCurrency: trip.baseCurrency,
                dateRange: trip.dateRange,
                homeTimeZoneID: trip.homeTimeZoneID
            )
            .environment(environment)
        }
        .task {
            let model = TripListModel(
                repo: environment.tripRepository,
                clock: environment.clock,
                currentUserID: environment.currentUser.id
            )
            self.model = model
            await model.start()
        }
    }

    @ViewBuilder
    private func content(_ model: TripListModel) -> some View {
        if model.trips.isEmpty {
            TTEmptyState(
                emoji: "🧳",
                title: "No trips yet",
                message: "Tap + to plan your first adventure with your travel tribe."
            )
        } else {
            ScrollView {
                // A manual 2-column layout (rather than LazyVGrid) — paired rows, with a
                // Spacer() filling the second slot on a trailing odd item.
                VStack(spacing: TTTheme.Spacing.md) {
                    ForEach(Array(pairs(model.trips)), id: \.0.id) { first, second in
                        HStack(alignment: .top, spacing: TTTheme.Spacing.sm) {
                            TripCard(
                                trip: first,
                                onOpen: { openedTrip = first },
                                onToggleFavorite: { Task { await model.toggleFavorite(first.id) } }
                            )
                            if let second {
                                TripCard(
                                    trip: second,
                                    onOpen: { openedTrip = second },
                                    onToggleFavorite: { Task { await model.toggleFavorite(second.id) } }
                                )
                            } else {
                                Color.clear.frame(maxWidth: .infinity)
                            }
                        }
                    }
                }
                .padding(TTTheme.Spacing.md)
            }
        }
    }

    /// Chunks trips into left/right pairs for a 2-column layout, `nil` filling a
    /// trailing odd item's partner slot.
    private func pairs(_ trips: [TripSummary]) -> [(TripSummary, TripSummary?)] {
        stride(from: 0, to: trips.count, by: 2).map { i in
            (trips[i], i + 1 < trips.count ? trips[i + 1] : nil)
        }
    }
}

/// A trip summary card: a photo tile (or a plain fallback plate, if no cover photo has
/// been set yet) with a floating favourite button and a status badge, and the name/date
/// below.
private struct TripCard: View {
    let trip: TripSummary
    let onOpen: () -> Void
    let onToggleFavorite: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            photo
                .overlay(alignment: .topTrailing) {
                    TTCircleButton(
                        systemImage: trip.isFavorite ? "star.fill" : "star",
                        size: 34,
                        action: onToggleFavorite
                    )
                    .padding(10)
                }
                .overlay(alignment: .bottomLeading) {
                    statusBadge.padding(10)
                }
                .frame(height: 196)
                .clipShape(RoundedRectangle(cornerRadius: TTTheme.Radius.large))

            VStack(alignment: .leading, spacing: 2) {
                Text(trip.name)
                    .font(TTTheme.Typography.rowTitle)
                    .lineLimit(2)
                Text(dateRangeText)
                    .font(TTTheme.Typography.meta)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
    }

    @ViewBuilder
    private var photo: some View {
        if let remoteURL = trip.coverImage?.remoteURL, let url = URL(string: remoteURL) {
            AsyncImage(url: url) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFill()
                } else {
                    TTTheme.surfaceSecondary
                }
            }
        } else {
            TTTheme.surfaceSecondary.overlay(Text("🧳").font(.system(size: 40)))
        }
    }

    private var dateRangeText: String {
        "\(Display.shortDate(trip.dateRange.start)) – \(Display.shortDate(trip.dateRange.end))"
    }

    @ViewBuilder
    private var statusBadge: some View {
        if trip.isUnderway {
            TTPhotoBadge("Underway", systemImage: "airplane")
        } else if let days = trip.daysUntilDeparture, days > 0 {
            TTPhotoBadge("\(days) days to go", systemImage: "clock")
        } else {
            TTPhotoBadge("Completed", systemImage: "checkmark.seal")
        }
    }
}
