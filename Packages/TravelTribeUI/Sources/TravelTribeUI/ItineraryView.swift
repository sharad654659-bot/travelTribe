import SwiftUI
import TTDesignSystem
import TTDomain
import TTFoundation
import TTItineraryEngine
import TTRepositoryInterfaces

/// The itinerary as a day-by-day agenda. Items are grouped by their stored trip day (not
/// the device's zone) and flagged when two overlap in time.
struct ItineraryView: View {
    @Environment(AppEnvironment.self) private var environment
    let tripID: TripID

    @State private var days: [ItineraryDay] = []
    @State private var conflicts: Set<ItineraryItemID> = []
    @State private var loaded = false

    var body: some View {
        // Lives inside the trip's TabView / shared navigation stack — no inner stack.
        Group {
            if !loaded {
                ProgressView()
            } else if days.allSatisfy(\.items.isEmpty) {
                TTEmptyState(emoji: "🗺️", title: "No plans yet",
                             message: "Add flights, stays, and activities to build your itinerary.")
            } else {
                List {
                    ForEach(days, id: \.day) { day in
                        if !day.items.isEmpty {
                            Section(Display.calendarDate(day.day)) {
                                ForEach(day.items) { item in
                                    ItineraryRowView(
                                        item: item,
                                        hasConflict: conflicts.contains(item.id)
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Itinerary")
        .task {
            for await items in environment.itineraryRepository.observeItems(tripID: tripID) {
                present(items)
            }
        }
    }

    private func present(_ items: [ItineraryItem]) {
        loaded = true
        // Derive the day range from the items themselves, so the agenda is correct no
        // matter when the trip is (a hardcoded window silently hid items on other dates).
        let live = items.filter { !$0.metadata.isDeleted }
        if let earliest = live.map(\.day).min(), let latest = live.map(\.day).max(),
           let range = CalendarDateRange(start: earliest, end: latest) {
            days = ItineraryOrganizer.groupByDay(items, across: range)
        } else {
            days = []
        }
        let clashes = ConflictDetector.conflicts(in: items)
        conflicts = Set(clashes.flatMap { [$0.first, $0.second] })
    }
}

private struct ItineraryRowView: View {
    let item: ItineraryItem
    let hasConflict: Bool

    var body: some View {
        HStack(alignment: .top, spacing: TTTheme.Spacing.md) {
            Text(item.kind.emoji).font(.title2)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.body.weight(.medium))
                Text(Display.time(item.startsAt, timeZoneID: item.timeZoneID))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let place = item.place {
                    Label(place.name, systemImage: "mappin.and.ellipse")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if hasConflict {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(TTTheme.warning)
                    .accessibilityLabel("Scheduling conflict")
            }
        }
        .padding(.vertical, 2)
    }
}
