import SwiftUI

/// A rounded content card — the app's default container for grouped content.
/// Large radius, warm surface, hairline border and a soft lift instead of the old
/// flat grey block.
public struct TTCard<Content: View>: View {
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        content
            .padding(TTTheme.Spacing.md)
            .background(TTTheme.surface, in: RoundedRectangle(cornerRadius: TTTheme.Radius.large))
            .overlay(
                RoundedRectangle(cornerRadius: TTTheme.Radius.large)
                    .strokeBorder(TTTheme.border, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.05), radius: 12, y: 4)
    }
}

/// The primary call-to-action: a chartreuse capsule with near-black label. One per
/// screen — the accent stops meaning "the action" if it is everywhere.
public struct TTPrimaryButtonStyle: ButtonStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(TTTheme.Typography.rowTitle)
            .foregroundStyle(TTTheme.onAccent)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18)
            .background(TTTheme.accent, in: Capsule())
            .opacity(configuration.isPressed ? 0.85 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

/// The quieter sibling — an outlined capsule for the secondary action in a pair.
public struct TTSecondaryButtonStyle: ButtonStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(TTTheme.Typography.rowTitle)
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18)
            .background(Capsule().strokeBorder(TTTheme.border, lineWidth: 1.5))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

/// A pill used for statuses, categories, filters and travel-role labels. Same API as
/// before plus `isSelected`; now pill-shaped, bolder, with a leading icon.
public struct TTChip: View {
    public enum Style { case plain, soft, filled }

    private let text: String
    private let systemImage: String?
    private let style: Style

    public init(_ text: String, systemImage: String? = nil, isSelected: Bool = false) {
        self.text = text
        self.systemImage = systemImage
        self.style = isSelected ? .filled : .plain
    }

    public init(_ text: String, systemImage: String? = nil, style: Style) {
        self.text = text
        self.systemImage = systemImage
        self.style = style
    }

    public var body: some View {
        Label {
            Text(text)
        } icon: {
            if let systemImage { Image(systemName: systemImage) }
        }
        .labelStyle(.titleAndIcon)
        .font(TTTheme.Typography.chip)
        .foregroundStyle(foreground)
        .padding(.horizontal, TTTheme.Spacing.md)
        .padding(.vertical, 10)
        .background(background, in: Capsule())
        .overlay(style == .plain ? Capsule().strokeBorder(TTTheme.border, lineWidth: 1) : nil)
    }

    private var foreground: Color {
        switch style {
        case .plain: .primary
        case .soft: TTTheme.onAccent
        case .filled: TTTheme.onChrome
        }
    }

    private var background: Color {
        switch style {
        case .plain: TTTheme.surface
        case .soft: TTTheme.accentSoft
        case .filled: TTTheme.chrome
        }
    }
}

/// A small pill laid directly on a photo — size, location, review count — with its own
/// dark scrim so it stays legible on any image.
public struct TTPhotoBadge: View {
    private let text: String
    private let systemImage: String?

    public init(_ text: String, systemImage: String? = nil) {
        self.text = text
        self.systemImage = systemImage
    }

    public var body: some View {
        Label {
            Text(text)
        } icon: {
            if let systemImage { Image(systemName: systemImage) }
        }
        .labelStyle(.titleAndIcon)
        .font(.system(size: 11, weight: .black, design: .rounded))
        .kerning(0.8)
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial.opacity(0.9), in: Capsule())
        .background(TTTheme.glass, in: Capsule())
    }
}

/// A floating circular icon button, dark and semi-opaque, designed to overlap the edge
/// of a photo (favourite, share, map).
public struct TTCircleButton: View {
    private let systemImage: String
    private let size: CGFloat
    private let action: () -> Void

    public init(systemImage: String, size: CGFloat = 44, action: @escaping () -> Void) {
        self.systemImage = systemImage
        self.size = size
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: size * 0.4, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(TTTheme.glass, in: Circle())
                .background(.ultraThinMaterial, in: Circle())
        }
        .buttonStyle(.plain)
    }
}

/// A friendly empty-state placeholder. Now leads with a photo plate rather than a
/// floating emoji, and carries the screen's primary action.
public struct TTEmptyState<Action: View>: View {
    private let emoji: String
    private let title: String
    private let message: String
    private let image: Image?
    private let action: Action

    public init(
        emoji: String,
        title: String,
        message: String,
        image: Image? = nil,
        @ViewBuilder action: () -> Action = { EmptyView() }
    ) {
        self.emoji = emoji
        self.title = title
        self.message = message
        self.image = image
        self.action = action()
    }

    public var body: some View {
        VStack(spacing: TTTheme.Spacing.md) {
            Group {
                if let image {
                    image.resizable().scaledToFill()
                } else {
                    TTTheme.surfaceSecondary.overlay(Text(emoji).font(.system(size: 44)))
                }
            }
            .frame(height: 120)
            .frame(maxWidth: 220)
            .clipShape(RoundedRectangle(cornerRadius: TTTheme.Radius.medium))

            Text(title).font(TTTheme.Typography.sectionTitle)
            Text(message)
                .font(TTTheme.Typography.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            action.padding(.top, TTTheme.Spacing.sm)
        }
        .frame(maxWidth: 320)
        .padding(TTTheme.Spacing.xl)
        .background(TTTheme.surface, in: RoundedRectangle(cornerRadius: TTTheme.Radius.large))
        .overlay(
            RoundedRectangle(cornerRadius: TTTheme.Radius.large)
                .strokeBorder(TTTheme.border, lineWidth: 1)
        )
    }
}

/// A circular avatar: photo when there is one, else the traveller's emoji, else their
/// initials. `isCurrentUser` draws the accent ring that marks "you" across the app.
public struct TTAvatar: View {
    private let emoji: String?
    private let initials: String
    private let size: CGFloat
    private let image: Image?
    private let isCurrentUser: Bool

    public init(
        emoji: String?,
        initials: String,
        size: CGFloat = 52,
        image: Image? = nil,
        isCurrentUser: Bool = false
    ) {
        self.emoji = emoji
        self.initials = initials
        self.size = size
        self.image = image
        self.isCurrentUser = isCurrentUser
    }

    public var body: some View {
        ZStack {
            if let image {
                image.resizable().scaledToFill()
            } else if let emoji, !emoji.isEmpty {
                TTTheme.surfaceSecondary
                Text(emoji).font(.system(size: size * 0.46))
            } else {
                TTTheme.accentSoft
                Text(initials)
                    .font(.system(size: size * 0.36, weight: .black, design: .rounded))
                    .foregroundStyle(TTTheme.onAccent)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(
            Circle().strokeBorder(
                isCurrentUser ? TTTheme.chrome : TTTheme.border,
                lineWidth: isCurrentUser ? 2.5 : 1.5
            )
        )
    }
}
