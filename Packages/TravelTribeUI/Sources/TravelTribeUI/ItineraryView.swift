import SwiftUI
import TTApplication
import TTDesignSystem
import TTDomain
import TTFoundation
import TTItineraryEngine

/// The itinerary as a day-by-day agenda that can be added to, edited, and pruned. Items
/// are grouped by their stored trip day (not the device's zone) and flagged when two
/// overlap in time. All logic lives in `ItineraryModel`; this view only presents it.
struct ItineraryView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(TribeModel.self) private var tribe
    let tripID: TripID
    let dateRange: CalendarDateRange
    let homeTimeZoneID: String

    @State private var model: ItineraryModel?
    @State private var editingDraft: ItineraryDraft?

    var body: some View {
        Group {
            if let model {
                content(model)
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Itinerary")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    editingDraft = newDraft()
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("Add plan")
            }
        }
        .sheet(item: $editingDraft) { draft in
            EditItineraryItemView(draft: draft, dateRange: dateRange) { saved in
                Task { await model?.save(saved) }
            }
        }
        .task {
            let model = ItineraryModel(
                repo: environment.itineraryRepository,
                tripID: tripID,
                author: environment.currentUser.id,
                clock: environment.clock
            )
            self.model = model
            await model.start()
        }
    }

    @ViewBuilder
    private func content(_ model: ItineraryModel) -> some View {
        if !model.loaded {
            ProgressView()
        } else if model.isEmpty {
            TTEmptyState(emoji: "🗺️", title: "No plans yet",
                         message: "Tap + to add flights, stays, and activities to your itinerary.")
        } else {
            List {
                ForEach(model.days, id: \.day) { day in
                    if !day.items.isEmpty {
                        Section(Display.calendarDate(day.day)) {
                            ForEach(day.items) { item in
                                Button {
                                    editingDraft = ItineraryDraft(editing: item)
                                } label: {
                                    ItineraryRowView(
                                        item: item,
                                        hasConflict: model.conflictIDs.contains(item.id),
                                        goers: goers(for: item)
                                    )
                                }
                                .buttonStyle(.plain)
                                .swipeActions(edge: .trailing) {
                                    Button(role: .destructive) {
                                        Task { await model.delete(item.id) }
                                    } label: {
                                        Label("Remove", systemImage: "trash")
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    /// A blank draft anchored to the trip's start day at a sensible mid-morning time.
    private func newDraft() -> ItineraryDraft {
        let day = dateRange.start
        let start = day.startOfDay(timeZoneIdentifier: homeTimeZoneID)?
            .addingTimeInterval(9 * 3_600) ?? environment.clock.now
        return ItineraryDraft(
            tripID: tripID,
            day: day,
            startsAt: start,
            timeZoneID: homeTimeZoneID
        )
    }

    /// The tribe members going on an item, in tribe order.
    private func goers(for item: ItineraryItem) -> [TribeMember] {
        let ids = Set(item.participants)
        return tribe.members.filter { ids.contains($0.id) }
    }
}

/// Make a draft presentable as a sheet item.
extension ItineraryDraft: Identifiable {}

private struct ItineraryRowView: View {
    let item: ItineraryItem
    let hasConflict: Bool
    let goers: [TribeMember]

    var body: some View {
        HStack(alignment: .top, spacing: TTTheme.Spacing.md) {
            Text(item.kind.emoji).font(.title2)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title).font(.body.weight(.medium))
                Text(Display.time(item.startsAt, timeZoneID: item.timeZoneID))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let place = item.place {
                    Label(place.name, systemImage: "mappin.and.ellipse")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                if !goers.isEmpty {
                    goersRow
                }
            }
            Spacer()
            if hasConflict {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(TTTheme.warning)
                    .accessibilityLabel("Scheduling conflict")
            }
            Image(systemName: "chevron.right")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }

    private var goersRow: some View {
        HStack(spacing: -6) {
            ForEach(goers.prefix(5)) { member in
                TTAvatar(emoji: member.emoji, initials: member.initials, size: 24)
                    .overlay(Circle().stroke(Color(.systemBackground), lineWidth: 1.5))
            }
            if goers.count > 5 {
                Text("+\(goers.count - 5)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 8)
            }
        }
        .padding(.top, 2)
        .accessibilityLabel("\(goers.count) going")
    }
}
