import SwiftUI

/// The app's design tokens: colours, scrims, spacing, radii, and typography.
///
/// Everything visual routes through here so the look is consistent and can be retuned in
/// one place. Colours that differ between light and dark are built from a dynamic
/// `UIColor` provider so the OS still switches them for us.
public enum TTTheme {

    // MARK: - Accent

    /// Chartreuse. Reserved for the ONE primary action per screen and for selection.
    /// It is a light colour — label content on it is `onAccent`, never white.
    public static let accent = Color(red: 0.765, green: 0.847, blue: 0.184)      // #C3D82F
    public static let onAccent = Color(red: 0.063, green: 0.078, blue: 0.063)    // #101410
    public static let accentSoft = dynamic(light: 0xE7F0D2, dark: 0x24301C)

    /// Near-black forest. Dark pills, floating circular photo buttons, active tab,
    /// balance cards. White content sits on this.
    public static let chrome = dynamic(light: 0x0E2415, dark: 0xEFF3E9)
    public static let onChrome = dynamic(light: 0xFFFFFF, dark: 0x101510)

    public static let success = dynamic(light: 0x2E6B3A, dark: 0x7FB07F)
    public static let warning = Color(red: 0.722, green: 0.529, blue: 0.227)     // #B8873A
    public static let danger = dynamic(light: 0xB4553A, dark: 0xD98366)

    // MARK: - Surfaces

    public static let background = dynamic(light: 0xECF1E3, dark: 0x101510)
    public static let surface = dynamic(light: 0xFFFFFF, dark: 0x1A211A)
    public static let surfaceSecondary = dynamic(light: 0xE3EAD7, dark: 0x263024)
    public static let border = dynamic(light: 0xDFE6D3, dark: 0x2F3A2D)

    /// Scrims for text laid over photography — replaces the old `heroGradient`.
    /// Photography is now the hero surface; flat colour blocks are gone.
    public static let scrimTop = LinearGradient(
        colors: [Color.black.opacity(0.5), .clear],
        startPoint: .top,
        endPoint: .center
    )
    public static let scrimBottom = LinearGradient(
        colors: [.clear, Color.black.opacity(0.62)],
        startPoint: .center,
        endPoint: .bottom
    )
    /// Fill for floating circular buttons that overlap a photo's edge.
    public static let glass = Color.black.opacity(0.55)

    // MARK: - Spacing (an 8-point grid)

    public enum Spacing {
        public static let xs: CGFloat = 4
        public static let sm: CGFloat = 8
        public static let md: CGFloat = 16
        public static let lg: CGFloat = 24
        public static let xl: CGFloat = 32
        public static let xxl: CGFloat = 40
    }

    // MARK: - Corner radii
    //
    // Every button, chip and control is a `Capsule()`; cards step up to 24/32.

    public enum Radius {
        public static let small: CGFloat = 14
        public static let medium: CGFloat = 24
        public static let large: CGFloat = 32
    }

    // MARK: - Typography (system rounded, heavier than before)

    public enum Typography {
        public static let screenTitle = Font.system(size: 34, weight: .black, design: .rounded)
        public static let sectionTitle = Font.system(size: 22, weight: .heavy, design: .rounded)
        public static let rowTitle = Font.system(size: 17, weight: .heavy, design: .rounded)
        public static let body = Font.system(size: 15, weight: .semibold, design: .rounded)
        public static let meta = Font.system(size: 13, weight: .semibold, design: .rounded)
        public static let chip = Font.system(size: 14, weight: .heavy, design: .rounded)
        public static let overline = Font.system(size: 12, weight: .black, design: .rounded)
    }

    // MARK: - Helpers

    static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(UIColor { traits in
            UIColor(rgb: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

extension UIColor {
    fileprivate convenience init(rgb: UInt32) {
        self.init(
            red: CGFloat((rgb >> 16) & 0xFF) / 255,
            green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255,
            alpha: 1
        )
    }
}

// MARK: - Semantic colour helpers

extension Color {
    /// Positive balance (you are owed) vs negative (you owe), for money displays.
    public static func balance(isPositive: Bool) -> Color {
        isPositive ? TTTheme.success : TTTheme.danger
    }
}
