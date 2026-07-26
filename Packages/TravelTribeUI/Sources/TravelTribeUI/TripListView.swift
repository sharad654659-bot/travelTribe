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
            let model = TripListModel(repo: environment.tripRepository, clock: environment.clock)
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
                LazyVStack(spacing: TTTheme.Spacing.md) {
                    ForEach(model.trips) { trip in
                        Button {
                            openedTrip = trip
                        } label: {
                            TripCard(trip: trip)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(TTTheme.Spacing.md)
            }
        }
    }
}

/// A trip summary card with a gradient hero and countdown.
private struct TripCard: View {
    let trip: TripSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                TTTheme.heroGradient
                    .frame(height: 120)
                VStack(alignment: .leading, spacing: TTTheme.Spacing.xs) {
                    Text(trip.name)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(.white)
                    Text(trip.destinationSummary)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.9))
                }
                .padding(TTTheme.Spacing.md)
            }

            HStack {
                Label(dateRangeText, systemImage: "calendar")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                countdownBadge
            }
            .padding(TTTheme.Spacing.md)
        }
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: TTTheme.Radius.large))
        .clipShape(RoundedRectangle(cornerRadius: TTTheme.Radius.large))
    }

    private var dateRangeText: String {
        "\(Display.shortDate(trip.dateRange.start)) – \(Display.shortDate(trip.dateRange.end))"
    }

    @ViewBuilder
    private var countdownBadge: some View {
        if trip.isUnderway {
            TTChip("Underway", systemImage: "airplane", tint: TTTheme.success)
        } else if let days = trip.daysUntilDeparture, days > 0 {
            TTChip("\(days) days to go", systemImage: "clock", tint: TTTheme.accent)
        } else if let days = trip.daysUntilDeparture, days <= 0 {
            TTChip("Completed", systemImage: "checkmark.seal", tint: .secondary)
        }
    }
}
