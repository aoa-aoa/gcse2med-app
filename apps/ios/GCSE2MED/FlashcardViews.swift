import SwiftUI
import UIKit

// The upgraded flashcards, matching the GCSE2MED flashcard site:
// flip cards with a "blurt it out" box, diagrams with labels covered until
// you answer, fill the gap (forgiving marking), multiple choice with an
// explanation, and match up. Every card ends with Not yet / Nearly / Got it
// (or is rated for you when the answer can be checked), which decides when it
// comes back.

// MARK: - Diagrams

/// Card diagrams ship inside the app (CardImages/<name>.webp).
enum CardImages {
    private static let cache = NSCache<NSString, UIImage>()

    static func image(_ name: String) -> UIImage? {
        if let hit = cache.object(forKey: name as NSString) { return hit }
        for ext in ["webp", "png", "jpg"] {
            if let url = Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "CardImages"),
               let image = UIImage(contentsOfFile: url.path) {
                cache.setObject(image, forKey: name as NSString)
                return image
            }
        }
        return nil
    }
}

/// A card's diagram. On the question side, labels the student must name are
/// covered with blue boxes; once answered (`full`), the covers lift.
struct CardFigure: View {
    let card: Flashcard
    let full: Bool

    private var name: String? {
        guard let image = card.image else { return nil }
        if !full && card.imageMode == "back" && card.imageQuestion == nil { return nil }
        if !full, let q = card.imageQuestion { return q }
        return image
    }

    var body: some View {
        if let name, let ui = CardImages.image(name) {
            Image(uiImage: ui)
                .resizable()
                .scaledToFit()
                .overlay {
                    GeometryReader { geo in
                        ForEach(Array((card.overlays ?? []).enumerated()), id: \.offset) { _, o in
                            if o.k == "c" {
                                if !full { cover(o, geo.size) }
                            } else {
                                tag(o, geo.size)
                            }
                        }
                    }
                }
                .padding(Space.xs)
                .background(Palette.white, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).strokeBorder(Palette.mist, lineWidth: 1))
                .accessibilityLabel(full ? "Diagram for this card" : "Diagram for this question, with some labels covered")
        }
    }

    private func cover(_ o: CardOverlay, _ size: CGSize) -> some View {
        let w = size.width * o.w / 100
        let h = size.height * (o.h ?? 8) / 100
        return RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(Palette.blue)
            .overlay(Text(verbatim: o.t ?? "").font(.system(size: max(10, min(16, h * 0.55)), weight: .bold)).foregroundStyle(Palette.white))
            .frame(width: w, height: h)
            .position(x: size.width * (o.x + o.w / 2) / 100, y: size.height * (o.y + (o.h ?? 8) / 2) / 100)
    }

    private func tag(_ o: CardOverlay, _ size: CGSize) -> some View {
        let w = size.width * o.w / 100
        return Text(verbatim: o.t ?? "")
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(Palette.ink)
            .frame(width: max(22, w), height: 22)
            .background(Palette.highlight, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .position(x: size.width * (o.x + o.w / 2) / 100, y: size.height * o.y / 100 + 11)
    }
}

// MARK: - One card

/// One card in any of the four styles. Calls `onRated` with the rating once
/// the student has answered (flip cards: they choose; the rest: checked).
struct CardView: View {
    let card: Flashcard
    let state: CardState?
    let onRated: (Practice.Rating) -> Void

    var body: some View {
        switch card.kind {
        case .flip: FlipCard(card: card, state: state, onRated: onRated)
        case .gap: GapCard(card: card, onRated: onRated)
        case .mcq: ChoiceCard(card: card, onRated: onRated)
        case .match: MatchCard(card: card, onRated: onRated)
        }
    }
}

/// The white card the question sits on.
struct CardFace<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) { content() }
            .padding(Space.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: Radius.xl, style: .continuous))
            .cardShadow()
    }
}

/// Green or red feedback under an answer.
private struct Feedback: View {
    let good: Bool
    let title: String
    var detail: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Txt(title, .bodyStrong, color: good ? Palette.green : Palette.red)
            if let detail, !detail.isEmpty { Txt(detail, .body, selectable: true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.md)
        .background(good ? Palette.greenSoft : Palette.redSoft, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
    }
}

/// The three answers for a flip card, each saying when the card comes back.
struct RateButtons: View {
    let state: CardState?
    let onRate: (Practice.Rating) -> Void

    var body: some View {
        VStack(spacing: Space.xs) {
            HStack(spacing: Space.xs) {
                button(.notYet, bg: Palette.redSoft, fg: Palette.red)
                button(.nearly, bg: Palette.amberSoft, fg: Palette.amber)
                button(.gotIt, bg: Palette.blue, fg: Palette.white)
            }
        }
    }

    private func button(_ r: Practice.Rating, bg: Color, fg: Color) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onRate(r)
        } label: {
            VStack(spacing: 2) {
                Text(verbatim: r.label).font(.system(size: 17, weight: .bold))
                Text(verbatim: Practice.comesBack(state, rating: r)).font(TextStyle.caption.font)
                    .opacity(0.85)
            }
            .foregroundStyle(fg)
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(bg, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("\(r.label), comes back \(Practice.comesBack(state, rating: r))")
    }
}

private struct FlipCard: View {
    let card: Flashcard
    let state: CardState?
    let onRated: (Practice.Rating) -> Void
    @State private var blurt = ""
    @State private var shown = false
    @FocusState private var typing: Bool

    var body: some View {
        VStack(spacing: Space.md) {
            CardFace {
                Txt(card.front ?? "", .heading, selectable: true)
                CardFigure(card: card, full: shown)
                if shown {
                    if !blurt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            Txt("What you wrote", .caption, color: Palette.slate)
                            Txt(blurt, .body)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(Space.sm)
                        .background(Palette.tile, in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
                    }
                    Txt(card.back ?? "", .body, selectable: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(Space.md)
                        .background(Palette.greenSoft, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                } else {
                    TextField("Write what you remember", text: $blurt, axis: .vertical)
                        .lineLimit(3...6)
                        .focused($typing)
                        .font(TextStyle.body.font)
                        .padding(Space.sm)
                        .background(Palette.tile, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                }
            }
            if shown {
                RateButtons(state: state, onRate: onRated)
            } else {
                AppButton("Check my answer") {
                    typing = false
                    withAnimation(.easeOut(duration: 0.25)) { shown = true }
                }
            }
        }
    }
}

private struct GapCard: View {
    let card: Flashcard
    let onRated: (Practice.Rating) -> Void
    @State private var values: [String]
    @State private var marks: [Bool]?
    @FocusState private var focus: Int?

    init(card: Flashcard, onRated: @escaping (Practice.Rating) -> Void) {
        self.card = card
        self.onRated = onRated
        _values = State(initialValue: Array(repeating: "", count: card.gapAnswers.count))
    }

    var body: some View {
        let answers = card.gapAnswers
        let parts = (card.gapText ?? "").components(separatedBy: "___")
        let got = marks?.filter { $0 }.count ?? 0
        VStack(spacing: Space.md) {
            CardFace {
                Txt("Fill the gaps", .caption, color: Palette.blue)
                sentence(parts, answers: answers)
                CardFigure(card: card, full: marks != nil)
                ForEach(answers.indices, id: \.self) { i in
                    HStack(spacing: Space.xs) {
                        Text(verbatim: "\(i + 1)")
                            .font(TextStyle.caption.font)
                            .foregroundStyle(Palette.white)
                            .frame(width: 24, height: 24)
                            .background(marks.map { $0[i] ? Palette.green : Palette.red } ?? Palette.blue, in: Circle())
                        TextField("Gap \(i + 1)", text: $values[i])
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($focus, equals: i)
                            .submitLabel(i + 1 < answers.count ? .next : .done)
                            .onSubmit { focus = i + 1 < answers.count ? i + 1 : nil }
                            .disabled(marks != nil)
                            .modifier(InputStyle(borderColor: marks.map { $0[i] ? Palette.green : Palette.red } ?? Palette.tile))
                    }
                }
                if let marks {
                    let wrong = marks.enumerated().filter { !$0.element }.map { "\($0.offset + 1): \(answers[$0.offset].first ?? "")" }
                    Feedback(good: got == marks.count,
                             title: got == marks.count ? "All correct." : "You got \(got) of \(marks.count).",
                             detail: wrong.isEmpty ? nil : "Answers: " + wrong.joined(separator: "   "))
                }
            }
            if let marks {
                AppButton("Next card") { onRated(got == marks.count ? .gotIt : got > 0 ? .nearly : .notYet) }
            } else {
                AppButton("Check", disabled: values.allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty }) {
                    focus = nil
                    withAnimation(.easeOut(duration: 0.2)) { marks = Marking.gradeGaps(card, values: values) }
                }
                Button("Show me the answer") {
                    focus = nil
                    withAnimation(.easeOut(duration: 0.2)) { marks = Array(repeating: false, count: answers.count) }
                }
                .font(TextStyle.small.font.weight(.semibold))
                .foregroundStyle(Palette.blue)
                .frame(minHeight: 44)
            }
        }
    }

    /// The sentence with numbered gaps (filled in once checked).
    private func sentence(_ parts: [String], answers: [[String]]) -> some View {
        var text = Text("")
        for (i, part) in parts.enumerated() {
            text = text + Text(verbatim: part)
            if i < parts.count - 1 && i < values.count && i < answers.count {
                if marks != nil {
                    let shown = values[i].trimmingCharacters(in: .whitespaces).isEmpty || marks?[i] == false ? (answers[i].first ?? "") : values[i]
                    text = text + Text(verbatim: " \(shown) ").foregroundColor(marks?[i] == true ? Palette.green : Palette.red).bold()
                } else {
                    text = text + Text(verbatim: " (\(i + 1)) ______ ").foregroundColor(Palette.blue).bold()
                }
            }
        }
        return text
            .font(TextStyle.heading.font)
            .foregroundStyle(Palette.ink)
            .lineSpacing(4)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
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
                if let letter {
                    Text(verbatim: letter).font(TextStyle.small.font.weight(.bold))
                        .foregroundStyle(picked && !right && !wrong ? Palette.white : Palette.slate)
                        .frame(width: 28, height: 28)
                        .background(picked && !right && !wrong ? Palette.blue.opacity(0.0) : Palette.white, in: Circle())
                }
                Txt(text, .bodyStrong, color: picked && !right && !wrong ? Palette.white : Palette.ink).frame(maxWidth: .infinity, alignment: .leading)
                if right { Image(systemName: "checkmark.circle.fill").font(.system(size: 22)).foregroundStyle(Palette.green) }
                if wrong { Image(systemName: "xmark.circle.fill").font(.system(size: 22)).foregroundStyle(Palette.red) }
            }
            .padding(.horizontal, Space.md)
            .padding(.vertical, Space.sm)
            .frame(minHeight: 60)
            .background(right ? Palette.greenSoft : wrong ? Palette.redSoft : picked ? Palette.blue : Palette.tile, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).strokeBorder(right ? Palette.green : wrong ? Palette.red : .clear, lineWidth: 1.5))
        }
        .buttonStyle(PressStyle())
        .disabled(!enabled)
        .accessibilityAddTraits(picked ? .isSelected : [])
    }
}

struct ChoiceCard: View {
    let card: Flashcard
    let onRated: (Practice.Rating) -> Void
    @State private var order: [Int]
    @State private var pick: Int?

    init(card: Flashcard, onRated: @escaping (Practice.Rating) -> Void) {
        self.card = card
        self.onRated = onRated
        // Shuffle, but keep "none of these" / "all of these" last.
        let options = card.options ?? []
        let fixed = options.indices.filter { i in
            let o = options[i].lowercased()
            return o.hasPrefix("none of") || o.hasPrefix("all of") || o.hasPrefix("both of") || o.hasPrefix("neither")
        }
        let free = options.indices.filter { !fixed.contains($0) }.shuffled()
        _order = State(initialValue: free + fixed)
    }

    var body: some View {
        let options = card.options ?? []
        let correct = card.correct ?? -1
        VStack(spacing: Space.md) {
            CardFace {
                Txt("Multiple choice", .caption, color: Palette.blue)
                Txt(card.question ?? "", .heading, selectable: true)
                CardFigure(card: card, full: pick != nil)
                VStack(spacing: Space.xs) {
                    ForEach(order, id: \.self) { i in
                        if i < options.count {
                            OptionTile(text: options[i], right: pick != nil && i == correct, wrong: pick == i && i != correct, enabled: pick == nil) {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                withAnimation(.easeOut(duration: 0.2)) { pick = i }
                            }
                        }
                    }
                }
                if let pick {
                    Feedback(good: pick == correct, title: pick == correct ? "Correct." : "Not quite.", detail: Self.why(card))
                }
            }
            if let pick {
                AppButton("Next card") { onRated(pick == correct ? .gotIt : .notYet) }
            }
        }
    }

    /// Explanations never lean on option letters (the options are shuffled): quote the option instead.
    static func why(_ card: Flashcard) -> String {
        var w = card.why ?? ""
        let options = card.options ?? []
        for (i, letter) in ["A", "B", "C", "D"].enumerated() where i < options.count {
            for word in ["Option", "Answer", "Choice"] {
                w = w.replacingOccurrences(of: "\(word) \(letter)", with: "“\(options[i])”")
            }
        }
        return w
    }
}

private struct MatchCard: View {
    let card: Flashcard
    let onRated: (Practice.Rating) -> Void
    @State private var rightOrder: [Int]
    @State private var selected: Int?
    @State private var matched: Set<Int> = []
    @State private var wrongFlash: Int?
    @State private var misses = 0

    init(card: Flashcard, onRated: @escaping (Practice.Rating) -> Void) {
        self.card = card
        self.onRated = onRated
        _rightOrder = State(initialValue: Array((card.pairs ?? []).filter { $0.count > 1 }.indices).shuffled())
    }

    var body: some View {
        let pairs = (card.pairs ?? []).filter { $0.count > 1 }
        let done = matched.count == pairs.count
        VStack(spacing: Space.md) {
            CardFace {
                Txt("Match up", .caption, color: Palette.blue)
                Txt(card.prompt ?? "", .heading, selectable: true)
                CardFigure(card: card, full: true)
                HStack(alignment: .top, spacing: Space.xs) {
                    VStack(spacing: Space.xs) {
                        ForEach(pairs.indices, id: \.self) { k in
                            tile(pairs[k][0], state: matched.contains(k) ? .done : selected == k ? .selected : .idle) {
                                guard !matched.contains(k) else { return }
                                selected = k
                            }
                        }
                    }
                    VStack(spacing: Space.xs) {
                        ForEach(rightOrder, id: \.self) { k in
                            tile(pairs[k][1], state: matched.contains(k) ? .done : wrongFlash == k ? .wrong : .idle) { pickRight(k) }
                        }
                    }
                }
                if done {
                    Feedback(good: misses == 0, title: "All matched.", detail: misses == 0 ? "First time." : "\(misses) wrong tr\(misses == 1 ? "y" : "ies") on the way.")
                }
            }
            if done {
                AppButton("Next card") { onRated(misses == 0 ? .gotIt : misses <= 2 ? .nearly : .notYet) }
            }
        }
    }

    private enum TileState { case idle, selected, done, wrong }

    private func tile(_ text: String, state: TileState, action: @escaping () -> Void) -> some View {
        let bg: Color = switch state {
        case .idle: Palette.tile
        case .selected: Palette.blue
        case .done: Palette.greenSoft
        case .wrong: Palette.redSoft
        }
        return Button(action: action) {
            Txt(text, .small, color: state == .selected ? Palette.white : Palette.ink, align: .center)
                .frame(maxWidth: .infinity, minHeight: 52)
                .padding(.horizontal, Space.xs)
                .background(bg, in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Radius.sm, style: .continuous).strokeBorder(state == .done ? Palette.green : state == .wrong ? Palette.red : .clear, lineWidth: 1.5))
        }
        .buttonStyle(PressStyle())
        .disabled(state == .done)
    }

    private func pickRight(_ k: Int) {
        guard let s = selected, !matched.contains(k) else { return }
        if s == k {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            withAnimation(.easeOut(duration: 0.2)) { _ = matched.insert(k) }
            selected = nil
        } else {
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            misses += 1
            wrongFlash = k
            Task {
                try? await Task.sleep(for: .milliseconds(600))
                if wrongFlash == k { wrongFlash = nil }
            }
        }
    }
}

// MARK: - The session

/// A flashcard round: a mix (reviews first, then new cards in spec order),
/// one topic, one spec point, or cards picked for a reason (see Route).
struct FlashcardSessionView: View {
    let subject: SubjectID
    var topic: String? = nil
    var due = false
    var chapter: Int? = nil
    var filter: String? = nil

    @Environment(AuthStore.self) private var auth
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss

    private static let round = 15

    @State private var all: [Flashcard] = []
    @State private var topics: [FlashcardTopic] = []
    @State private var chapters: [FlashcardChapter] = []
    @State private var states: [String: CardState]?
    @State private var deck: [Flashcard] = []
    @State private var requeued: [String: Int] = [:]
    @State private var index = 0
    @State private var tally: [Practice.Rating: Int] = [:]
    @State private var finished = false
    @State private var started = Date()
    @State private var error: String?

    var body: some View {
        Group {
            if let error {
                Screen {
                    Header(title: "\(subject.name) flashcards")
                    Banner(tone: .red, text: error)
                } footer: {
                    AppButton("Try again") { self.error = nil; Task { await load() } }
                }
            } else if states == nil {
                LoadingView()
            } else if deck.isEmpty {
                Screen {
                    Header(title: "\(subject.name) flashcards")
                    EmptyState(icon: "rectangle.on.rectangle", title: due ? "Nothing due" : "No cards here for your course yet")
                } footer: {
                    AppButton("Done") { dismiss() }
                }
            } else if finished {
                endScreen
            } else {
                session
            }
        }
        .task { if states == nil { await load() } }
    }

    private var triple: Bool { auth.profile?.isTriple == true }

    // MARK: Session

    private var session: some View {
        let card = deck[index]
        let point = chapters.first { $0.topic == card.topic && $0.chapter == card.chapter }
        let topicTitle = topics.first { $0.key == ContentStore.displayTopic(card, triple: triple) }?.title ?? subject.name
        return Screen(background: Palette.wash(subject)) {
            SessionBar(done: index, total: deck.count, color: Palette.subject(subject)) { finishRound() }
            HStack(spacing: Space.xs) {
                BrandIcon(subject: subject, size: 32)
                Txt(point?.title ?? topicTitle, .bodyStrong, lines: 1).frame(maxWidth: .infinity, alignment: .leading)
                if card.highYield { Tag(label: "High-yield", tone: .highlight) }
                if states?[card.id] == nil { Tag(label: "New", tone: .blue) }
            }
            CardView(card: card, state: states?[card.id], onRated: rate).id("\(card.id)-\(index)")
        }
    }

    private var endScreen: some View {
        let answered = tally.values.reduce(0, +)
        let missed = answered - (tally[.gotIt] ?? 0)
        return SessionDoneView(
            right: tally[.gotIt] ?? 0, total: max(1, answered), unit: "got it",
            note: missed > 0 ? "The \(missed) you missed come back sooner" : "Every card, first time",
            onAgain: { build() }, onClose: { dismiss() }
        )
    }

    // MARK: Loading and building

    private func load() async {
        do {
            let content = ContentStore.shared
            let board = auth.profile?.board(for: subject) ?? .aqa
            all = try await content.cards(subject, profile: auth.profile)
            topics = try await content.flashcardTopics(subject, board: board)
            chapters = await content.chapters(subject, board: board)
            var loaded: [String: CardState] = [:]
            if let uid = auth.userID { loaded = await Practice.loadCardStates(userID: uid, subject: subject) }
            states = loaded
            build()
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "Couldn't load the flashcards."
        }
    }

    /// Spec order: topic order, then chapter, then the order the cards were written.
    private func specOrder(_ cards: [Flashcard]) -> [Flashcard] {
        let topicIndex = Dictionary(topics.enumerated().map { ($0.element.key, $0.offset) }, uniquingKeysWith: { a, _ in a })
        return cards.sorted { a, b in
            let ta = topicIndex[ContentStore.displayTopic(a, triple: triple)] ?? 999, tb = topicIndex[ContentStore.displayTopic(b, triple: triple)] ?? 999
            if ta != tb { return ta < tb }
            return a.position < b.position
        }
    }

    private func filtered(_ cards: [Flashcard], _ f: String) -> [Flashcard] {
        switch f {
        case "hy": return cards.filter(\.highYield)
        case "ma": return cards.filter { $0.maths == true }
        case "rp": return cards.filter { $0.practical == true }
        case "long": return cards.filter(\.isLongAnswer)
        case let section where section.hasPrefix("sec:"):
            let code = String(section.dropFirst(4))
            let inside = Set(chapters.filter { $0.sectionCode == code }.map { "\($0.topic)|\($0.chapter)" })
            return cards.filter { inside.contains("\($0.topic)|\($0.chapter ?? 0)") }
        default: return cards
        }
    }

    private func build() {
        guard let states else { return }
        var pool = all
        if let topic, !topic.isEmpty { pool = pool.filter { ContentStore.displayTopic($0, triple: triple) == topic } }
        if let chapter { pool = pool.filter { $0.chapter == chapter } }
        if let filter { pool = filtered(pool, filter) }
        let dueCards = pool.filter { states[$0.id]?.isDue == true }.shuffled()
        let dueIDs = Set(dueCards.map(\.id))
        let fresh = specOrder(pool.filter { states[$0.id] == nil })
        let rest = pool.filter { states[$0.id] != nil && !dueIDs.contains($0.id) }.shuffled()
        let ordered: [Flashcard]
        if due {
            ordered = dueCards
        } else if topic != nil || chapter != nil || filter != nil {
            ordered = dueCards + fresh + rest
        } else {
            // Today's mix: reviews first, a new card after every two.
            var mix: [Flashcard] = []
            var newIt = fresh.makeIterator()
            for (i, c) in dueCards.prefix(Self.round).enumerated() {
                mix.append(c)
                if i % 2 == 1, let n = newIt.next() { mix.append(n) }
            }
            while mix.count < Self.round, let n = newIt.next() { mix.append(n) }
            ordered = mix.isEmpty ? rest : mix
        }
        deck = Array(ordered.prefix(chapter != nil ? 40 : Self.round))
        requeued = [:]
        index = 0
        tally = [:]
        finished = false
        started = Date()
    }

    private func rate(_ rating: Practice.Rating) {
        let card = deck[index]
        let next = Practice.next(states?[card.id], rating: rating)
        states?[card.id] = next
        if let uid = auth.userID {
            Practice.recordCard(userID: uid, subject: subject, cardID: card.id, topic: card.topic, state: next, rating: rating)
        }
        tally[rating, default: 0] += 1
        Usage.add(cards: 1)

        // Not yet: back in 3 cards. Nearly: back in 8. No more than 3 times a round.
        if rating != .gotIt, (requeued[card.id] ?? 0) < 3 {
            requeued[card.id, default: 0] += 1
            let at = min(deck.count, index + 1 + (rating == .notYet ? 3 : 8))
            deck.insert(card, at: at)
        }

        let limitHit = !auth.fullAccess && Usage.today().cards >= Usage.freeCards
        if index + 1 >= deck.count || limitHit {
            if limitHit && index + 1 < deck.count { router.open(.plans) }
            finishRound()
        } else {
            index += 1
        }
    }

    private func finishRound() {
        let answered = tally.values.reduce(0, +)
        if answered > 0, !finished {
            let seconds = Date().timeIntervalSince(started)
            Minutes.add(seconds: seconds)
            if let uid = auth.userID {
                Practice.recordSession(userID: uid, kind: .flashcards, subject: subject, count: answered, correct: tally[.gotIt] ?? 0, seconds: seconds, topic: topic)
            }
            PlanLog.finish("flashcards")
            finished = true
        } else if answered == 0 {
            dismiss()
        }
    }
}

/// A circular progress ring with something in the middle.
struct ProgressRing<Label: View>: View {
    let value: Double
    var size: CGFloat = 44
    var color: Color = Palette.blue
    var track: Color = Palette.mist
    var line: CGFloat = 5
    @ViewBuilder var label: () -> Label

    var body: some View {
        ZStack {
            Circle().stroke(track, lineWidth: line)
            Circle()
                .trim(from: 0, to: min(1, max(0, value.isFinite ? value : 0)))
                .stroke(color, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
            label()
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityValue("\(Int((min(1, max(0, value.isFinite ? value : 0)) * 100).rounded())) percent")
    }
}
