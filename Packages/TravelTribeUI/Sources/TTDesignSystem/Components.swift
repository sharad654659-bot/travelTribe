import SwiftUI

/// A rounded content card — the app's default container for grouped content.
public struct TTCard<Content: View>: View {
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        content
            .padding(TTTheme.Spacing.md)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: TTTheme.Radius.medium))
    }
}

/// The primary call-to-action button style: filled with the brand accent, with a gentle
/// press animation and haptic-ready shape.
public struct TTPrimaryButtonStyle: ButtonStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, TTTheme.Spacing.md)
            .background(TTTheme.accent, in: RoundedRectangle(cornerRadius: TTTheme.Radius.medium))
            .opacity(configuration.isPressed ? 0.85 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

/// A coloured pill used for statuses, categories, and travel-role labels.
public struct TTChip: View {
    private let text: String
    private let systemImage: String?
    private let tint: Color

    public init(_ text: String, systemImage: String? = nil, tint: Color = TTTheme.accentSecondary) {
        self.text = text
        self.systemImage = systemImage
        self.tint = tint
    }

    public var body: some View {
        Label {
            Text(text)
        } icon: {
            if let systemImage { Image(systemName: systemImage) }
        }
        .labelStyle(.titleAndIcon)
        .font(.caption.weight(.semibold))
        .foregroundStyle(tint)
        .padding(.horizontal, TTTheme.Spacing.sm)
        .padding(.vertical, TTTheme.Spacing.xs)
        .background(tint.opacity(0.15), in: Capsule())
    }
}

/// A friendly empty-state placeholder, used across the not-yet-built feature areas.
public struct TTEmptyState: View {
    private let emoji: String
    private let title: String
    private let message: String

    public init(emoji: String, title: String, message: String) {
        self.emoji = emoji
        self.title = title
        self.message = message
    }

    public var body: some View {
        VStack(spacing: TTTheme.Spacing.md) {
            Text(emoji).font(.system(size: 64))
            Text(title).font(.title3.weight(.semibold))
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: 320)
        .padding(TTTheme.Spacing.xl)
    }
}

/// A circular avatar showing an emoji or an initial, tinted per traveller.
public struct TTAvatar: View {
    private let emoji: String?
    private let initials: String
    private let size: CGFloat
    private let tint: Color

    public init(emoji: String?, initials: String, size: CGFloat = 40, tint: Color = TTTheme.accentSecondary) {
        self.emoji = emoji
        self.initials = initials
        self.size = size
        self.tint = tint
    }

    public var body: some View {
        ZStack {
            Circle().fill(tint.opacity(0.2))
            if let emoji, !emoji.isEmpty {
                Text(emoji).font(.system(size: size * 0.5))
            } else {
                Text(initials).font(.system(size: size * 0.4, weight: .semibold)).foregroundStyle(tint)
            }
        }
        .frame(width: size, height: size)
    }
}
