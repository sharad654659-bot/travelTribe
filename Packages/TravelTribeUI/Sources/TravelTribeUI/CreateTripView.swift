import SwiftUI
import TTDesignSystem
import TTDomain
import TTFoundation

/// A form to create a new trip. Produces a fully-formed `Trip` and hands it back; the
/// caller persists it.
struct CreateTripView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss

    let onCreate: (Trip) -> Void

    @State private var name = ""
    @State private var start = Date()
    @State private var end = Date().addingTimeInterval(60 * 60 * 24 * 7)
    @State private var currencyCode = "EUR"
    @State private var summary = ""

    private let currencyOptions = ["EUR", "USD", "GBP", "JPY", "INR", "AUD", "CAD", "CHF"]

    var body: some View {
        NavigationStack {
            Form {
                Section("Trip") {
                    TextField("Trip name", text: $name)
                    TextField("Description", text: $summary, axis: .vertical)
                        .lineLimit(2...4)
                }
                Section("Dates") {
                    DatePicker("Start", selection: $start, displayedComponents: .date)
                    DatePicker("End", selection: $end, in: start..., displayedComponents: .date)
                }
                Section("Currency") {
                    Picker("Base currency", selection: $currencyCode) {
                        ForEach(currencyOptions, id: \.self) { Text($0).tag($0) }
                    }
                }
            }
            .navigationTitle("New Trip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") { create() }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func create() {
        guard let trip = buildTrip() else { return }
        onCreate(trip)
        dismiss()
    }

    private func buildTrip() -> Trip? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current

        func calendarDate(from date: Date) -> CalendarDate? {
            let parts = calendar.dateComponents([.year, .month, .day], from: date)
            guard let y = parts.year, let m = parts.month, let d = parts.day else { return nil }
            return CalendarDate(year: y, month: m, day: d)
        }

        guard
            let startDay = calendarDate(from: start),
            let endDay = calendarDate(from: end),
            let code = CurrencyCode(rawValue: currencyCode)
        else { return nil }

        // The date picker clamps end to >= start, but guard anyway so an inverted range
        // can never be constructed.
        guard let range = CalendarDateRange(start: startDay, end: max(startDay, endDay)) else {
            return nil
        }

        return Trip(
            id: TripID.generate(),
            name: name.trimmingCharacters(in: .whitespaces),
            dateRange: range,
            homeTimeZoneID: TimeZone.current.identifier,
            baseCurrency: CurrencyRegistry.currency(for: code),
            summary: summary,
            metadata: RecordMetadata.created(by: environment.currentUser.id, at: environment.clock.now)
        )
    }
}
