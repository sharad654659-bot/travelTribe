import SwiftUI
import TTApplication
import TTDesignSystem
import TTDomain
import TTFoundation

/// Confirms when and what type of itinerary entry an accepted suggestion becomes.
/// "Approved suggestions automatically update the itinerary" — this is the one small
/// decision (day, time, and type) that a free-text suggestion cannot supply on its own.
struct AcceptSuggestionView: View {
    @Environment(\.dismiss) private var dismiss
    let suggestionTitle: String
    let defaultType: ItineraryItemType
    let dateRange: CalendarDateRange
    let homeTimeZoneID: String
    let onConfirm: (ItineraryItemType, CalendarDate, Date) -> Void

    @State private var type: ItineraryItemType
    @State private var dayDate: Date
    @State private var startTime: Date

    init(
        suggestionTitle: String,
        defaultType: ItineraryItemType,
        dateRange: CalendarDateRange,
        homeTimeZoneID: String,
        onConfirm: @escaping (ItineraryItemType, CalendarDate, Date) -> Void
    ) {
        self.suggestionTitle = suggestionTitle
        self.defaultType = defaultType
        self.dateRange = dateRange
        self.homeTimeZoneID = homeTimeZoneID
        self.onConfirm = onConfirm
        _type = State(initialValue: defaultType)
        _dayDate = State(initialValue: dateRange.start.startOfDay(timeZoneIdentifier: homeTimeZoneID) ?? Date())
        _startTime = State(initialValue: dateRange.start.startOfDay(timeZoneIdentifier: homeTimeZoneID)?
            .addingTimeInterval(10 * 3_600) ?? Date())
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(suggestionTitle).font(.headline)
                }
                Section("Add to itinerary as") {
                    Picker("Type", selection: $type) {
                        ForEach(ItineraryItemType.allCases) { type in
                            Text("\(type.emoji)  \(type.label)").tag(type)
                        }
                    }
                }
                Section("When") {
                    DatePicker("Day", selection: $dayDate, in: dayBounds, displayedComponents: .date)
                    DatePicker("Starts", selection: $startTime, displayedComponents: .hourAndMinute)
                }
            }
            .environment(\.timeZone, TimeZone(identifier: homeTimeZoneID) ?? .current)
            .navigationTitle("Accept Suggestion")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add to Itinerary") { confirm() }
                }
            }
        }
    }

    private var tzCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: homeTimeZoneID) ?? .current
        return calendar
    }

    private var dayBounds: ClosedRange<Date> {
        let lower = dateRange.start.startOfDay(timeZoneIdentifier: homeTimeZoneID) ?? .distantPast
        let upper = (dateRange.end.startOfDay(timeZoneIdentifier: homeTimeZoneID) ?? .distantFuture)
            .addingTimeInterval(86_399)
        return lower...max(lower, upper)
    }

    private func confirm() {
        let d = tzCalendar.dateComponents([.year, .month, .day], from: dayDate)
        let t = tzCalendar.dateComponents([.hour, .minute], from: startTime)
        var parts = DateComponents()
        parts.year = d.year
        parts.month = d.month
        parts.day = d.day
        parts.hour = t.hour
        parts.minute = t.minute
        let startsAt = tzCalendar.date(from: parts) ?? dayDate
        let day = CalendarDate(instant: startsAt, timeZoneIdentifier: homeTimeZoneID)
            ?? dateRange.start

        onConfirm(type, day, startsAt)
        dismiss()
    }
}
