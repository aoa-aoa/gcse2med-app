import SwiftUI

/// GCSE2MED design tokens. Every colour, size and gap in the app comes from
/// here, so screens stay consistent: no one-off font sizes or spacings.
///
/// The look follows Cal AI: white pages, big bold titles in the system font,
/// soft tinted tiles instead of borders, pill buttons, generous spacing.
/// The colours stay GCSE2MED: blue, light blue, highlighter yellow, white.
enum Palette {
    static let paper = Color(hex: 0xF7F9FD)        // app background (near white, cool)
    static let card = Color.white
    static let tile = Color(hex: 0xF0F4FB)         // option tiles, inputs, soft panels
    static let tileStrong = Color(hex: 0xE3EAF6)
    static let ink = Color(hex: 0x0B1533)          // primary text and dark panels
    static let inkSoft = Color(hex: 0x16234D)      // raised surface on dark panels
    static let slate = Color(hex: 0x5B6785)        // secondary text
    static let mist = Color(hex: 0xE6ECF6)         // hairlines, tracks
    static let mistStrong = Color(hex: 0xCDD6E8)
    static let blue = Color(hex: 0x2B59FF)         // primary actions, selection
    static let blueSoft = Color(hex: 0xEAF0FF)
    static let sky = Color(hex: 0x8DB2FF)          // light blue accents
    static let highlight = Color(hex: 0xFFE14D)    // the GCSE2MED highlighter
    static let highlightSoft = Color(hex: 0xFFF7CC)
    static let green = Color(hex: 0x14A06B)
    static let greenSoft = Color(hex: 0xE3F6EE)
    static let amber = Color(hex: 0xD98A00)
    static let amberSoft = Color(hex: 0xFFF1D6)
    static let red = Color(hex: 0xE5484D)
    static let redSoft = Color(hex: 0xFDECEC)
    static let white = Color.white
    static let onInkMuted = Color(hex: 0x9AA7CF)
    static let flame = Color(hex: 0xF97316)

    /// A page background with a hint of the subject's colour, for practice rounds.
    static func wash(_ subject: SubjectID) -> Color {
        switch subject {
        case .maths: Color(hex: 0xEEF2FF)
        case .biology: Color(hex: 0xEAF7F1)
        case .chemistry: Color(hex: 0xF3EEFE)
        case .physics: Color(hex: 0xFDF1EA)
        case .english: Color(hex: 0xFCEEF4)
        }
    }

    static func subject(_ subject: SubjectID) -> Color {
        switch subject {
        case .maths: Color(hex: 0x2B59FF)
        case .biology: Color(hex: 0x14A06B)
        case .chemistry: Color(hex: 0x7C3AED)
        case .physics: Color(hex: 0xE2611B)
        case .english: Color(hex: 0xD63384)
        }
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

enum FontName {
    /// Only the wordmark uses a bundled face. Everything else is the system font (SF Pro).
    static let display = "ArchivoBlack-Regular"
}

/// The type scale. Text sizes only ever come from these seven styles, and each
/// job has one style: page title, section heading, row title, everything else.
/// Line heights are fixed so rows line up across screens.
enum TextStyle {
    case display, title, heading, body, bodyStrong, small, caption

    var weight: Font.Weight {
        switch self {
        case .display, .title, .heading: .bold
        case .bodyStrong: .semibold
        case .body, .small: .regular
        case .caption: .semibold
        }
    }

    var size: CGFloat {
        switch self {
        case .display: 34
        case .title: 30
        case .heading: 20
        case .bodyStrong: 16
        case .body: 15
        case .small: 13
        case .caption: 12
        }
    }

    var lineHeight: CGFloat {
        switch self {
        case .display: 40
        case .title: 36
        case .heading: 26
        case .bodyStrong: 22
        case .body: 22
        case .small: 18
        case .caption: 16
        }
    }

    var tracking: CGFloat {
        switch self {
        case .display: -0.8
        case .title: -0.6
        case .heading: -0.2
        case .caption: 0.1
        default: 0
        }
    }

    var uiWeight: UIFont.Weight {
        switch self {
        case .display, .title, .heading: .bold
        case .bodyStrong: .semibold
        case .body, .small: .regular
        case .caption: .semibold
        }
    }

    var font: Font { .system(size: size, weight: weight, design: .default) }
}

enum Space {
    static let xxs: CGFloat = 4
    static let xs: CGFloat = 8
    static let sm: CGFloat = 12
    static let md: CGFloat = 16
    static let lg: CGFloat = 20
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
    static let xxxl: CGFloat = 48
}

enum Radius {
    static let sm: CGFloat = 12
    static let md: CGFloat = 18
    static let lg: CGFloat = 24
    static let xl: CGFloat = 30
    static let pill: CGFloat = 999
}

/// Content never stretches wider than this on iPad.
let maxContentWidth: CGFloat = 560

extension View {
    /// The soft shadow under white cards.
    func cardShadow() -> some View {
        shadow(color: Palette.ink.opacity(0.07), radius: 14, x: 0, y: 5)
    }
}
