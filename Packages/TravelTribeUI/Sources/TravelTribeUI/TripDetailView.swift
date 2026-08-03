import SwiftUI
import TTApplication
import TTDesignSystem
import TTDomain
import TTFoundation

/// A single trip, presented as a tab bar over its feature areas. The three real features
/// (Itinerary, Expenses) sit alongside a Dashboard and a "More" grid of the areas still to
/// be built.
struct TripDetailView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    let tripID: TripID
    let tripName: String
    let baseCurrency: Currency
    let dateRange: CalendarDateRange
    let homeTimeZoneID: String

    /// The tribe roster, created once here and shared with every tab, so a member added on
    /// the Members screen is instantly visible in expenses, the dashboard, and elsewhere.
    @State private var tribe: TribeModel?

    var body: some View {
        Group {
            if let tribe {
                // Each tab owns its OWN NavigationStack. That is what makes a tab's
                // `.toolbar` (the "+" buttons) actually render — a toolbar declared on tab
                // content does not attach to a navigation stack that lives *outside* the
                // TabView, which is why the buttons were missing. A leading "Trips" button
                // closes back to the list, since this screen is presented full-screen.
                TabView {
                    Tab("Today", systemImage: "sun.max") {
                        NavigationStack {
                            DashboardView(
                                tripID: tripID,
                                tripName: tripName,
                                dateRange: dateRange,
                                homeTimeZoneID: homeTimeZoneID,
                                onTripDeleted: { dismiss() }
                            )
                            .toolbar { closeButton }
                        }
                    }
                    Tab("Itinerary", systemImage: "map") {
                        NavigationStack {
                            ItineraryView(
                                tripID: tripID,
                                dateRange: dateRange,
                                homeTimeZoneID: homeTimeZoneID
                            )
                            .toolbar { closeButton }
                        }
                    }
                    Tab("Expenses", systemImage: "creditcard") {
                        NavigationStack {
                            ExpensesView(tripID: tripID, baseCurrency: baseCurrency)
                                .toolbar { closeButton }
                        }
                    }
                    Tab("Chat", systemImage: "bubble.left.and.bubble.right") {
                        NavigationStack {
                            ChatView(tripID: tripID, tripName: tripName)
                                .toolbar { closeButton }
                        }
                    }
                    Tab("More", systemImage: "ellipsis.circle") {
                        NavigationStack {
                            MoreView(
                                tripID: tripID, tripName: tripName,
                                dateRange: dateRange, homeTimeZoneID: homeTimeZoneID,
                                baseCurrency: baseCurrency
                            )
                            .toolbar { closeButton }
                        }
                    }
                }
                .environment(tribe)
            } else {
                ProgressView()
            }
        }
        .task {
            guard tribe == nil else { return }
            let model = TribeModel(
                repo: environment.membershipRepository,
                tripID: tripID,
                currentUser: environment.currentUser.id,
                clock: environment.clock
            )
            tribe = model
            await model.start()
        }
    }

    @ToolbarContentBuilder
    private var closeButton: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button {
                dismiss()
            } label: {
                Label("Trips", systemImage: "chevron.left")
            }
        }
    }
}
