import SwiftUI
import TTApplication
import TTDesignSystem
import TTDomain
import TTFoundation

/// The trip's group chat: a live message thread with a compose bar, plus a WhatsApp
/// shortcut. Message logic lives in `ChatModel`; sender names come from the shared tribe.
struct ChatView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(TribeModel.self) private var tribe
    @Environment(\.openURL) private var openURL
    let tripID: TripID
    let tripName: String

    @State private var model: ChatModel?
    @State private var draft = ""
    @State private var showingWhatsAppSetup = false

    var body: some View {
        Group {
            if let model {
                VStack(spacing: 0) {
                    messageList(model)
                    Divider()
                    composer(model)
                }
                .background(TTTheme.background)
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Chat")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    whatsAppMenu
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("Chat options")
            }
        }
        .sheet(isPresented: $showingWhatsAppSetup) {
            if let model {
                WhatsAppLinkView(current: model.whatsAppLink) { link in
                    Task { await model.setWhatsAppLink(link) }
                }
            }
        }
        .task {
            let model = ChatModel(
                chatRepo: environment.chatRepository(for: tripID),
                tripRepo: environment.tripRepository,
                tripID: tripID,
                currentUser: environment.currentUser.id,
                clock: environment.clock
            )
            self.model = model
            await model.start()
        }
    }

    // MARK: - Messages

    @ViewBuilder
    private func messageList(_ model: ChatModel) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: TTTheme.Spacing.sm) {
                    if model.rows.isEmpty {
                        TTEmptyState(
                            emoji: "💬",
                            title: "Say hi to your tribe",
                            message: "Messages you send here stay in the app and sync to the whole group."
                        )
                        .padding(.top, TTTheme.Spacing.xl)
                    }
                    ForEach(model.rows) { row in
                        MessageBubble(
                            row: row,
                            senderName: tribe.name(for: row.authorID),
                            senderEmoji: tribe.emoji(for: row.authorID),
                            whatsAppURL: whatsAppURL(for: row.authorID)
                        )
                        .id(row.id)
                    }
                }
                .padding(TTTheme.Spacing.md)
            }
            .onChange(of: model.rows.count) {
                if let last = model.rows.last {
                    withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
        }
    }

    private func composer(_ model: ChatModel) -> some View {
        HStack(spacing: TTTheme.Spacing.sm) {
            TextField("Message", text: $draft, axis: .vertical)
                .lineLimit(1...4)
                .padding(.horizontal, TTTheme.Spacing.md)
                .padding(.vertical, TTTheme.Spacing.sm)
                .background(.background.secondary, in: Capsule())

            Button {
                let text = draft
                draft = ""
                Task { await model.send(text) }
            } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(TTTheme.accent)
            }
            .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityLabel("Send")
        }
        .padding(TTTheme.Spacing.sm)
        .background(TTTheme.surface)
    }

    // MARK: - WhatsApp

    @ViewBuilder
    private var whatsAppMenu: some View {
        if let model {
            if model.hasValidWhatsAppLink, let link = model.whatsAppLink, let url = URL(string: link) {
                Button {
                    openURL(url)
                } label: {
                    Label("Open WhatsApp group", systemImage: "arrow.up.right.square")
                }
                Button {
                    showingWhatsAppSetup = true
                } label: {
                    Label("Change WhatsApp link", systemImage: "link")
                }
            } else {
                Button {
                    showingWhatsAppSetup = true
                } label: {
                    Label("Link a WhatsApp group", systemImage: "link.badge.plus")
                }
            }
            if let shareURL = whatsAppShareURL {
                Button {
                    openURL(shareURL)
                } label: {
                    Label("Share trip to WhatsApp", systemImage: "square.and.arrow.up")
                }
            }
        }
    }

    /// A 1:1 WhatsApp link for a sender (nil for yourself or anyone without a phone).
    private func whatsAppURL(for traveler: TravelerID) -> URL? {
        guard let member = tribe.members.first(where: { $0.id == traveler }),
              !member.isCurrentUser,
              let link = member.whatsAppURLString
        else { return nil }
        return URL(string: link)
    }

    /// A `wa.me` share link that opens WhatsApp's share sheet with prefilled text.
    private var whatsAppShareURL: URL? {
        let text = "Join our trip \"\(tripName)\" on Travel Tribe!"
        var components = URLComponents(string: "https://wa.me/")
        components?.queryItems = [URLQueryItem(name: "text", value: text)]
        return components?.url
    }
}

private struct MessageBubble: View {
    @Environment(\.openURL) private var openURL
    let row: ChatRow
    let senderName: String
    let senderEmoji: String
    let whatsAppURL: URL?

    var body: some View {
        HStack(alignment: .bottom, spacing: TTTheme.Spacing.sm) {
            if row.isCurrentUser { Spacer(minLength: 40) }
            if !row.isCurrentUser {
                let avatar = TTAvatar(
                    emoji: senderEmoji, initials: String(senderName.prefix(2)).uppercased(), size: 32
                )
                if let whatsAppURL {
                    Button { openURL(whatsAppURL) } label: { avatar }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Message \(senderName) on WhatsApp")
                } else {
                    avatar
                }
            }
            VStack(alignment: row.isCurrentUser ? .trailing : .leading, spacing: 2) {
                if !row.isCurrentUser {
                    Text(senderName).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                }
                Text(row.body)
                    .padding(.horizontal, TTTheme.Spacing.md)
                    .padding(.vertical, TTTheme.Spacing.sm)
                    .background(
                        row.isCurrentUser ? TTTheme.accent : Color(.secondarySystemBackground),
                        in: RoundedRectangle(cornerRadius: TTTheme.Radius.medium)
                    )
                    .foregroundStyle(row.isCurrentUser ? TTTheme.onAccent : .primary)
                Text(row.sentAt.formatted(date: .omitted, time: .shortened))
                    .font(.caption2).foregroundStyle(.tertiary)
            }
            if !row.isCurrentUser { Spacer(minLength: 40) }
        }
    }
}

/// A small form to paste or change the trip's WhatsApp group invite link.
private struct WhatsAppLinkView: View {
    @Environment(\.dismiss) private var dismiss
    let current: String?
    let onSave: (String?) -> Void

    @State private var link: String

    init(current: String?, onSave: @escaping (String?) -> Void) {
        self.current = current
        self.onSave = onSave
        _link = State(initialValue: current ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://chat.whatsapp.com/…", text: $link)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                } header: {
                    Text("WhatsApp group link")
                } footer: {
                    Text("In WhatsApp, open your group → Invite to Group via Link → Copy Link, then paste it here. Travel Tribe can't read WhatsApp messages — this just lets your tribe jump to the group with one tap.")
                }
            }
            .navigationTitle("WhatsApp Group")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(link)
                        dismiss()
                    }
                }
            }
        }
    }
}
