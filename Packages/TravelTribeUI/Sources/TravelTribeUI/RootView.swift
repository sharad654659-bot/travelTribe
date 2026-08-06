import Supabase
import SwiftUI
import TTDesignSystem
import TTDomain
import TTPersistenceSwiftData

/// The app's entry view. Gates on a real Supabase Auth session — signed out shows
/// `LoginView`; signed in resolves (or creates, on first sign-up) the local `Traveler`
/// profile for that account, then hands off to `SignedInRootView`.
public struct RootView: View {
    @State private var authService = SupabaseAuthService()
    @State private var container: PersistenceContainer?
    @State private var currentUser: Traveler?
    @State private var pendingDisplayName: String?
    let inMemory: Bool

    public init(inMemory: Bool = false) {
        self.inMemory = inMemory
    }

    public var body: some View {
        Group {
            if !authService.hasCheckedSession {
                ProgressView()
            } else if authService.session == nil {
                LoginView(authService: authService) { name in
                    pendingDisplayName = name
                }
            } else if let container, let currentUser {
                SignedInRootView(container: container, currentUser: currentUser)
            } else {
                ProgressView()
            }
        }
        .task { await authService.observeAuthState() }
        .task(id: authService.session?.user.id) {
            guard let session = authService.session else {
                container = nil
                currentUser = nil
                return
            }
            await resolveSession(session)
        }
    }

    /// Resolves the signed-in user's local `Traveler` profile — an existing one if this
    /// device already has local data for this account, or a freshly-created one (using the
    /// name collected at registration, falling back to the email's local part) if not.
    private func resolveSession(_ session: Session) async {
        let store: PersistenceContainer
        if let container {
            store = container
        } else {
            do {
                store = try PersistenceContainer(inMemory: inMemory)
            } catch {
                // A store that cannot open is unrecoverable; fail loudly rather than limp
                // on with no persistence.
                fatalError("Could not open the Travel Tribe store: \(error)")
            }
            container = store
        }

        guard let travelerID = TravelerID(uuidString: session.user.id.uuidString) else { return }
        let repository = store.travelerRepository()

        if let existing = try? await repository.traveler(id: travelerID) {
            currentUser = existing
            pendingDisplayName = nil
            return
        }

        let displayName = pendingDisplayName
            ?? session.user.email?.split(separator: "@").first.map(String.init)
            ?? "You"
        let traveler = Traveler(
            id: travelerID,
            displayName: displayName,
            email: session.user.email,
            metadata: .created(by: travelerID, at: Date())
        )
        try? await repository.upsert(traveler)
        currentUser = traveler
        pendingDisplayName = nil
    }
}

/// The signed-in app: owns the `AppEnvironment` and shows the trip list; individual trips
/// push onto a navigation stack. Split out from `RootView` so `AppEnvironment` — which
/// needs a resolved `Traveler` up front — is only ever constructed once a session exists.
private struct SignedInRootView: View {
    @State private var environment: AppEnvironment
    @State private var didStartUp = false

    init(container: PersistenceContainer, currentUser: Traveler) {
        _environment = State(initialValue: AppEnvironment(container: container, currentUser: currentUser))
    }

    var body: some View {
        TripListView()
            .environment(environment)
            .task {
                guard !didStartUp else { return }
                didStartUp = true
                // Claim any pre-existing local trips under the real signed-in identity
                // before pulling/pushing, so they're eligible to sync at all (Supabase's
                // Row Level Security would reject a push whose membership still points at
                // the old fixed shared identity, since it isn't a real auth.users id).
                await IdentityMigration.run(
                    newTravelerID: environment.currentUser.id,
                    tripRepository: environment.tripRepository,
                    membershipRepository: environment.membershipRepository,
                    clock: environment.clock
                )
                await environment.seedSampleDataIfNeeded()
                await environment.syncEngine.pull()
                await environment.syncEngine.push()
            }
            // Chrome, not accent: the global tint colours plain/toolbar button TEXT
            // (Cancel, Save, +), and accent is now a light colour meant only for filled
            // capsule backgrounds with dark on-accent text — as running text it would be
            // low-contrast. Chrome is the "everything else" colour this redesign uses
            // for exactly that purpose.
            .tint(TTTheme.chrome)
    }
}
