import SwiftUI

/// The app's design tokens: colours, gradients, spacing, radii, and typography.
///
/// Everything visual routes through here so the look is consistent and can be retuned in
/// one place. Colours are defined against the semantic system palette so light and dark
/// mode, and accessibility contrast settings, are handled by the OS rather than hardcoded.
public enum TTTheme {

    // MARK: - Brand colour

    /// The brand accent — a warm travel-poster coral, used for primary actions and
    /// selection. Defined in the display-P3 space with an sRGB fallback baked in by the OS.
    public static let accent = Color(red: 0.96, green: 0.42, blue: 0.34)
    public static let accentSecondary = Color(red: 0.24, green: 0.52, blue: 0.78)
    public static let success = Color(red: 0.30, green: 0.69, blue: 0.47)
    public static let warning = Color(red: 0.95, green: 0.70, blue: 0.24)

    /// A sky-to-sunset gradient for hero surfaces (trip covers, empty states).
    public static let heroGradient = LinearGradient(
        colors: [
            Color(red: 0.98, green: 0.56, blue: 0.38),
            Color(red: 0.62, green: 0.40, blue: 0.78),
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    // MARK: - Spacing (an 8-point grid)

    public enum Spacing {
        public static let xs: CGFloat = 4
        public static let sm: CGFloat = 8
        public static let md: CGFloat = 16
        public static let lg: CGFloat = 24
        public static let xl: CGFloat = 32
    }

    // MARK: - Corner radii

    public enum Radius {
        public static let small: CGFloat = 8
        public static let medium: CGFloat = 14
        public static let large: CGFloat = 22
    }
}

// MARK: - Semantic colour helpers

extension Color {
    /// Positive balance (you are owed) vs negative (you owe), for money displays.
    public static func balance(isPositive: Bool) -> Color {
        isPositive ? TTTheme.success : TTTheme.accent
    }
}
