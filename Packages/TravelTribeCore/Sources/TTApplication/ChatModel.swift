import Foundation
import Observation
import TTDomain
import TTFoundation
import TTRepositoryInterfaces

// Pure view model — no SwiftUI. Backs the trip's group chat: the message list, sending,
// and the optional WhatsApp group link kept on the trip.

/// A chat message shaped for display.
public struct ChatRow: Sendable, Identifiable, Equatable {
    public let id: ChatMessageID
    public let authorID: TravelerID
    public let body: String
    public let sentAt: Date
    public let isCurrentUser: Bool

    public init(
        id: ChatMessageID, authorID: TravelerID, body: String, sentAt: Date, isCurrentUser: Bool
    ) {
        self.id = id
        self.authorID = authorID
        self.body = body
        self.sentAt = sentAt
        self.isCurrentUser = isCurrentUser
    }
}

/// Drives the group chat for one trip.
@Observable
@MainActor
public final class ChatModel {
    public private(set) var rows: [ChatRow] = []
    public private(set) var whatsAppLink: String?
    public private(set) var errorMessage: String?

    private let chatRepo: any ChatRepository
    private let tripRepo: any TripRepository
    private let tripID: TripID
    private let currentUser: TravelerID
    private let clock: any TTClock

    public init(
        chatRepo: any ChatRepository,
        tripRepo: any TripRepository,
        tripID: TripID,
        currentUser: TravelerID,
        clock: any TTClock
    ) {
        self.chatRepo = chatRepo
        self.tripRepo = tripRepo
        self.tripID = tripID
        self.currentUser = currentUser
        self.clock = clock
    }

    public func start() async {
        await loadWhatsAppLink()
        for await messages in chatRepo.observeMessages(tripID: tripID) {
            present(messages)
        }
    }

    // MARK: - Messaging

    public func send(_ text: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let now = clock.now
        let message = ChatMessage(
            id: ChatMessageID.generate(),
            tripID: tripID,
            authorID: currentUser,
            body: trimmed,
            sentAt: now,
            metadata: RecordMetadata.created(by: currentUser, at: now)
        )
        do {
            try await chatRepo.send(message)
            errorMessage = nil
        } catch {
            errorMessage = "Message didn't send."
        }
    }

    // MARK: - WhatsApp link (stored on the trip)

    private func loadWhatsAppLink() async {
        whatsAppLink = (try? await tripRepo.trip(id: tripID))?.groupChatLink
    }

    /// Saves (or clears, when `nil`/blank) the trip's WhatsApp group invite link.
    public func setWhatsAppLink(_ link: String?) async {
        let cleaned = link?.trimmingCharacters(in: .whitespacesAndNewlines)
        let value = (cleaned?.isEmpty ?? true) ? nil : cleaned
        do {
            guard var trip = try await tripRepo.trip(id: tripID) else { return }
            trip.groupChatLink = value
            trip.metadata.touch(by: currentUser, at: clock.now)
            try await tripRepo.upsert(trip)
            whatsAppLink = value
            errorMessage = nil
        } catch {
            errorMessage = "Couldn't save the WhatsApp link."
        }
    }

    /// Whether `whatsAppLink` looks like a usable WhatsApp group invite.
    public var hasValidWhatsAppLink: Bool {
        guard let link = whatsAppLink else { return false }
        return link.contains("chat.whatsapp.com") || link.hasPrefix("https://wa.me")
    }

    // MARK: - Presentation

    private func present(_ messages: [ChatMessage]) {
        rows = messages
            .filter { !$0.metadata.isDeleted }
            .map { message in
                ChatRow(
                    id: message.id,
                    authorID: message.authorID,
                    body: message.body,
                    sentAt: message.sentAt,
                    isCurrentUser: message.authorID == currentUser
                )
            }
    }
}
