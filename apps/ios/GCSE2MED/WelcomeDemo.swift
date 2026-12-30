import SwiftUI

/// The welcome animation: one short story, told by a phone that floats in 3D.
///
/// A scan runs down your topics and picks out the weak ones, then each weak
/// one jumps out of the phone to be fixed: first with a flashcard, then with
/// an exam question. When it drops back in, its ring is full.
///
/// Everything is drawn at one size and scaled as a whole, so it keeps its
/// proportions on every iPhone.
struct WelcomePhoneDemo: View {
    private enum Beat: Int, Comparable {
        case topics, scan, found, cardOut, cardFlip, cardTap, cardBack, askOut, askTap, askBack, done
        static func < (a: Beat, b: Beat) -> Bool { a.rawValue < b.rawValue }
    }

    private struct Topic {
        let name: String
        let subject: SubjectID
        let value: Double
        var isWeak = false
    }

    private static let canvas = CGSize(width: 330, height: 490)
    private static let phone = CGSize(width: 240, height: 490)
    private static let topics = [
        Topic(name: "Cell biology", subject: .biology, value: 0.92),
        Topic(name: "Isotopes", subject: .chemistry, value: 0.22, isWeak: true),
        Topic(name: "Energy", subject: .physics, value: 0.84),
        Topic(name: "Angles", subject: .maths, value: 0.3, isWeak: true),
        Topic(name: "Infection", subject: .biology, value: 0.88),
        Topic(name: "Bonding", subject: .chemistry, value: 0.95),
    ]
    private static let cardRow = 1, askRow = 3

    @State private var beat: Beat = .topics
    @State private var arrived = false
    @State private var sway = false
    @State private var visible = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: Space.sm) {
            GeometryReader { geo in
                let scale = min(geo.size.width / Self.canvas.width, geo.size.height / Self.canvas.height, 1.1)
                stage
                    .frame(width: Self.canvas.width, height: Self.canvas.height)
                    .scaleEffect(scale)
                    .frame(width: geo.size.width, height: geo.size.height)
            }
            Txt(caption, .bodyStrong, color: Palette.slate, align: .center)
                .id(caption)
                .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("A preview of GCSE2MED. It finds the topics you're weakest on, then fixes them with flashcards and exam questions.")
        .task { await play() }
    }

    private var caption: String {
        switch beat {
        case .topics, .scan, .found: "Every topic on your spec, checked"
        case .cardOut, .cardFlip, .cardTap, .cardBack: "Flashcards for your exam board"
        case .askOut, .askTap, .askBack: "Exam questions, marked instantly"
        case .done: "Weak spots, fixed"
        }
    }

    // MARK: The stage

    private var stage: some View {
        ZStack {
            backdrop
            ZStack {
                phoneBody
                jumpingOut
            }
            .rotation3DEffect(.degrees(reduceMotion ? 0 : sway ? 9 : -9), axis: (x: 0.12, y: 1, z: 0.03), perspective: 0.55)
            .rotation3DEffect(.degrees(arrived ? 0 : 38), axis: (x: 1, y: 0, z: 0), perspective: 0.6)
            .offset(y: drift(5) * -1)
            .offset(y: arrived ? 0 : 260)
            .opacity(arrived ? 1 : 0)
        }
    }

    /// One side of the sway or the other.
    private func drift(_ by: CGFloat) -> CGFloat { sway ? by : -by }

    /// Light behind the phone, drifting the other way, and its shadow on the floor.
    private var backdrop: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [Palette.sky.opacity(0.55), Palette.sky.opacity(0)], center: .center, startRadius: 10, endRadius: 200))
                .frame(width: 400, height: 400)
                .offset(x: drift(-22), y: drift(10))
            Ellipse()
                .fill(Palette.ink.opacity(0.22))
                .frame(width: 190, height: 26)
                .blur(radius: 16)
                .scaleEffect(sway ? 0.94 : 1.04)
                .offset(x: drift(-8), y: 250)
        }
    }

    /// Closer to you than the phone, so these move more.
    @ViewBuilder private var jumpingOut: some View {
        if isOut(.cardOut, .cardBack) {
            popped { DemoCard(flipped: beat >= .cardFlip, tapped: beat >= .cardTap) }
                .offset(x: drift(9))
                .transition(jump(from: Self.cardRow))
        }
        if isOut(.askOut, .askBack) {
            popped { DemoQuestion(tapped: beat >= .askTap) }
                .offset(x: drift(9))
                .transition(jump(from: Self.askRow))
        }
        if beat == .done && visible {
            streak
                .offset(x: 92 + drift(8), y: -196)
                .transition(.scale(scale: 0.2).combined(with: .opacity))
        }
        if beat == .cardTap { Burst().offset(x: 92, y: 98) }
        if beat == .askTap { Burst().offset(x: 0, y: 12) }
    }

    private func isOut(_ from: Beat, _ until: Beat) -> Bool { beat >= from && beat < until }

    /// Out of its own row, and back into it.
    private func jump(from row: Int) -> AnyTransition {
        let y = Self.rowY(row)
        return .asymmetric(
            insertion: .scale(scale: 0.35).combined(with: .offset(x: -20, y: y)).combined(with: .opacity),
            removal: .scale(scale: 0.3).combined(with: .offset(x: -20, y: y)).combined(with: .opacity)
        )
    }

    /// How far a row sits from the middle of the phone.
    private static func rowY(_ i: Int) -> CGFloat { -118 + CGFloat(i) * 56 }

    private func popped<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        content()
            .frame(width: 286)
            .background(Palette.white, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .shadow(color: Palette.ink.opacity(0.18), radius: 8, y: 5)
            .shadow(color: Palette.blue.opacity(0.35), radius: 30, y: 24)
    }

    private var streak: some View {
        HStack(spacing: 6) {
            GlyphShape(glyph: .flame).frame(width: 24, height: 24)
            Text(verbatim: "7").font(.system(size: 20, weight: .bold, design: .rounded)).foregroundStyle(Palette.ink)
        }
        .padding(.horizontal, 14)
        .frame(height: 46)
        .background(Palette.white, in: Capsule())
        .shadow(color: Palette.blue.opacity(0.3), radius: 14, y: 8)
    }

    // MARK: The phone

    private var phoneBody: some View {
        let busy = isOut(.cardOut, .cardBack) || isOut(.askOut, .askBack)
        return ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 42, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0x2A365F), Palette.ink, Palette.ink], startPoint: .topLeading, endPoint: .bottomTrailing))
                .shadow(color: Palette.blue.opacity(0.3), radius: 30, y: 24)
            ZStack(alignment: .top) {
                Palette.paper
                topicList.padding(.top, 48)
                scanLine
                Palette.blue.opacity(busy ? 0.16 : 0)
            }
            .clipShape(RoundedRectangle(cornerRadius: 34, style: .continuous))
            .padding(8)
            Capsule().fill(Palette.ink).frame(width: 70, height: 20).padding(.top, 17)
            // The edge of the glass catching the light.
            RoundedRectangle(cornerRadius: 42, style: .continuous)
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0), .white.opacity(0.18)], startPoint: sway ? .topLeading : .topTrailing, endPoint: .bottom), lineWidth: 1.5)
        }
        .frame(width: Self.phone.width, height: Self.phone.height)
    }

    private var topicList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: "Your spec").font(.system(size: 22, weight: .bold)).foregroundStyle(Palette.ink).padding(.leading, 4)
            ForEach(Self.topics.indices, id: \.self) { i in row(i) }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .opacity(visible ? 1 : 0)
    }

    private func row(_ i: Int) -> some View {
        let t = Self.topics[i]
        let fixed = t.isWeak && beat >= (i == Self.cardRow ? .cardBack : .askBack)
        let flagged = t.isWeak && beat >= .found && !fixed
        let color = Palette.subject(t.subject)
        let value = fixed ? 1 : t.value
        return HStack(spacing: 9) {
            ZStack {
                Circle().stroke(flagged ? Palette.red.opacity(0.18) : Palette.mist, lineWidth: 5)
                Circle()
                    .trim(from: 0, to: arrived ? value : 0)
                    .stroke(flagged ? Palette.red : color, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                if fixed {
                    Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy)).foregroundStyle(color)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .frame(width: 26, height: 26)
            Text(verbatim: t.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.ink).lineLimit(1)
            Spacer(minLength: 0)
            if flagged {
                Text(verbatim: "Weak").font(.system(size: 11, weight: .bold)).foregroundStyle(Palette.red)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Palette.white, in: Capsule())
                    .transition(.scale(scale: 0.3).combined(with: .opacity))
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 48)
        .background(flagged ? Palette.redSoft : fixed ? Palette.greenSoft : Palette.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .scaleEffect(flagged ? 1.03 : 1)
        .animation(.spring(response: 0.7, dampingFraction: 0.8).delay(beat == .topics ? Double(i) * 0.07 : 0), value: arrived)
    }

    /// The light that sweeps down the list.
    private var scanLine: some View {
        let on = beat == .scan
        return LinearGradient(colors: [Palette.blue.opacity(0), Palette.blue.opacity(0.28)], startPoint: .top, endPoint: .bottom)
            .frame(height: 90)
            .overlay(alignment: .bottom) {
                Rectangle().fill(Palette.blue).frame(height: 3).shadow(color: Palette.blue, radius: 6)
            }
            .offset(y: beat >= .scan ? 480 : -100)
            .animation(on ? .easeInOut(duration: 1.15) : nil, value: beat)
            .opacity(on ? 1 : 0)
            .allowsHitTesting(false)
    }

    // MARK: Timing

    private func play() async {
        if reduceMotion {
            arrived = true
            beat = .done
            return
        }
        withAnimation(.spring(response: 0.95, dampingFraction: 0.78)) { arrived = true }
        withAnimation(.easeInOut(duration: 3.4).repeatForever(autoreverses: true)) { sway = true }
        let script: [(Beat, Double, Animation)] = [
            (.scan, 0.2, .linear(duration: 0.1)),
            (.found, 1.05, .spring(response: 0.4, dampingFraction: 0.55)),
            (.cardOut, 0.9, .spring(response: 0.6, dampingFraction: 0.74)),
            (.cardFlip, 1.25, .spring(response: 0.75, dampingFraction: 0.8)),
            (.cardTap, 1.35, .spring(response: 0.3, dampingFraction: 0.55)),
            (.cardBack, 0.85, .spring(response: 0.55, dampingFraction: 0.82)),
            (.askOut, 0.75, .spring(response: 0.6, dampingFraction: 0.74)),
            (.askTap, 1.7, .spring(response: 0.32, dampingFraction: 0.6)),
            (.askBack, 1.25, .spring(response: 0.55, dampingFraction: 0.82)),
            (.done, 0.55, .spring(response: 0.5, dampingFraction: 0.58)),
        ]
        try? await Task.sleep(for: .seconds(0.9))
        while !Task.isCancelled {
            for (next, wait, animation) in script {
                try? await Task.sleep(for: .seconds(wait))
                if Task.isCancelled { return }
                withAnimation(animation) { beat = next }
            }
            try? await Task.sleep(for: .seconds(2.2))
            // Fade the list out and back, so the reset is never seen.
            withAnimation(.easeOut(duration: 0.25)) { visible = false }
            try? await Task.sleep(for: .seconds(0.3))
            beat = .topics
            withAnimation(.easeOut(duration: 0.35)) { visible = true }
            try? await Task.sleep(for: .seconds(0.9))
        }
    }
}

// MARK: - What jumps out

private struct DemoCard: View {
    let flipped: Bool
    let tapped: Bool

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                face(front: true).opacity(flipped ? 0 : 1)
                face(front: false).opacity(flipped ? 1 : 0).rotation3DEffect(.degrees(180), axis: (x: 0, y: 1, z: 0))
            }
            .rotation3DEffect(.degrees(flipped ? 180 : 0), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
            HStack(spacing: 7) {
                pill("Not yet", Palette.redSoft, Palette.red)
                pill("Nearly", Palette.amberSoft, Palette.amber)
                pill("Got it", tapped ? Palette.blue : Palette.blueSoft, tapped ? Palette.white : Palette.blue)
                    .scaleEffect(tapped ? 1.1 : 1)
                    .overlay { if flipped { Touch(down: tapped).offset(x: 14, y: 14) } }
            }
            .opacity(flipped ? 1 : 0.35)
        }
        .padding(14)
    }

    private func face(front: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(verbatim: front ? "What is an isotope?" : "Same element, different number of neutrons.")
                .font(.system(size: front ? 24 : 19, weight: .bold))
                .foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 18) {
                atom("C-12", neutrons: 6, show: !front)
                atom("C-14", neutrons: 8, show: !front)
            }
            .frame(maxWidth: .infinity)
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 196, alignment: .topLeading)
        .background(front ? Palette.tile : Palette.greenSoft, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    /// A nucleus: blue protons, yellow neutrons.
    private func atom(_ name: String, neutrons: Int, show: Bool) -> some View {
        VStack(spacing: 6) {
            Canvas { ctx, size in
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                let total = 6 + neutrons
                for i in 0..<total {
                    // Packed in a spiral, protons and neutrons mixed.
                    let a = Double(i) * 2.399963, d = 6.0 * Double(i).squareRoot()
                    let at = CGPoint(x: c.x + d * cos(a), y: c.y + d * sin(a))
                    let neutron = i % 2 == 1 || i >= 12
                    ctx.fill(Path(ellipseIn: CGRect(x: at.x - 6, y: at.y - 6, width: 12, height: 12)), with: .color(neutron ? Palette.highlight : Palette.blue))
                    ctx.stroke(Path(ellipseIn: CGRect(x: at.x - 6, y: at.y - 6, width: 12, height: 12)), with: .color(.white), lineWidth: 1)
                }
                ctx.stroke(Path(ellipseIn: CGRect(x: 2, y: 2, width: size.width - 4, height: size.height - 4)), with: .color(Palette.sky), lineWidth: 1.5)
            }
            .frame(width: 66, height: 66)
            Text(verbatim: show ? "\(neutrons) neutrons" : name).font(.system(size: 13, weight: .bold)).foregroundStyle(Palette.slate)
        }
    }

    private func pill(_ text: String, _ bg: Color, _ fg: Color) -> some View {
        Text(verbatim: text)
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(fg)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(bg, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
    }
}

private struct DemoQuestion: View {
    let tapped: Bool
    private let options = ["8", "15", "24"]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: "A regular polygon has exterior angles of 24°. How many sides?")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(options, id: \.self) { o in
                let right = tapped && o == "15"
                HStack {
                    Text(verbatim: o).font(.system(size: 17, weight: .semibold)).foregroundStyle(Palette.ink)
                    Spacer()
                    if right {
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 22)).foregroundStyle(Palette.green)
                            .transition(.scale(scale: 0.2).combined(with: .opacity))
                    }
                }
                .padding(.horizontal, 14)
                .frame(height: 44)
                .background(right ? Palette.greenSoft : Palette.tile, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(right ? Palette.green : .clear, lineWidth: 2))
                .scaleEffect(right ? 1.03 : 1)
                .overlay { if o == "15" { Touch(down: tapped).offset(x: 34, y: 14) } }
            }
            // Always there, so the card doesn't change height when it's marked.
            Text(verbatim: "Correct. 360 ÷ 24 = 15")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Palette.green)
                .opacity(tapped ? 1 : 0)
        }
        .padding(18)
    }
}

/// A fingertip that lands on the answer.
private struct Touch: View {
    let down: Bool
    @State private var near = false

    var body: some View {
        ZStack {
            Circle().stroke(Palette.blue.opacity(down ? 0 : 0.5), lineWidth: 2).frame(width: 30, height: 30).scaleEffect(down ? 2.2 : 1)
            Circle().fill(Palette.ink.opacity(0.28)).frame(width: 26, height: 26).scaleEffect(down ? 0.8 : 1)
        }
        .offset(x: near ? 0 : 60, y: near ? 0 : 90)
        .opacity(near ? 1 : 0)
        .onAppear { withAnimation(.easeOut(duration: 0.65).delay(0.45)) { near = true } }
    }
}

/// A small burst in the brand colours when an answer is right.
private struct Burst: View {
    @State private var out = false
    private static let colors = [Palette.blue, Palette.highlight, Palette.sky, Palette.green]

    var body: some View {
        ZStack {
            ForEach(0..<16, id: \.self) { i in
                let angle: Double = Double(i) * .pi / 8
                let far: Double = i % 2 == 0 ? 104 : 72
                let to = CGSize(width: cos(angle) * far, height: sin(angle) * far * 0.8 + 12)
                RoundedRectangle(cornerRadius: i % 3 == 0 ? 2 : 5)
                    .fill(Self.colors[i % 4])
                    .frame(width: i % 3 == 0 ? 6 : 9, height: i % 3 == 0 ? 14 : 9)
                    .rotationEffect(.radians(angle + (out ? 2.4 : 0)))
                    .offset(out ? to : .zero)
                    .scaleEffect(out ? 0.3 : 1)
                    .opacity(out ? 0 : 1)
            }
        }
        .onAppear { withAnimation(.easeOut(duration: 0.85)) { out = true } }
        .allowsHitTesting(false)
    }
}
