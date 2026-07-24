import SwiftUI
import TTDesignSystem
import TTDomain
import TTFoundation

/// A single trip, presented as a tab bar over its feature areas. The three real features
/// (Itinerary, Expenses) sit alongside a Dashboard and a "More" grid of the areas still to
/// be built.
struct TripDetailView: View {
    let tripID: TripID
    let tripName: String
    let baseCurrency: Currency

    var body: some View {
        TabView {
            Tab("Today", systemImage: "sun.max") {
                DashboardView(tripID: tripID, tripName: tripName)
            }
            Tab("Itinerary", systemImage: "map") {
                ItineraryView(tripID: tripID)
            }
            Tab("Expenses", systemImage: "creditcard") {
                ExpensesView(tripID: tripID, baseCurrency: baseCurrency)
            }
            Tab("More", systemImage: "ellipsis.circle") {
                MoreView(tripName: tripName)
            }
        }
        .navigationTitle(tripName)
        .navigationBarTitleDisplayMode(.inline)
    }
}
