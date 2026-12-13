import SwiftUI
import WebKit

// MARK: - Flashcards

/// One flashcard, in the four styles the website uses: flip, fill the gaps,
/// multiple choice and match up. Calls onDone(correct) once answered.
struct CardView: View {
    let card: Flashcard
    let onDone: (Bool) -> Void

    var body: some View {
        switch card.kind {
        case .flip: FlipCard(card: card, onDone: onDone)
        case .gap: GapCard(card: card, onDone: onDone)
        case .mcq: ChoiceCard(card: card, onDone: onDone)
        case .match: MatchCard(card: card, onDone: onDone)
        }
    }
}

private struct Face<Content: View>: View {
    let label: String
    var tone: CardTone = .white
    @ViewBuilder var content: () -> Content
    var body: some View {
        CardBox(tone: tone, padding: Space.xl) {
            Txt(label, .caption, color: tone == .ink ? Palette.highlight : Palette.slate)
            content()
        }
        .frame(minHeight: 220)
    }
}

private struct ResultPanel<Content: View>: View {
    let good: Bool
    @ViewBuilder var content: () -> Content
    var body: some View {
        CardBox(tone: good ? .soft : .highlight) { content() }
    }
}

private struct FlipCard: View {
    let card: Flashcard
    let onDone: (Bool) -> Void
    @State private var shown = false

    var body: some View {
        VStack(spacing: Space.md) {
            Face(label: "QUESTION") { Txt(card.front ?? "", .heading, selectable: true) }
            if shown {
                Face(label: "ANSWER", tone: .ink) { Txt(card.back ?? "", .body, color: Palette.white, selectable: true) }
                Txt("Be honest: did you have it?", .small, color: Palette.slate, align: .center).frame(maxWidth: .infinity)
                HStack(spacing: Space.sm) {
                    AppButton("Not yet", tone: .secondary, icon: "xmark") { onDone(false) }
                    AppButton("Got it", icon: "checkmark") { onDone(true) }
                }
            } else {
                AppButton("Show answer") { withAnimation(.easeOut(duration: 0.2)) { shown = true } }
            }
        }
    }
}

private struct GapCard: View {
    let card: Flashcard
    let onDone: (Bool) -> Void
    @State private var values: [String]
    @State private var checked: [Bool]?

    init(card: Flashcard, onDone: @escaping (Bool) -> Void) {
        self.card = card
        self.onDone = onDone
        _values = State(initialValue: Array(repeating: "", count: card.gapAnswers.count))
    }

    var body: some View {
        let answers = card.gapAnswers
        let parts = (card.gapText ?? "").components(separatedBy: "___")
        let prompt = parts.enumerated().map { i, p in i < parts.count - 1 ? "\(p)(\(i + 1))" : p }.joined()
        let allRight = checked?.allSatisfy { $0 } ?? false
        VStack(spacing: Space.md) {
            Face(label: "FILL THE GAPS") { Txt(prompt, .heading) }
            ForEach(answers.indices, id: \.self) { i in
                HStack(spacing: Space.xs) {
                    Txt("(\(i + 1))", .bodyStrong, color: Palette.slate).frame(width: 28, alignment: .leading)
                    TextField("", text: $values[i])
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .disabled(checked != nil)
                        .modifier(InputStyle(borderColor: checked.map { $0[i] ? Palette.green : Palette.red } ?? Palette.mistStrong))
                        .accessibilityLabel("Gap \(i + 1)")
                }
            }
            if let checked {
                ResultPanel(good: allRight) {
                    Txt(allRight ? "All right." : "Not quite.", .heading, color: allRight ? Palette.green : Palette.ink)
                    if !allRight {
                        Txt("Answers: " + answers.enumerated().map { "(\($0.offset + 1)) \($0.element.first ?? "")" }.joined(separator: "  "))
                    }
                    AppButton("Next") { onDone(checked.allSatisfy { $0 }) }
                }
            } else {
                AppButton("Check", disabled: values.allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty }) {
                    checked = answers.enumerated().map { Marking.gapCorrect(values[$0.offset], accepted: $0.element) }
                }
            }
        }
    }
}

/// An answer row: tappable, then green or red once checked.
struct OptionTile: View {
    var letter: String? = nil
    let text: String
    var picked = false
    var right = false
    var wrong = false
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.sm) {
                if let letter { Txt(letter, .bodyStrong, color: Palette.slate).frame(width: 22, alignment: .leading) }
                Txt(text).frame(maxWidth: .infinity, alignment: .leading)
                if right { Image(systemName: "checkmark.circle.fill").font(.system(size: 20)).foregroundStyle(Palette.green) }
                if wrong { Image(systemName: "xmark.circle.fill").font(.system(size: 20)).foregroundStyle(Palette.red) }
            }
            .padding(Space.md)
            .frame(minHeight: 64)
            .background(right ? Palette.greenSoft : wrong ? Palette.redSoft : picked ? Palette.blueSoft : Palette.card, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).strokeBorder(right ? Palette.green : wrong ? Palette.red : picked ? Palette.blue : Palette.mist, lineWidth: 1.5))
        }
        .buttonStyle(PressStyle())
        .disabled(!enabled)
        .accessibilityAddTraits(picked ? .isSelected : [])
    }
}

private struct ChoiceCard: View {
    let card: Flashcard
    let onDone: (Bool) -> Void
    @State private var order: [Int]
    @State private var pick: Int?

    init(card: Flashcard, onDone: @escaping (Bool) -> Void) {
        self.card = card
        self.onDone = onDone
        _order = State(initialValue: Array((card.options ?? []).indices).shuffled())
    }

    var body: some View {
        let options = card.options ?? []
        let correct = card.correct ?? -1
        VStack(spacing: Space.md) {
            Face(label: "MULTIPLE CHOICE") { Txt(card.question ?? "", .heading) }
            VStack(spacing: Space.xs) {
                ForEach(order, id: \.self) { i in
                    OptionTile(text: options[i], right: pick != nil && i == correct, wrong: pick == i && i != correct, enabled: pick == nil) { pick = i }
                }
            }
            if let pick {
                ResultPanel(good: pick == correct) {
                    Txt(pick == correct ? "Right." : "Not this time.", .heading, color: pick == correct ? Palette.green : Palette.ink)
                    if let why = card.why, !why.isEmpty { Txt(why) }
                    AppButton("Next") { onDone(pick == correct) }
                }
            }
        }
    }
}

private struct MatchCard: View {
    let card: Flashcard
    let onDone: (Bool) -> Void
    @State private var rights: [String]
    @State private var choice: [String?]
    @State private var active = 0
    @State private var checked = false

    init(card: Flashcard, onDone: @escaping (Bool) -> Void) {
        self.card = card
        self.onDone = onDone
        let pairs = card.pairs ?? []
        _rights = State(initialValue: pairs.compactMap { $0.count > 1 ? $0[1] : nil }.shuffled())
        _choice = State(initialValue: Array(repeating: nil, count: pairs.count))
    }

    var body: some View {
        let pairs = (card.pairs ?? []).filter { $0.count > 1 }
        let right = pairs.indices.map { choice[$0] == pairs[$0][1] }
        let allRight = right.allSatisfy { $0 }
        VStack(spacing: Space.md) {
            Face(label: "MATCH UP") { Txt(card.prompt ?? "", .heading) }
            ForEach(pairs.indices, id: \.self) { i in
                Button { if !checked { active = i } } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Txt(pairs[i][0], .bodyStrong)
                        Txt(choice[i] ?? "Tap, then choose below", .small, color: choice[i] == nil ? Palette.slate : Palette.ink)
                        if checked && !right[i] { Txt(pairs[i][1], .small, color: Palette.green) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(Space.md)
                    .frame(minHeight: 64)
                    .background(active == i && !checked ? Palette.blueSoft : Palette.card, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).strokeBorder(
                        checked ? (right[i] ? Palette.green : Palette.red) : active == i ? Palette.blue : Palette.mist, lineWidth: 1.5))
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("\(pairs[i][0]): \(choice[i] ?? "not matched")")
            }
            if !checked {
                Flow(spacing: Space.xs) {
                    ForEach(Array(rights.enumerated()), id: \.offset) { _, r in
                        let used = choice.contains(r)
                        Button {
                            var next = choice.map { $0 == r ? nil : $0 }
                            next[active] = r
                            choice = next
                            if let empty = next.firstIndex(where: { $0 == nil }) { active = empty }
                        } label: {
                            Txt(r, .small)
                                .padding(.horizontal, Space.sm)
                                .padding(.vertical, Space.xs)
                                .frame(minHeight: 40)
                                .background(Palette.card, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).strokeBorder(Palette.mistStrong, lineWidth: 1.5))
                                .opacity(used ? 0.45 : 1)
                        }
                        .buttonStyle(PressStyle())
                    }
                }
                AppButton("Check matches", disabled: choice.contains { $0 == nil }) { checked = true }
            } else {
                ResultPanel(good: allRight) {
                    Txt(allRight ? "All matched." : "\(right.filter { $0 }.count) of \(right.count) right.", .heading, color: allRight ? Palette.green : Palette.ink)
                    AppButton("Next") { onDone(allRight) }
                }
            }
        }
    }
}

// MARK: - Exam-style questions

struct QuestionResult {
    var correct: Bool
    var confident: Bool?
    var mistake: MistakeType?
}

/// One exam-style question. Before checking, the student says how sure they
/// are (the "sure but wrong" answers come back first). If they get it wrong,
/// they say why: didn't know it, exam technique, or a careless slip.
struct QuestionView: View {
    let q: Question
    var askWhy = true
    let onDone: (QuestionResult) -> Void

    @State private var picked: [Int] = []
    @State private var typed = ""
    @State private var confident: Bool?
    @State private var checked: Bool?
    @State private var mistake: MistakeType?

    var body: some View {
        let answers = q.answerIndexes ?? []
        let ready = q.kind == .numeric ? !typed.trimmingCharacters(in: .whitespaces).isEmpty : !picked.isEmpty
        VStack(alignment: .leading, spacing: Space.md) {
            Flow(spacing: Space.xs) {
                Tag(label: q.topic, tone: .blue)
                Tag(label: q.level)
                if q.kind == .multi { Tag(label: "Pick all that apply", tone: .amber) }
            }
            Txt(q.question, .heading, selectable: true)
            if let diagram = q.diagram {
                SVGView(svg: diagram)
                    .frame(height: 240)
                    .padding(Space.sm)
                    .background(Palette.card, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).strokeBorder(Palette.mist, lineWidth: 1))
            }

            if q.kind == .numeric {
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
            } else {
                VStack(spacing: Space.xs) {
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

            if let checked {
                CardBox(tone: checked ? .soft : .highlight) {
                    Txt(
                        checked ? (confident == false ? "Right, and now you know you know it." : "Right.") : confident == true ? "Sure but wrong. This one comes back first." : "Not this time.",
                        .heading, color: checked ? Palette.green : Palette.ink
                    )
                    if !checked { Txt("Answer: \(Marking.answerText(q))", .bodyStrong) }
                    if !q.explanation.isEmpty { Txt(q.explanation, selectable: true) }
                    if !checked && askWhy {
                        VStack(alignment: .leading, spacing: Space.xs) {
                            Txt("What went wrong?", .small, color: Palette.slate)
                            Flow(spacing: Space.xs) {
                                ForEach(MistakeType.allCases, id: \.self) { m in
                                    Chip(label: m.name, selected: mistake == m) { mistake = m }
                                }
                            }
                        }
                        .padding(.top, Space.xs)
                    }
                    AppButton("Next") { onDone(QuestionResult(correct: checked, confident: confident, mistake: mistake)) }
                        .padding(.top, Space.xs)
                }
            } else {
                VStack(alignment: .leading, spacing: Space.sm) {
                    Txt("How sure are you?", .small, color: Palette.slate)
                    HStack(spacing: Space.xs) {
                        Chip(label: "Sure", selected: confident == true, icon: "checkmark.shield") { confident = true }
                        Chip(label: "Not sure", selected: confident == false, icon: "questionmark.circle") { confident = false }
                    }
                    AppButton("Check answer", disabled: !ready) {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                        self.checked = q.kind == .numeric ? Marking.numericCorrect(typed, question: q) : Marking.choiceCorrect(q, picked: picked)
                    }
                }
            }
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
    let lines: [String]
    var onAgain: (() -> Void)? = nil
    let onClose: () -> Void

    var body: some View {
        Screen {
            VStack(spacing: Space.sm) {
                Image(systemName: "checkmark")
                    .font(.system(size: 44, weight: .bold))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 96, height: 96)
                    .background(Palette.highlight, in: Circle())
                Txt("\(right) of \(total)", .display, align: .center)
                Txt("right this round", .body, color: Palette.slate, align: .center)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, Space.xxl)
            CardBox {
                ForEach(lines, id: \.self) { Txt($0) }
            }
        } footer: {
            if let onAgain { AppButton("Another round", action: onAgain) }
            AppButton("Done", tone: onAgain == nil ? .primary : .secondary, action: onClose)
        }
    }
}
