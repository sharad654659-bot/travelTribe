import SwiftUI
import TTDesignSystem

/// The app's entry gate — real Supabase Auth (email/password), replacing the fixed
/// single-identity every launch used to boot straight into. Mirrors the web platform's
/// `LoginScreen.tsx` layout (hero + tabbed card) so the two apps read as the same product.
struct LoginView: View {
    let authService: SupabaseAuthService
    /// Called once sign-up succeeds with an immediate session (no email confirmation
    /// pending), so the caller can create the new user's local `Traveler` profile with
    /// this display name before the signed-in app appears.
    let onRegistered: (String) -> Void

    private enum Mode { case login, register }

    @State private var mode: Mode = .login
    @State private var loginEmail = ""
    @State private var loginPassword = ""
    @State private var name = ""
    @State private var registerEmail = ""
    @State private var password = ""
    @State private var confirmPassword = ""
    @State private var errorMessage: String?
    @State private var infoMessage: String?
    @State private var submitting = false

    var body: some View {
        ScrollView {
            VStack(spacing: TTTheme.Spacing.xl) {
                VStack(spacing: TTTheme.Spacing.sm) {
                    Text("🧳").font(.system(size: 56))
                    Text("Travel Tribe").font(TTTheme.Typography.screenTitle)
                    Text("Plan trips together, split costs fairly.")
                        .font(TTTheme.Typography.body)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, TTTheme.Spacing.xxl)

                VStack(spacing: TTTheme.Spacing.md) {
                    Picker("Mode", selection: $mode) {
                        Text("Log in").tag(Mode.login)
                        Text("Register").tag(Mode.register)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: mode) {
                        errorMessage = nil
                        infoMessage = nil
                    }

                    if mode == .login {
                        loginFields
                    } else {
                        registerFields
                    }

                    if let errorMessage {
                        Text(errorMessage).font(TTTheme.Typography.meta).foregroundStyle(TTTheme.danger)
                    }
                    if let infoMessage {
                        Text(infoMessage).font(TTTheme.Typography.meta).foregroundStyle(TTTheme.success)
                    }

                    Button(submitting ? "Please wait…" : (mode == .login ? "Log in" : "Create account")) {
                        Task { await submit() }
                    }
                    .buttonStyle(TTPrimaryButtonStyle())
                    .disabled(submitting)

                    Text("Your trips sync across every device you sign in on.")
                        .font(TTTheme.Typography.meta)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(TTTheme.Spacing.lg)
                .background(TTTheme.surface, in: RoundedRectangle(cornerRadius: TTTheme.Radius.large))
                .overlay(
                    RoundedRectangle(cornerRadius: TTTheme.Radius.large)
                        .strokeBorder(TTTheme.border, lineWidth: 1)
                )
                .padding(.horizontal, TTTheme.Spacing.lg)
            }
        }
        .background(TTTheme.background)
    }

    private var loginFields: some View {
        VStack(spacing: TTTheme.Spacing.sm) {
            TextField("Email", text: $loginEmail)
                .textContentType(.emailAddress)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            SecureField("Password", text: $loginPassword)
                .textContentType(.password)
        }
        .textFieldStyle(.roundedBorder)
    }

    private var registerFields: some View {
        VStack(spacing: TTTheme.Spacing.sm) {
            TextField("Your name", text: $name)
                .textContentType(.name)
            TextField("Email", text: $registerEmail)
                .textContentType(.emailAddress)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            SecureField("Password (at least 6 characters)", text: $password)
                .textContentType(.newPassword)
            SecureField("Confirm password", text: $confirmPassword)
                .textContentType(.newPassword)
        }
        .textFieldStyle(.roundedBorder)
    }

    private func submit() async {
        errorMessage = nil
        infoMessage = nil
        submitting = true
        defer { submitting = false }

        do {
            switch mode {
            case .login:
                guard !loginEmail.trimmingCharacters(in: .whitespaces).isEmpty, !loginPassword.isEmpty else {
                    errorMessage = "Enter your email and password."
                    return
                }
                try await authService.signIn(email: loginEmail, password: loginPassword)
            case .register:
                guard !name.trimmingCharacters(in: .whitespaces).isEmpty else {
                    errorMessage = "Enter your name."
                    return
                }
                guard password == confirmPassword else {
                    errorMessage = "Passwords don't match."
                    return
                }
                guard password.count >= 6 else {
                    errorMessage = "Password must be at least 6 characters."
                    return
                }
                let session = try await authService.signUp(email: registerEmail, password: password)
                if session == nil {
                    infoMessage = "Check your email to confirm your account, then log in."
                    mode = .login
                } else {
                    onRegistered(name.trimmingCharacters(in: .whitespaces))
                }
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
