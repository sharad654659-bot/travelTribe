import SwiftUI
import TTDesignSystem
import TTDomain
import UIKit

/// Invite friends to a trip: a scannable QR code plus one-tap Share Link, Email, and
/// Message actions, all built around a single join link.
///
/// Milestone 1 has no accounts or sync, so the link is shareable but tapping it can't yet
/// auto-join the recipient — the footer says so. When the sync backend lands, the same
/// link becomes a working deep link with no change to this screen.
struct InviteView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let tripID: TripID
    let tripName: String

    @State private var copied = false

    private var inviteURL: URL {
        URL(string: "https://traveltribe.app/join/\(tripID.uuidString)")!
    }

    private var inviteMessage: String {
        "Join our trip “\(tripName)” on Travel Tribe! \(inviteURL.absoluteString)"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: TTTheme.Spacing.lg) {
                    qrCard
                    inviteMethods
                    Text("Anyone with this link will be able to join the trip once accounts and sync are enabled.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, TTTheme.Spacing.md)
                }
                .padding(TTTheme.Spacing.md)
            }
            .navigationTitle("Invite Friends")
            .navigationBarTitleDisplayMode(.inline)
            .background(TTTheme.background)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    // MARK: - QR code

    private var qrCard: some View {
        VStack(spacing: TTTheme.Spacing.md) {
            if let qr = QRCodeGenerator.image(from: inviteURL.absoluteString) {
                Image(uiImage: qr)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 220, height: 220)
                    .padding(TTTheme.Spacing.md)
                    .background(.white, in: RoundedRectangle(cornerRadius: TTTheme.Radius.medium))
            }
            Text("Scan to join \(tripName)")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(TTTheme.Spacing.lg)
        .background(TTTheme.surface, in: RoundedRectangle(cornerRadius: TTTheme.Radius.large))
        .overlay(
            RoundedRectangle(cornerRadius: TTTheme.Radius.large)
                .strokeBorder(TTTheme.border, lineWidth: 1)
        )
    }

    // MARK: - Invite methods

    private var inviteMethods: some View {
        VStack(spacing: TTTheme.Spacing.sm) {
            ShareLink(item: inviteURL, subject: Text("Join \(tripName)"), message: Text(inviteMessage)) {
                methodLabel("Share link", systemImage: "square.and.arrow.up", tint: TTTheme.accent)
            }

            Button {
                sendEmail()
            } label: {
                methodLabel("Email", systemImage: "envelope.fill", tint: TTTheme.chrome)
            }

            Button {
                sendMessage()
            } label: {
                methodLabel("Message", systemImage: "message.fill", tint: TTTheme.success)
            }

            Button {
                UIPasteboard.general.string = inviteURL.absoluteString
                withAnimation { copied = true }
            } label: {
                methodLabel(copied ? "Copied!" : "Copy link",
                            systemImage: copied ? "checkmark.circle.fill" : "doc.on.doc",
                            tint: .secondary)
            }
        }
    }

    private func methodLabel(_ title: String, systemImage: String, tint: Color) -> some View {
        HStack(spacing: TTTheme.Spacing.md) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 28)
            Text(title).foregroundStyle(.primary)
            Spacer()
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
        }
        .padding(TTTheme.Spacing.md)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: TTTheme.Radius.medium))
    }

    // MARK: - Actions

    private func sendEmail() {
        let subject = "Join \(tripName) on Travel Tribe".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let body = inviteMessage.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        if let url = URL(string: "mailto:?subject=\(subject)&body=\(body)") {
            openURL(url)
        }
    }

    private func sendMessage() {
        let body = inviteMessage.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        if let url = URL(string: "sms:&body=\(body)") {
            openURL(url)
        }
    }
}
