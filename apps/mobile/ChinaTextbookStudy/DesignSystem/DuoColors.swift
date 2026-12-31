import SwiftUI

/// Brand accents and semantic colour roles shared by the learning screens.
enum DuoColors {
    // MARK: - Green (Feather family)
    static let feather      = Color(hex: 0x58CC02)   // primary green
    static let treeFrog     = Color(hex: 0x58A700)   // button bottom shadow / pressed
    static let maskGreen    = Color(hex: 0x89E219)   // highlight green

    // MARK: - Blue
    static let macaw        = Color(hex: 0x1CB0F6)   // primary blue
    static let whale        = Color(hex: 0x1899D6)   // blue button shadow
    static let iguana       = Color(hex: 0xBBE7FC)   // light blue highlight
    static let humpback     = Color(hex: 0x235390)   // deep blue for dark text
    static let sea          = Color(hex: 0x14D4F4)   // teal

    // MARK: - Red
    static let cardinal     = Color(hex: 0xFF4B4B)   // primary red
    static let fire         = Color(hex: 0xEA2B2B)   // red button shadow

    // MARK: - Yellow / Orange
    static let bee          = Color(hex: 0xFFC800)   // primary yellow / gold
    static let canary       = Color(hex: 0xFFDE00)   // brighter lemon
    static let fox          = Color(hex: 0xFF9600)   // orange

    // MARK: - Purple
    static let beetle       = Color(hex: 0xCE82FF)

    // MARK: - Neutrals (light → dark)
    static let snow         = Color(hex: 0xFFFFFF)
    static let polar        = Color(hex: 0xF7F7F7)
    static let swan         = Color(hex: 0xE5E5E5)
    static let hare         = Color(hex: 0xAFAFAF)
    static let wolf         = Color(hex: 0x777777)
    static let eel          = Color(hex: 0x4B4B4B)

    // MARK: - Equipped UI theme
    //
    // A purchased `UiThemeData` (Cosmetics.uiThemes) can repaint the brand
    // colors app-wide. Surfaces stay neutral across themes, with consistent text contrast. `nil` = stock bamboo green.
    static var themeOverride: UiThemeData?

    /// Darken a color in HSB — keeps the 3D "ledge" shade in step with a
    /// themed accent instead of leaving it stuck on the stock blue.
    static func darken(_ color: Color, by amount: CGFloat = 0.14) -> Color {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard UIColor(color).getHue(&h, saturation: &s, brightness: &b, alpha: &a) else { return color }
        return Color(UIColor(hue: h, saturation: s, brightness: max(0, b - amount), alpha: a))
    }

    /// Retain the hue of a solid subject/theme colour while providing enough
    /// contrast for white text. Use 4.5 for captions and 3 for large bold faces.
    static func underWhite(_ color: Color, minimum: CGFloat = 4.5) -> Color {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a) else { return navy }
        func linear(_ x: CGFloat) -> CGFloat {
            x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
        }
        let luminance = 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
        let factor = min(1, (1.05 / minimum - 0.05) / max(0.001, luminance))
        return Color(.sRGBLinear, red: linear(r) * factor, green: linear(g) * factor, blue: linear(b) * factor)
    }

    /// Small badges and controls that require a high-contrast white glyph.
    /// The main learning actions have their own day and night palettes.
    static var actionFace: Color {
        primary == feather ? Color(hex: 0x14843B) : underWhite(primary, minimum: 4.5)
    }

    // MARK: - Semantic aliases (theme-aware)
    static var primary: Color      { themeOverride?.primary ?? feather }
    static var primaryDark: Color  { themeOverride?.primaryDark ?? treeFrog }
    static let primaryLight        = maskGreen

    static var secondary: Color     { themeOverride?.accent ?? macaw }
    static var secondaryDark: Color { themeOverride.map { darken($0.accent) } ?? whale }
    static let secondaryLight       = iguana

    static let danger     = cardinal
    static let dangerDark = fire

    static let warning = bee
    static let gold    = bee

    // Text colors — adapt to light/dark mode automatically so the same
    // token reads as dark-gray on light backgrounds and white-ish on dark.
    static let ink       = adaptive(light: 0x4B4B4B, dark: 0xF1F7FB)
    /// Secondary labels for both plain and lightly tinted surfaces.
    static let inkLight  = adaptive(light: 0x777777, dark: 0xB0C6CE)
    /// Decorative only (dividers, chevrons, ghost icons) — NOT for readable
    /// copy; use `inkMuted` for any text a learner is expected to read.
    static let inkSofter = adaptive(light: 0xAFAFAF, dark: 0x52656D)
    /// Alias of `inkLight` — the canonical name for secondary labels.
    static let inkMuted  = inkLight

    // Keep state colors explicit: translucent color over a colored button
    // ledge changes the intended palette and makes option faces look muddy.
    static let successInk = adaptive(light: 0x3E7B00, dark: 0x90F0A3)
    static let errorInk = adaptive(light: 0xBD2727, dark: 0xFFABAF)
    static let linkInk = adaptive(light: 0x0077AD, dark: 0x80D9FF)
    static let selectedFill = adaptive(light: 0xDDF4FF, dark: 0x202F36)
    static let selectedBorder = adaptive(light: 0x84D8FF, dark: 0x3F85A7)
    static let retryFill = adaptive(light: 0xFFF5D3, dark: 0x463719)
    static let retryAccent = adaptive(light: 0xCD7900, dark: 0xFFD64A)
    static let retryInk = adaptive(light: 0x8B5000, dark: 0xFFE48C)
    static let actionGreen = adaptive(light: 0x58CC02, dark: 0x93D333)
    static let actionGreenEdge = adaptive(light: 0x58A700, dark: 0x79B933)
    static let actionBlue = adaptive(light: 0x1CB0F6, dark: 0x49C5F8)
    static let actionBlueEdge = adaptive(light: 0x1899D6, dark: 0x1387B7)
    static let mutedActionLabel = adaptive(light: 0xAFAFAF, dark: 0x52656D)
    static let verdictRed = adaptive(light: 0xBD2727, dark: 0xEE5555)
    static let verdictGreen = adaptive(light: 0x58A700, dark: 0x79B933)
    static let correctFill = adaptive(light: 0xD7FFB8, dark: 0x203629)
    // A graded tile has a neutral face at night. Only the verdict panel
    // beneath it uses a solid green surface.
    static let correctChoice = adaptive(light: 0xD7FFB8, dark: 0x202F36)
    static let correctBorder = adaptive(light: 0xA5ED6E, dark: 0x5F8428)
    static let wrongFill = adaptive(light: 0xFFDFE0, dark: 0x202F36)
    static let wrongBorder = adaptive(light: 0xFFB2B2, dark: 0xF5A4A4)
    static let disabledInk = adaptive(light: 0x626262, dark: 0x8599A3)
    static let canvas = bg

    // Surface tokens — soft gray in light, deep navy in dark (night).
    static let bgSoft   = adaptive(light: 0xF7F7F7, dark: 0x131F24)
    static let bgSofter = adaptive(light: 0xE5E5E5, dark: 0x37464F)

    // MARK: - Canonical adaptive UI tokens (light-first)
    //
    // These are the surfaces every screen should use. In light mode they read
    // as the classic day theme; in dark mode they become the
    // deep-navy "night" look (the app's original hand-tuned palette).
    static let bg         = adaptive(light: 0xFFFFFF, dark: 0x131F24)   // page background
    static let surface    = adaptive(light: 0xFFFFFF, dark: 0x202F36)   // cards / raised surfaces
    static let surfaceAlt = adaptive(light: 0xF7F7F7, dark: 0x37464F)   // insets / tracks / locked nodes
    static let tabDivider = adaptive(light: 0xE3E3E3, dark: 0x29383E)
    static let mapGreenEdge = Color(hex: 0x46A302)
    static let border     = adaptive(light: 0xE5E5E5, dark: 0x37464F)   // 2pt card borders / dividers

    // Path map — locked node needs a visible 3D ledge in BOTH themes.
    static let lockedNodeTop   = adaptive(light: 0xE5E5E5, dark: 0x37464F)
    static let lockedNodeLedge = adaptive(light: 0xB7B7B7, dark: 0x202F36)

    private static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(UIColor { trait in
            let hex = trait.userInterfaceStyle == .dark ? dark : light
            return UIColor(
                red: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: 1
            )
        })
    }

    // MARK: - Legacy `dark*` aliases → now adaptive
    //
    // These used to be hardcoded navy. They now forward to the adaptive tokens
    // above, so every existing call site (`DuoColors.darkBg`, etc.) becomes
    // light-first automatically with no rename. New code should prefer the
    // semantic names (`bg`, `surface`, `ink`…).
    static let darkBg         = bg
    static let darkSurface    = surface
    static let darkSurfaceAlt = surfaceAlt
    static let darkDivider    = border
    static let darkInk        = ink
    static let darkInkMuted   = inkMuted
    static let darkInkSofter  = inkSofter

    // MARK: - Fixed navy (only for elements that must stay dark in BOTH themes,
    // e.g. the deep-navy behind the mascot's golden glow). Rarely needed.
    static let navy         = Color(hex: 0x131F24)
    static let navySurface  = Color(hex: 0x202F36)
}

// MARK: - Hex Color Extension

extension Color {
    /// Create a Color from a 24-bit hex integer, e.g. `Color(hex: 0x58CC02)`.
    init(hex: UInt32, opacity: Double = 1.0) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}
