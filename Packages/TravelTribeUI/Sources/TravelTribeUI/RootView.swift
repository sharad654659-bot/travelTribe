import SwiftUI
import TTDesignSystem
import TTDomain

/// The app's entry view. Owns the `AppEnvironment` and shows the trip list; individual
/// trips push onto a navigation stack.
public struct RootView: View {
    @State private var environment: AppEnvironment
    @State private var didSeed = false

    public init(inMemory: Bool = false) {
        _environment = State(initialValue: AppEnvironment(inMemory: inMemory))
    }

    public var body: some View {
        TripListView()
            .environment(environment)
            .task {
                guard !didSeed else { return }
                didSeed = true
                await environment.seedSampleDataIfNeeded()
            }
            .tint(TTTheme.accent)
    }
}
