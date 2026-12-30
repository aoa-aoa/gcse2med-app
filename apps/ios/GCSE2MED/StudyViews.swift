import SwiftUI
import WebKit

// MARK: - Exam-style questions

struct QuestionResult {
    var correct: Bool
    var mistake: MistakeType?
}

/// One exam-style question. If they get it wrong, they say why (didn't know
/// it, exam technique, or a careless slip), which shapes Today's plan.
struct QuestionView: View {
    let q: Question
    let onDone: (QuestionResult) -> Void

    @State private var picked: [Int] = []
    @State private var typed = ""
    @State private var checked: Bool?
    @State private var mistake: MistakeType?

    var body: some View {
        let ready = q.kind == .numeric ? !typed.trimmingCharacters(in: .whitespaces).isEmpty : !picked.isEmpty
        VStack(alignment: .leading, spacing: Space.md) {
            VStack(alignment: .leading, spacing: Space.md) {
                Txt(q.kind == .multi ? "\(q.topic): pick all that apply" : q.topic, .caption, color: Palette.slate)
                Txt(q.question, .heading, selectable: true)
                if let diagram = q.diagram { SVGView(svg: diagram).frame(height: 240) }
                if q.kind == .numeric { numberInput } else { choices }
            }
            .padding(Space.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: Radius.xl, style: .continuous))
            .cardShadow()

            if let checked {
                result(checked)
            } else {
                AppButton("Check", disabled: !ready) {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    let right = q.kind == .numeric ? Marking.numericCorrect(typed, question: q) : Marking.choiceCorrect(q, picked: picked)
                    UINotificationFeedbackGenerator().notificationOccurred(right ? .success : .warning)
                    withAnimation(.easeOut(duration: 0.2)) { self.checked = right }
                }
            }
        }
    }

    private var numberInput: some View {
        HStack(spacing: Space.xs) {
            if !q.prefix.isEmpty { Txt(q.prefix, .heading) }
            TextField(q.fractions ? "e.g. 0.5 or 1/2" : "Your answer", text: $typed)
                .keyboardType(q.fractions ? .default : .numbersAndPunctuation)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .disabled(checked != nil)
                .modifier(InputStyle(borderColor: checked.map { $0 ? Palette.green : Palette.red } ?? Palette.mistStrong, style: .heading))
                .accessibilityLabel("Your answer")
            if !q.unit.isEmpty { Txt(q.unit, .heading) }
        }
    }

    private var choices: some View {
        let answers = q.answerIndexes ?? []
        return VStack(spacing: Space.xs) {
            ForEach(Array((q.options ?? []).enumerated()), id: \.offset) { i, option in
                let isAnswer = answers.contains(i)
                OptionTile(
                    letter: String(UnicodeScalar(65 + i).map(Character.init) ?? "?"),
                    text: option,
                    picked: picked.contains(i),
                    right: checked != nil && isAnswer,
                    wrong: checked != nil && picked.contains(i) && !isAnswer,
                    enabled: checked == nil
                ) { toggle(i) }
            }
        }
    }

    private func result(_ right: Bool) -> some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Txt(right ? "Correct" : "Answer: \(Marking.answerText(q))", .bodyStrong, color: right ? Palette.green : Palette.red)
                if !q.explanation.isEmpty { Txt(q.explanation, selectable: true) }
            }
            .padding(Space.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(right ? Palette.greenSoft : Palette.redSoft, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
            if !right {
                Txt("What went wrong?", .small, color: Palette.slate)
                Flow(spacing: Space.xs) {
                    ForEach(MistakeType.allCases, id: \.self) { m in
                        Chip(label: m.name, selected: mistake == m) { mistake = m }
                    }
                }
            }
            AppButton("Next") { onDone(QuestionResult(correct: right, mistake: mistake)) }
                .padding(.top, Space.xxs)
        }
    }

    private func toggle(_ i: Int) {
        guard checked == nil else { return }
        if q.kind == .multi {
            if let at = picked.firstIndex(of: i) { picked.remove(at: at) } else { picked.append(i) }
        } else {
            picked = [i]
        }
    }
}

/// Draws a question's SVG diagram.
struct SVGView: UIViewRepresentable {
    let svg: String

    func makeUIView(context: Context) -> WKWebView {
        let web = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        web.isOpaque = false
        web.backgroundColor = .clear
        web.scrollView.isScrollEnabled = false
        web.isUserInteractionEnabled = false
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {
        guard context.coordinator.loaded != svg else { return }
        context.coordinator.loaded = svg
        let html = """
        <!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1">
        <style>html,body{margin:0;padding:0;height:100%;background:transparent;font-family:-apple-system,sans-serif}
        body{display:flex;align-items:center;justify-content:center}svg{width:100%;height:100%;max-height:100%}</style>
        </head><body>\(svg)</body></html>
        """
        web.loadHTMLString(html, baseURL: nil)
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator { var loaded: String? }
}

// MARK: - End of a round

struct SessionDoneView: View {
    let right: Int
    let total: Int
    var unit = "right"
    var note: String? = nil
    var onAgain: (() -> Void)? = nil
    let onClose: () -> Void

    var body: some View {
        let share = Double(right) / Double(max(1, total))
        Screen(background: Palette.white) {
            VStack(spacing: Space.lg) {
                ProgressRing(value: share, size: 180, color: Palette.blue, track: Palette.tile, line: 16) {
                    VStack(spacing: 0) {
                        Text(verbatim: "\(right)/\(total)").font(.system(size: 40, weight: .bold, design: .rounded)).foregroundStyle(Palette.ink)
                        Txt(unit, .small, color: Palette.slate)
                    }
                }
                VStack(spacing: Space.xs) {
                    Txt("Round done", .title, align: .center)
                    if let note { Txt(note, .body, color: Palette.slate, align: .center) }
                }
                HStack(spacing: 6) {
                    GlyphShape(glyph: .flame).frame(width: 20, height: 20)
                    Txt("\(max(1, Streak.current)) day streak", .bodyStrong)
                }
                .padding(.horizontal, Space.md)
                .frame(height: 44)
                .background(Palette.highlightSoft, in: Capsule())
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 72)
        } footer: {
            if let onAgain { AppButton("Another round", action: onAgain) }
            AppButton("Done", tone: onAgain == nil ? .primary : .secondary, action: onClose)
        }
    }
}
