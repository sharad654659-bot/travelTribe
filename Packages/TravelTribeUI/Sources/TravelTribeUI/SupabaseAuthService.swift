import Foundation
import Observation
import Supabase
import TTPersistenceSwiftData

/// Thin wrapper around `SupabaseClient.auth`, exposing the current session as observable
/// SwiftUI state. This is the one place the app talks to Supabase Auth directly —
/// `RootView` reads `session` to decide whether to show `LoginView` or the signed-in app.
@Observable
@MainActor
public final class SupabaseAuthService {
    public let client: SupabaseClient
    public private(set) var session: Session?
    /// `false` until the very first auth-state event arrives (Supabase restoring a
    /// persisted session from Keychain, or confirming there isn't one) — lets `RootView`
    /// show a loading state instead of flashing the login screen for a signed-in user
    /// whose session just hasn't loaded yet.
    public private(set) var hasCheckedSession = false

    public init() {
        client = SupabaseClient(
            supabaseURL: SupabaseConfig.projectURL,
            supabaseKey: SupabaseConfig.publishableKey
        )
    }

    /// Starts observing auth state changes. Call once, from a `.task` — runs until the
    /// view it's attached to disappears.
    public func observeAuthState() async {
        for await (_, session) in client.auth.authStateChanges {
            self.session = session
            hasCheckedSession = true
        }
    }

    @discardableResult
    public func signIn(email: String, password: String) async throws -> Session {
        try await client.auth.signIn(email: email, password: password)
    }

    /// Returns `nil` when Supabase requires email confirmation before a session is
    /// issued (the project default) — the caller should tell the user to check their
    /// inbox and switch to the login tab, rather than treating this as an error.
    public func signUp(email: String, password: String) async throws -> Session? {
        let response = try await client.auth.signUp(email: email, password: password)
        return response.session
    }

    public func signOut() async throws {
        try await client.auth.signOut()
    }
}
