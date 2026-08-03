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
            // Chrome, not accent: the global tint colours plain/toolbar button TEXT
            // (Cancel, Save, +), and accent is now a light colour meant only for filled
            // capsule backgrounds with dark on-accent text — as running text it would be
            // low-contrast. Chrome is the "everything else" colour this redesign uses
            // for exactly that purpose.
            .tint(TTTheme.chrome)
    }
}
