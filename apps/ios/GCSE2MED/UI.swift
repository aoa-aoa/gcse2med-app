import SwiftUI
import UIKit

// The app's building blocks. Screens are made only from these, so spacing,
// type and colour stay consistent everywhere.

// MARK: - Text

struct Txt: View {
    let text: String
    var style: TextStyle = .body
    var color: Color = Palette.ink
    var align: TextAlignment = .leading
    var lines: Int? = nil
    var selectable = false

    init(_ text: String, _ style: TextStyle = .body, color: Color = Palette.ink, align: TextAlignment = .leading, lines: Int? = nil, selectable: Bool = false) {
        self.text = text
        self.style = style
        self.color = color
        self.align = align
        self.lines = lines
        self.selectable = selectable
    }

    var body: some View {
        let t = Text(verbatim: text)
            .font(style.font)
            .tracking(style.tracking)
            .lineSpacing(max(0, style.lineHeight - style.size * 1.3))
            .foregroundStyle(color)
            .multilineTextAlignment(align)
            .lineLimit(lines)
            .fixedSize(horizontal: false, vertical: true)
        if selectable { t.textSelection(.enabled) } else { t.textSelection(.disabled) }
    }
}

extension TextAlignment {
    var frameAlignment: Alignment {
        switch self {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }
}

// MARK: - Screen

/// A screen: paper background, centred column, scrolls, optional footer pinned to the bottom.
struct Screen<Content: View, Footer: View>: View {
    var background: Color = Palette.paper
    var onRefresh: (() async -> Void)? = nil
    @ViewBuilder var content: () -> Content
    @ViewBuilder var footer: () -> Footer

    var body: some View {
        let scroll = ScrollView {
            VStack(alignment: .leading, spacing: Space.md) { content() }
                .frame(maxWidth: maxContentWidth, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, Space.lg)
                .padding(.top, Space.md)
                .padding(.bottom, Space.xxxl)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(background.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if Footer.self != EmptyView.self {
                VStack(spacing: Space.xs) { footer() }
                    .frame(maxWidth: maxContentWidth)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, Space.lg)
                    .padding(.top, Space.sm)
                    .padding(.bottom, Space.md)
                    .background(background.ignoresSafeArea())
            }
        }
        .toolbar(.hidden, for: .navigationBar)

        if let onRefresh { scroll.refreshable { await onRefresh() } } else { scroll }
    }
}

extension Screen where Footer == EmptyView {
    init(background: Color = Palette.paper, onRefresh: (() async -> Void)? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.background = background
        self.onRefresh = onRefresh
        self.content = content
        self.footer = { EmptyView() }
    }
}

// MARK: - Card

enum CardTone { case white, ink, soft, highlight }

struct CardBox<Content: View>: View {
    var tone: CardTone = .white
    var padding: CGFloat = Space.md
    var spacing: CGFloat = Space.sm
    var alignment: HorizontalAlignment = .leading
    var bordered = true
    var onPress: (() -> Void)? = nil
    @ViewBuilder var content: () -> Content

    private var fill: Color {
        switch tone {
        case .white: Palette.card
        case .ink: Palette.ink
        case .soft: Palette.blueSoft
        case .highlight: Palette.highlightSoft
        }
    }

    var body: some View {
        let box = VStack(alignment: alignment, spacing: spacing) { content() }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: Alignment(horizontal: alignment, vertical: .center))
            .background(fill, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
            .overlay {
                if tone == .white && bordered {
                    RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).strokeBorder(Palette.mist, lineWidth: 1)
                }
            }
            .modifier(ShadowIf(on: tone == .white))
        if let onPress {
            Button(action: onPress) { box }.buttonStyle(PressStyle())
        } else {
            box
        }
    }
}

private struct ShadowIf: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on { content.cardShadow() } else { content }
    }
}

/// Pressed rows and cards dim and shrink a touch.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.75 : 1)
            .scaleEffect(configuration.isPressed ? 0.99 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: - Buttons

enum ButtonTone { case primary, highlight, secondary, ghost, ghostOnInk, danger, onInk }

struct AppButton: View {
    let label: String
    var tone: ButtonTone = .primary
    var icon: String? = nil
    var loading = false
    var disabled = false
    var compact = false
    let action: () -> Void

    init(_ label: String, tone: ButtonTone = .primary, icon: String? = nil, loading: Bool = false, disabled: Bool = false, compact: Bool = false, action: @escaping () -> Void) {
        self.label = label
        self.tone = tone
        self.icon = icon
        self.loading = loading
        self.disabled = disabled
        self.compact = compact
        self.action = action
    }

    private var colors: (bg: Color, fg: Color, border: Color) {
        switch tone {
        case .primary: (Palette.blue, Palette.white, Palette.blue)
        case .highlight: (Palette.highlight, Palette.ink, Palette.highlight)
        case .secondary: (Palette.card, Palette.blue, Palette.mistStrong)
        case .ghost: (.clear, Palette.blue, .clear)
        case .ghostOnInk: (.clear, Palette.white, .clear)
        case .danger: (Palette.card, Palette.red, Palette.redSoft)
        case .onInk: (Palette.white.opacity(0.1), Palette.white, Palette.white.opacity(0.25))
        }
    }

    var body: some View {
        let c = colors
        let off = disabled || loading
        let textOnly = compact && (tone == .ghost || tone == .ghostOnInk)
        Button {
            UISelectionFeedbackGenerator().selectionChanged()
            action()
        } label: {
            HStack(spacing: Space.xs) {
                if loading {
                    ProgressView().tint(c.fg)
                } else {
                    if let icon { Image(systemName: icon).font(.system(size: 18, weight: .semibold)) }
                    Text(verbatim: label).font(TextStyle.bodyStrong.font)
                }
            }
            .foregroundStyle(c.fg)
            .padding(.horizontal, textOnly ? 0 : (compact ? Space.md : Space.lg))
            .frame(minHeight: compact ? 44 : 54)
            .frame(maxWidth: compact ? nil : .infinity)
            .background(c.bg, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).strokeBorder(c.border, lineWidth: 1.5))
            .opacity(off ? 0.55 : 1)
        }
        .buttonStyle(PressStyle())
        .disabled(off)
        .accessibilityLabel(label)
    }
}

struct Chip: View {
    let label: String
    var selected = false
    var icon: String? = nil
    var action: () -> Void = {}

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon).font(.system(size: 14, weight: .semibold)) }
                Text(verbatim: label).font(.custom(FontName.bold, size: 14, relativeTo: .subheadline))
            }
            .foregroundStyle(selected ? Palette.white : Palette.ink)
            .padding(.horizontal, Space.sm)
            .frame(minHeight: 40)
            .background(selected ? Palette.ink : Palette.card, in: Capsule())
            .overlay(Capsule().strokeBorder(selected ? Palette.ink : Palette.mistStrong, lineWidth: 1.5))
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A large selectable row used in onboarding and settings.
struct OptionRow: View {
    let title: String
    var subtitle: String? = nil
    var selected = false
    var emoji: String? = nil
    var multi = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.sm) {
                if let emoji { Txt(emoji, .heading).frame(width: 30) }
                VStack(alignment: .leading, spacing: 0) {
                    Txt(title, .bodyStrong)
                    if let subtitle { Txt(subtitle, .small, color: Palette.slate) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Tick(on: selected, square: multi)
            }
            .padding(Space.md)
            .frame(minHeight: 64)
            .background(selected ? Palette.blueSoft : Palette.card, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).strokeBorder(selected ? Palette.blue : Palette.mist, lineWidth: 1.5))
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct Tick: View {
    let on: Bool
    var square = false
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: square ? 7 : 12, style: .continuous)
        ZStack {
            shape.fill(on ? Palette.blue : Color.clear)
            shape.strokeBorder(on ? Palette.blue : Palette.mistStrong, lineWidth: 2)
            if on { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Palette.white) }
        }
        .frame(width: 24, height: 24)
    }
}

// MARK: - Inputs

struct InputStyle: ViewModifier {
    var borderColor: Color = Palette.mistStrong
    var style: TextStyle = .body
    func body(content: Content) -> some View {
        content
            .font(style.font)
            .foregroundStyle(Palette.ink)
            .tint(Palette.blue)
            .padding(.horizontal, Space.md)
            .frame(minHeight: 52)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).strokeBorder(borderColor, lineWidth: 1.5))
    }
}

struct Field: View {
    let label: String
    @Binding var text: String
    var hint: String? = nil
    var error: String? = nil
    var placeholder = ""
    var secure = false
    var multiline = false
    var keyboard: UIKeyboardType = .default
    var capitalization: TextInputAutocapitalization = .sentences
    var contentType: UITextContentType? = nil
    var autocorrect = true
    var onSubmit: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(verbatim: label).font(.custom(FontName.bold, size: 14, relativeTo: .subheadline)).foregroundStyle(Palette.ink)
            Group {
                if secure {
                    SecureField(placeholder, text: $text)
                } else if multiline {
                    TextField(placeholder, text: $text, axis: .vertical)
                        .lineLimit(4...8)
                        .padding(.vertical, Space.sm)
                } else {
                    TextField(placeholder, text: $text)
                }
            }
            .keyboardType(keyboard)
            .textInputAutocapitalization(capitalization)
            .autocorrectionDisabled(!autocorrect)
            .textContentType(contentType)
            .submitLabel(onSubmit == nil ? .return : .go)
            .onSubmit { onSubmit?() }
            .modifier(InputStyle(borderColor: error == nil ? Palette.mistStrong : Palette.red))
            .accessibilityLabel(label)
            if let error {
                Txt(error, .small, color: Palette.red)
            } else if let hint {
                Txt(hint, .small, color: Palette.slate)
            }
        }
    }
}

// MARK: - Small pieces

struct ProgressBar: View {
    var value: Double
    var color: Color = Palette.blue
    var track: Color = Palette.mist
    var height: CGFloat = 8

    var body: some View {
        let pct = min(1, max(0, value.isFinite ? value : 0))
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(track)
                Capsule().fill(color).frame(width: geo.size.width * pct)
            }
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityValue("\(Int((pct * 100).rounded())) percent")
    }
}

enum TagTone { case neutral, blue, green, amber, red, highlight }

struct Tag: View {
    let label: String
    var tone: TagTone = .neutral

    var body: some View {
        let (bg, fg): (Color, Color) = switch tone {
        case .neutral: (Palette.mist, Palette.ink)
        case .blue: (Palette.blueSoft, Palette.blue)
        case .green: (Palette.greenSoft, Palette.green)
        case .amber: (Palette.amberSoft, Palette.amber)
        case .red: (Palette.redSoft, Palette.red)
        case .highlight: (Palette.highlight, Palette.ink)
        }
        Txt(label, .caption, color: fg, lines: 1)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(bg, in: Capsule())
    }
}

struct SectionTitle: View {
    let title: String
    var action: String? = nil
    var onAction: (() -> Void)? = nil

    var body: some View {
        HStack {
            Txt(title, .heading)
            Spacer()
            if let action {
                Button { onAction?() } label: {
                    Text(verbatim: action).font(.custom(FontName.bold, size: 14, relativeTo: .subheadline)).foregroundStyle(Palette.blue)
                }
                .buttonStyle(PressStyle())
            }
        }
        .padding(.top, Space.xs)
    }
}

struct RowView<Right: View>: View {
    var icon: String? = nil
    let title: String
    var subtitle: String? = nil
    var tint: Color = Palette.ink
    var onPress: (() -> Void)? = nil
    @ViewBuilder var right: () -> Right

    var body: some View {
        let row = HStack(spacing: Space.sm) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(tint)
                    .frame(width: 40, height: 40)
                    .background(Palette.paper, in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 2) {
                Txt(title, .bodyStrong, lines: 2)
                if let subtitle { Txt(subtitle, .small, color: Palette.slate, lines: 2) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if Right.self != EmptyView.self {
                right()
            } else if onPress != nil {
                Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.slate)
            }
        }
        .padding(.vertical, Space.sm)
        .frame(minHeight: 60)
        if let onPress {
            Button(action: onPress) { row }.buttonStyle(PressStyle())
        } else {
            row
        }
    }
}

extension RowView where Right == EmptyView {
    init(icon: String? = nil, title: String, subtitle: String? = nil, tint: Color = Palette.ink, onPress: (() -> Void)? = nil) {
        self.icon = icon
        self.title = title
        self.subtitle = subtitle
        self.tint = tint
        self.onPress = onPress
        self.right = { EmptyView() }
    }
}

struct Rule: View {
    var body: some View { Rectangle().fill(Palette.mist).frame(height: 1) }
}

struct EmptyState: View {
    var icon = "sparkles"
    let title: String
    var message: String? = nil
    var action: String? = nil
    var onAction: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: Space.xs) {
            Image(systemName: icon).font(.system(size: 26)).foregroundStyle(Palette.slate)
            Txt(title, .bodyStrong, align: .center)
            if let message { Txt(message, .small, color: Palette.slate, align: .center) }
            if let action { AppButton(action, tone: .secondary, compact: true) { onAction?() } }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Space.xl)
        .padding(.horizontal, Space.md)
        .overlay(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).strokeBorder(Palette.mistStrong, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
    }
}

enum BannerTone { case blue, red, green, amber }

struct Banner: View {
    var tone: BannerTone = .blue
    let text: String

    var body: some View {
        let (bg, fg): (Color, Color) = switch tone {
        case .blue: (Palette.blueSoft, Palette.ink)
        case .red: (Palette.redSoft, Palette.red)
        case .green: (Palette.greenSoft, Palette.green)
        case .amber: (Palette.amberSoft, Palette.ink)
        }
        Txt(text, .small, color: fg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Space.md)
            .padding(.vertical, Space.sm)
            .background(bg, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
            .accessibilityAddTraits(tone == .red ? .isStaticText : [])
    }
}

struct LoadingView: View {
    var body: some View {
        ProgressView()
            .controlSize(.large)
            .tint(Palette.blue)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.paper.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
    }
}

/// Back button and title for full-screen pages outside the tabs.
struct Header<Right: View>: View {
    var title: String? = nil
    var onBack: (() -> Void)? = nil
    @ViewBuilder var right: () -> Right
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        HStack(spacing: Space.sm) {
            Button {
                if let onBack { onBack() } else { dismiss() }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 40, height: 40)
                    .background(Palette.card, in: Circle())
                    .overlay(Circle().strokeBorder(Palette.mist, lineWidth: 1))
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel("Back")
            if let title {
                Txt(title, .heading, lines: 1).frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Spacer()
            }
            right()
        }
        .frame(minHeight: 44)
    }
}

extension Header where Right == EmptyView {
    init(title: String? = nil, onBack: (() -> Void)? = nil) {
        self.title = title
        self.onBack = onBack
        self.right = { EmptyView() }
    }
}

/// Lays children out left to right, wrapping onto new lines (chips, tags).
struct Flow: Layout {
    var spacing: CGFloat = Space.xs

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0 && x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            maxX = max(maxX, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: min(maxX, width), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: min(size.width, bounds.width), height: size.height))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

/// Swipe-back still works on screens that draw their own header.
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        viewControllers.count > 1
    }
}
