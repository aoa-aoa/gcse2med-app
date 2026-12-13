import SwiftUI

/// GCSE2MED design tokens. Every colour, size and gap in the app comes from
/// here, so screens stay consistent: no one-off font sizes or spacings.
enum Palette {
    static let paper = Color(hex: 0xF4F7FC)        // app background
    static let card = Color.white
    static let ink = Color(hex: 0x0B1533)          // primary text and dark panels
    static let inkSoft = Color(hex: 0x14214A)      // raised surface on dark panels
    static let slate = Color(hex: 0x5B6785)        // secondary text
    static let mist = Color(hex: 0xE3E9F5)         // borders, tracks
    static let mistStrong = Color(hex: 0xCDD6E8)
    static let blue = Color(hex: 0x2B59FF)         // primary actions, links
    static let blueSoft = Color(hex: 0xEAF0FF)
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
    static let regular = "DMSans-Regular"
    static let medium = "DMSans-Medium"
    static let bold = "DMSans-Bold"
    static let extraBold = "DMSans-ExtraBold"
    static let display = "ArchivoBlack-Regular"
}

/// The type scale. Text sizes only ever come from these seven styles.
/// Line heights are fixed so rows line up across screens.
enum TextStyle {
    case display, title, heading, body, bodyStrong, small, caption

    var fontName: String {
        switch self {
        case .display: FontName.display
        case .title: FontName.extraBold
        case .heading, .bodyStrong, .caption: FontName.bold
        case .body: FontName.regular
        case .small: FontName.medium
        }
    }

    var size: CGFloat {
        switch self {
        case .display: 30
        case .title: 24
        case .heading: 18
        case .body, .bodyStrong: 16
        case .small: 14
        case .caption: 12
        }
    }

    var lineHeight: CGFloat {
        switch self {
        case .display: 34
        case .title: 30
        case .heading: 24
        case .body, .bodyStrong: 23
        case .small: 20
        case .caption: 16
        }
    }

    var tracking: CGFloat {
        switch self {
        case .display: -0.4
        case .title: -0.3
        case .heading: -0.1
        case .caption: 0.2
        default: 0
        }
    }

    var relativeTo: Font.TextStyle {
        switch self {
        case .display: .largeTitle
        case .title: .title
        case .heading: .headline
        case .body, .bodyStrong: .body
        case .small: .subheadline
        case .caption: .caption
        }
    }

    var font: Font { .custom(fontName, size: size, relativeTo: relativeTo) }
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
    static let sm: CGFloat = 10
    static let md: CGFloat = 14
    static let lg: CGFloat = 20
    static let xl: CGFloat = 28
    static let pill: CGFloat = 999
}

/// Content never stretches wider than this on iPad.
let maxContentWidth: CGFloat = 560

extension View {
    /// The soft shadow under white cards.
    func cardShadow() -> some View {
        shadow(color: Palette.ink.opacity(0.06), radius: 12, x: 0, y: 4)
    }
}
