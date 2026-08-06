import SwiftUI
import TTApplication
import TTDesignSystem
import TTDomain
import TTFoundation

/// A form to add or edit an itinerary item: type, title, day, start/end time, and notes.
/// Times are entered and composed in the trip's own time zone.
struct EditItineraryItemView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(TribeModel.self) private var tribe

    private let draft: ItineraryDraft
    private let dateRange: CalendarDateRange
    private let onSave: (ItineraryDraft) -> Void

    @State private var title: String
    @State private var type: ItineraryItemType
    @State private var dayDate: Date
    @State private var startTime: Date
    @State private var endTime: Date
    @State private var hasEnd: Bool
    @State private var addressText: String
    @State private var notes: String
    @State private var participants: Set<TravelerID>
    @State private var didSeedParticipants = false

    init(draft: ItineraryDraft, dateRange: CalendarDateRange, onSave: @escaping (ItineraryDraft) -> Void) {
        self.draft = draft
        self.dateRange = dateRange
        self.onSave = onSave
        _title = State(initialValue: draft.title)
        _type = State(initialValue: draft.type)
        _dayDate = State(initialValue: draft.day.startOfDay(timeZoneIdentifier: draft.timeZoneID) ?? draft.startsAt)
        _startTime = State(initialValue: draft.startsAt)
        _endTime = State(initialValue: draft.endsAt ?? draft.startsAt.addingTimeInterval(3_600))
        _hasEnd = State(initialValue: draft.endsAt != nil)
        _addressText = State(initialValue: draft.place?.name ?? "")
        _notes = State(initialValue: draft.notes)
        _participants = State(initialValue: Set(draft.participants))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Plan") {
                    TextField("Title", text: $title)
                    Picker("Type", selection: $type) {
                        ForEach(ItineraryItemType.allCases) { type in
                            Text("\(type.emoji)  \(type.label)").tag(type)
                        }
                    }
                }

                Section("When") {
                    DatePicker("Day", selection: $dayDate, in: dayBounds, displayedComponents: .date)
                    DatePicker("Starts", selection: $startTime, displayedComponents: .hourAndMinute)
                    Toggle("Set end time", isOn: $hasEnd)
                    if hasEnd {
                        DatePicker("Ends", selection: $endTime, displayedComponents: .hourAndMinute)
                    }
                }

                Section("Address") {
                    TextField("Address", text: $addressText)
                    if !addressText.trimmingCharacters(in: .whitespaces).isEmpty {
                        HStack {
                            Button {
                                if let url = mapsSearchURL(scheme: .apple) { openURL(url) }
                            } label: {
                                Label("Apple Maps", systemImage: "map")
                            }
                            Spacer()
                            Button {
                                if let url = mapsSearchURL(scheme: .google) { openURL(url) }
                            } label: {
                                Label("Google Maps", systemImage: "map.fill")
                            }
                        }
                        .font(.subheadline)
                    }
                }

                Section {
                    ForEach(tribe.members) { member in
                        Button {
                            toggle(member.id)
                        } label: {
                            HStack(spacing: TTTheme.Spacing.md) {
                                TTAvatar(emoji: member.emoji, initials: member.initials, size: 32)
                                Text(member.name).foregroundStyle(.primary)
                                Spacer()
                                if participants.contains(member.id) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(TTTheme.chrome)
                                } else {
                                    Image(systemName: "circle")
                                        .foregroundStyle(.tertiary)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("Who's going")
                } footer: {
                    Text("Tap to include tribe members in this plan.")
                }

                Section("Notes") {
                    TextField("Notes", text: $notes, axis: .vertical)
                        .lineLimit(2...4)
                }
            }
            // Show and edit dates/times in the trip's own zone, so the picker matches the
            // agenda (an 8:00 AM Rome flight reads as 8:00 AM here, not the device's zone).
            .environment(\.timeZone, TimeZone(identifier: draft.timeZoneID) ?? .current)
            .navigationTitle(draft.isEditing ? "Edit Plan" : "New Plan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .task {
                // A brand-new plan defaults to the whole tribe going; the user can
                // deselect anyone. An edited plan keeps its saved participants.
                guard !didSeedParticipants else { return }
                didSeedParticipants = true
                if !draft.isEditing && participants.isEmpty {
                    participants = Set(tribe.members.map(\.id))
                }
            }
        }
    }

    private func toggle(_ id: TravelerID) {
        if participants.contains(id) { participants.remove(id) } else { participants.insert(id) }
    }

    private var tzCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: draft.timeZoneID) ?? .current
        return calendar
    }

    private var dayBounds: ClosedRange<Date> {
        let tz = draft.timeZoneID
        let lower = dateRange.start.startOfDay(timeZoneIdentifier: tz) ?? .distantPast
        let upper = (dateRange.end.startOfDay(timeZoneIdentifier: tz) ?? .distantFuture)
            .addingTimeInterval(86_399)
        return lower...max(lower, upper)
    }

    /// Combines the chosen day with a chosen time-of-day, both interpreted in the trip's zone.
    private func combine(day: Date, time: Date) -> Date {
        let d = tzCalendar.dateComponents([.year, .month, .day], from: day)
        let t = tzCalendar.dateComponents([.hour, .minute], from: time)
        var parts = DateComponents()
        parts.year = d.year
        parts.month = d.month
        parts.day = d.day
        parts.hour = t.hour
        parts.minute = t.minute
        return tzCalendar.date(from: parts) ?? day
    }

    private func save() {
        var updated = draft
        updated.title = title
        updated.type = type
        updated.notes = notes
        // Keep participants in the tribe's canonical order.
        updated.participants = tribe.members.map(\.id).filter { participants.contains($0) }
        let startsAt = combine(day: dayDate, time: startTime)
        updated.startsAt = startsAt
        updated.endsAt = hasEnd ? combine(day: dayDate, time: endTime) : nil
        updated.day = CalendarDate(instant: startsAt, timeZoneIdentifier: draft.timeZoneID) ?? draft.day
        let address = addressText.trimmingCharacters(in: .whitespaces)
        updated.place = address.isEmpty ? nil : PlaceRef(name: address, latitude: 0, longitude: 0)
        onSave(updated)
        dismiss()
    }

    private enum MapsScheme { case apple, google }

    private func mapsSearchURL(scheme: MapsScheme) -> URL? {
        let query = addressText.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return nil }
        switch scheme {
        case .apple:
            var components = URLComponents(string: "https://maps.apple.com/")
            components?.queryItems = [URLQueryItem(name: "q", value: query)]
            return components?.url
        case .google:
            var components = URLComponents(string: "https://www.google.com/maps/search/")
            components?.queryItems = [URLQueryItem(name: "api", value: "1"), URLQueryItem(name: "query", value: query)]
            return components?.url
        }
    }
}
