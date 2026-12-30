import SwiftUI

// Drop-down menus: tap a subject to see its topics, tap a topic to see its
// spec points. The main way around Practise and the resources.

/// A white card that opens to show what's inside.
struct DropCard<Content: View>: View {
    let subject: SubjectID
    var detail: String? = nil
    let open: Bool
    let onToggle: () -> Void
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            DropButton(open: open, height: 76, action: onToggle) {
                BrandIcon(subject: subject, size: 44)
                Txt(subject.name, .heading, lines: 1).frame(maxWidth: .infinity, alignment: .leading)
                if let detail { Txt(detail, .small, color: Palette.slate, lines: 1) }
            }
            .padding(.horizontal, Space.md)
            if open {
                VStack(alignment: .leading, spacing: 0) { content() }
                    .padding(.horizontal, Space.md)
                    .padding(.bottom, Space.sm)
                    .transition(.opacity)
            }
        }
        .background(Palette.card, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        .cardShadow()
    }
}

/// A topic inside a card, which opens to its spec points.
struct DropTopic<Content: View>: View {
    let title: String
    /// 0 to 1: how much of it is learned. Nil hides the ring.
    var progress: Double? = nil
    var detail: String? = nil
    var color: Color = Palette.blue
    let open: Bool
    let onToggle: () -> Void
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Rule()
            DropButton(open: open, action: onToggle) {
                if let progress { MiniRing(value: progress, color: color) }
                Txt(title, .bodyStrong, lines: 2).frame(maxWidth: .infinity, alignment: .leading)
                if let detail { Txt(detail, .small, color: Palette.slate, lines: 1) }
            }
            if open {
                VStack(alignment: .leading, spacing: 0) { content() }
                    .padding(.leading, Space.xs)
                    .padding(.bottom, Space.xs)
                    .transition(.opacity)
            }
        }
    }
}

/// The tappable header of a drop-down, with a chevron that turns.
struct DropButton<Label: View>: View {
    let open: Bool
    /// The whole height is tappable, not just the words.
    var height: CGFloat = 56
    let action: () -> Void
    @ViewBuilder var label: () -> Label

    var body: some View {
        Button {
            UISelectionFeedbackGenerator().selectionChanged()
            withAnimation(.easeOut(duration: 0.22)) { action() }
        } label: {
            HStack(spacing: Space.sm) {
                label()
                Image(systemName: "chevron.down")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(open ? Palette.blue : Palette.slate)
                    .rotationEffect(.degrees(open ? 180 : 0))
            }
            .frame(minHeight: height)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityHint(open ? "Closes the menu" : "Opens the menu")
    }
}

/// Goes straight into a round.
struct PlayRow: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.sm) {
                Txt(title, .bodyStrong, color: Palette.blue).frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "play.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(Palette.blue)
            }
            .frame(minHeight: 46)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }
}

/// One spec point or topic at the bottom of a drop-down. Tap it for a choice:
/// start a round, or browse with the answers showing.
struct DropItem: View {
    let title: String
    var detail: String? = nil
    var progress: Double? = nil
    var color: Color = Palette.blue
    var strong = false
    /// "flashcards" or "questions", for the two buttons.
    let unit: String
    let open: Bool
    let onToggle: () -> Void
    let onStart: () -> Void
    let onBrowse: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            DropButton(open: open, height: 46, action: onToggle) {
                if let progress { MiniRing(value: progress, color: color) }
                Txt(title, strong ? .bodyStrong : .body, color: strong ? Palette.blue : Palette.ink, lines: open ? nil : 2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let detail { Txt(detail, .small, color: Palette.slate, lines: 1) }
            }
            if open {
                HStack(spacing: Space.xs) {
                    choice("Start \(unit)", icon: "play.fill", bg: Palette.blue, fg: Palette.white, action: onStart)
                    choice("Browse \(unit)", icon: "eye.fill", bg: Palette.blueSoft, fg: Palette.blue, action: onBrowse)
                }
                .padding(.top, Space.xxs)
                .padding(.bottom, Space.sm)
                .transition(.opacity)
            }
        }
    }

    private func choice(_ label: String, icon: String, bg: Color, fg: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 11, weight: .bold))
                Text(verbatim: label).font(TextStyle.small.font.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.85)
            }
            .foregroundStyle(fg)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(bg, in: Capsule())
        }
        .buttonStyle(PressStyle())
    }
}

/// A small ring that fills as you learn, then becomes a tick.
struct MiniRing: View {
    let value: Double
    var color: Color = Palette.blue

    var body: some View {
        ZStack {
            if value >= 0.8 {
                Circle().fill(color)
                Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy)).foregroundStyle(Palette.white)
            } else {
                Circle().stroke(Palette.mist, lineWidth: 3.5)
                Circle()
                    .trim(from: 0, to: min(1, max(0, value.isFinite ? value : 0)))
                    .stroke(color, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
        }
        .frame(width: 22, height: 22)
        .accessibilityHidden(true)
    }
}
