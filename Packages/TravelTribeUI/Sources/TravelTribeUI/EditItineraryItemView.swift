import SwiftUI
import TTApplication
import TTDesignSystem
import TTDomain
import TTFoundation

/// A form to add or edit an itinerary item: type, title, day, start/end time, and notes.
/// Times are entered and composed in the trip's own time zone.
struct EditItineraryItemView: View {
    @Environment(\.dismiss) private var dismiss

    private let draft: ItineraryDraft
    private let dateRange: CalendarDateRange
    private let onSave: (ItineraryDraft) -> Void

    @State private var title: String
    @State private var type: ItineraryItemType
    @State private var dayDate: Date
    @State private var startTime: Date
    @State private var endTime: Date
    @State private var hasEnd: Bool
    @State private var notes: String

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
        _notes = State(initialValue: draft.notes)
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
        }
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
        let startsAt = combine(day: dayDate, time: startTime)
        updated.startsAt = startsAt
        updated.endsAt = hasEnd ? combine(day: dayDate, time: endTime) : nil
        updated.day = CalendarDate(instant: startsAt, timeZoneIdentifier: draft.timeZoneID) ?? draft.day
        onSave(updated)
        dismiss()
    }
}
