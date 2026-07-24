import Foundation
import TTFoundation

/// User-facing formatting. This is the one layer where locale *should* apply — the core's
/// `Money.decimalString` is deliberately locale-free for stable storage, so the currency
/// symbol, grouping, and negative style are added here for display only.
enum Display {

    /// Formats money with its currency symbol, honouring the currency's real minor-unit
    /// scale (so JPY shows no decimals and KWD shows three), regardless of the device
    /// locale's own idea of that currency.
    static func money(_ money: Money) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = money.currency.code.rawValue
        formatter.minimumFractionDigits = Int(money.currency.minorUnitScale)
        formatter.maximumFractionDigits = Int(money.currency.minorUnitScale)

        let divisor = pow(10.0, Double(money.currency.minorUnitScale))
        let value = Double(money.minorUnits) / divisor
        return formatter.string(from: NSNumber(value: value))
            ?? "\(money.decimalString) \(money.currency.code)"
    }

    /// A signed balance rendered for display: "+€42.00" or "−€42.00".
    static func signedMoney(_ money: Money) -> String {
        let base = self.money(money.magnitude)
        if money.isZero { return base }
        return (money.isPositive ? "+" : "−") + base
    }

    static func calendarDate(_ date: CalendarDate) -> String {
        var components = DateComponents()
        components.year = date.year
        components.month = date.month
        components.day = date.day
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        guard let resolved = calendar.date(from: components) else { return date.description }
        return resolved.formatted(.dateTime.day().month(.abbreviated).year())
    }

    static func shortDate(_ date: CalendarDate) -> String {
        var components = DateComponents()
        components.year = date.year
        components.month = date.month
        components.day = date.day
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        guard let resolved = calendar.date(from: components) else { return date.description }
        return resolved.formatted(.dateTime.day().month(.abbreviated))
    }

    /// Time of day for an itinerary item, rendered in the item's own zone.
    static func time(_ instant: Date, timeZoneID: String) -> String {
        var style = Date.FormatStyle.dateTime.hour().minute()
        if let zone = TimeZone(identifier: timeZoneID) {
            style.timeZone = zone
        }
        return instant.formatted(style)
    }
}
