import SwiftUI
import TravelTribeUI

/// The application entry point. Deliberately tiny — all wiring lives in the UI package's
/// `AppEnvironment`, and all logic lives in `TravelTribeCore`. The app target exists only
/// to host the scene.
@main
struct TravelTribeApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}
