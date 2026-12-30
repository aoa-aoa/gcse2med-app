import SwiftUI

// Browse: go through a topic's flashcards or questions one at a time with the
// answers showing. Nothing is marked and nothing changes when a card is next
// due; it's for reading through. Swipe, or use the buttons.

struct BrowseCardsView: View {
    let subject: SubjectID
    var topic: String? = nil
    var chapter: Int? = nil

    @Environment(AuthStore.self) private var auth
    @State private var cards: [Flashcard]?
    @State private var names: [String: String] = [:]
    @State private var error: String?
    /// The round opens in the same place, so nothing closes in between.
    @State private var started = false

    var body: some View {
        ZStack {
            if started {
                FlashcardSessionView(subject: subject, topic: topic, chapter: chapter).transition(.opacity)
            } else {
                pager.transition(.opacity)
            }
        }
        .task { if cards == nil { await load() } }
    }

    private var pager: some View {
        BrowsePager(
            subject: subject, items: cards, error: error, unit: "flashcards",
            allowance: { max(0, Usage.freeCards - Usage.today().cards) },
            onSeen: { Usage.add(cards: 1) },
            start: { withAnimation(.easeInOut(duration: 0.22)) { started = true } },
            retry: { error = nil; Task { await load() } },
            title: { names["\($0.topic)|\($0.chapter ?? 0)"] ?? subject.name }
        ) { AnsweredCard(card: $0) }
    }

    private func load() async {
        do {
            let content = ContentStore.shared
            let board = auth.profile?.board(for: subject) ?? .aqa
            let triple = auth.profile?.isTriple == true
            let topics = try await content.flashcardTopics(subject, board: board)
            let order = Dictionary(topics.enumerated().map { ($0.element.key, $0.offset) }, uniquingKeysWith: { a, _ in a })
            for t in topics { names["\(t.key)|0"] = t.title }
            for c in await content.chapters(subject, board: board) { names["\(c.topic)|\(c.chapter)"] = c.title }
            cards = try await content.cards(subject, profile: auth.profile)
                .filter { (topic == nil || ContentStore.displayTopic($0, triple: triple) == topic) && (chapter == nil || $0.chapter == chapter) }
                .sorted { a, b in
                    let ta = order[ContentStore.displayTopic(a, triple: triple)] ?? 999, tb = order[ContentStore.displayTopic(b, triple: triple)] ?? 999
                    return ta == tb ? a.position < b.position : ta < tb
                }
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "Couldn't load the flashcards."
        }
    }
}

struct BrowseQuestionsView: View {
    let subject: SubjectID
    var topic: String? = nil

    @Environment(AuthStore.self) private var auth
    @State private var questions: [Question]?
    @State private var error: String?
    /// The round opens in the same place, so nothing closes in between.
    @State private var started = false

    var body: some View {
        ZStack {
            if started {
                QuestionSessionView(subject: subject, topic: topic).transition(.opacity)
            } else {
                pager.transition(.opacity)
            }
        }
        .task { if questions == nil { await load() } }
    }

    private var pager: some View {
        BrowsePager(
            subject: subject, items: questions, error: error, unit: "questions",
            allowance: { max(0, Usage.freeQuestions - Usage.today().questions) },
            onSeen: { Usage.add(questions: 1) },
            start: { withAnimation(.easeInOut(duration: 0.22)) { started = true } },
            retry: { error = nil; Task { await load() } },
            title: { $0.topic }
        ) { AnsweredQuestion(q: $0) }
    }

    private func load() async {
        do {
            let all = try await ContentStore.shared.questions(subject, profile: auth.profile, topic: topic)
            // Easy to hard inside a topic; the usual order across topics.
            questions = topic == nil ? all : all.sorted { ($0.levelOrder, $0.position) < ($1.levelOrder, $1.position) }
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "Couldn't load the questions."
        }
    }
}

// MARK: - The pages

/// Swipeable pages with a counter, back and next, and a way into a round at
/// the end. On the free plan each new page counts towards the daily limit.
private struct BrowsePager<Item: Identifiable, Page: View>: View where Item.ID == String {
    let subject: SubjectID
    let items: [Item]?
    let error: String?
    let unit: String
    let allowance: () -> Int
    let onSeen: () -> Void
    let start: () -> Void
    let retry: () -> Void
    let title: (Item) -> String
    @ViewBuilder let page: (Item) -> Page

    @Environment(AuthStore.self) private var auth
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var index: Int? = 0
    @State private var seen: Set<Int> = []
    /// How many pages the free plan has left today, fixed when browsing starts.
    @State private var limit: Int?
    @State private var opened = Date()

    var body: some View {
        Group {
            if let error {
                Screen {
                    Header(title: "\(subject.name) \(unit)")
                    Banner(tone: .red, text: error)
                } footer: {
                    AppButton("Try again", action: retry)
                }
            } else if let items {
                if items.isEmpty {
                    Screen {
                        Header(title: "\(subject.name) \(unit)")
                        EmptyState(icon: "rectangle.on.rectangle", title: "No \(unit) here for your course yet")
                    } footer: {
                        AppButton("Done") { dismiss() }
                    }
                } else {
                    pages(items)
                }
            } else {
                LoadingView()
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .onDisappear { if !seen.isEmpty { Minutes.add(seconds: min(3600, Date().timeIntervalSince(opened))) } }
    }

    private func pages(_ items: [Item]) -> some View {
        let shown = min(items.count, auth.fullAccess ? items.count : limit ?? allowance())
        let locked = shown < items.count
        // One more page at the end: start a round, or the free limit.
        let last = shown
        let at = min(index ?? 0, last)
        return VStack(spacing: Space.sm) {
            HStack(spacing: Space.sm) {
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 15, weight: .bold)).foregroundStyle(Palette.ink)
                        .frame(width: 44, height: 44).background(Palette.white, in: Circle())
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("Close")
                Txt(at < items.count ? title(items[min(at, items.count - 1)]) : "", .bodyStrong, lines: 2).frame(maxWidth: .infinity, alignment: .leading)
                Txt(at < shown ? "\(at + 1) of \(items.count)" : "", .small, color: Palette.slate, lines: 1)
            }
            .padding(.horizontal, Space.lg)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 0) {
                    ForEach(0..<(shown + 1), id: \.self) { i in
                        ScrollView {
                            Group {
                                if i < shown {
                                    page(items[i])
                                } else {
                                    endPage(locked: locked, count: items.count)
                                }
                            }
                            .padding(.horizontal, Space.lg)
                            .padding(.vertical, Space.xs)
                            .frame(maxWidth: maxContentWidth)
                            .frame(maxWidth: .infinity)
                        }
                        .containerRelativeFrame(.horizontal)
                        .id(i)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $index)
            HStack(spacing: Space.sm) {
                arrow("arrow.left", "Previous", on: at > 0) { move(to: at - 1) }
                if at < last {
                    AppButton("Next") { move(to: at + 1) }
                } else if locked {
                    AppButton("Go unlimited") { router.open(.plans) }
                } else {
                    AppButton("Start \(unit)", action: start)
                }
            }
            .padding(.horizontal, Space.lg)
            .padding(.bottom, Space.xs)
        }
        .padding(.top, Space.xs)
        .background(Palette.wash(subject).ignoresSafeArea())
        .onAppear {
            guard limit == nil else { return }
            limit = allowance()
            opened = Date()
            see(0)
        }
        .onChange(of: index) { _, i in if let i { see(i) } }
    }

    private func move(to i: Int) {
        UISelectionFeedbackGenerator().selectionChanged()
        withAnimation(.easeOut(duration: 0.28)) { index = i }
    }

    private func see(_ i: Int) {
        guard let items, i < items.count, auth.fullAccess || i < (limit ?? allowance()), seen.insert(i).inserted else { return }
        if !auth.fullAccess { onSeen() }
    }

    private func arrow(_ icon: String, _ label: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 18, weight: .bold)).foregroundStyle(Palette.ink)
                .frame(width: 56, height: 56).background(Palette.white, in: Circle())
        }
        .buttonStyle(PressStyle())
        .disabled(!on)
        .opacity(on ? 1 : 0.4)
        .accessibilityLabel(label)
    }

    private func endPage(locked: Bool, count: Int) -> some View {
        VStack(spacing: Space.md) {
            BrandIcon(glyph: unit == "questions" ? .questions : .flashcards, size: 88, fill: Palette.white)
            Txt(locked ? "That's today's free \(unit)" : "That's all \(count)", .title, align: .center)
            Txt(locked ? "Come back tomorrow, or go unlimited." : "Now try them without the answers.", .body, color: Palette.slate, align: .center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 96)
    }
}

// MARK: - A card and a question with the answer showing

private struct AnsweredCard: View {
    let card: Flashcard

    var body: some View {
        CardFace {
            switch card.kind {
            case .flip:
                Txt(card.front ?? "", .heading, selectable: true)
                CardFigure(card: card, full: true)
                AnswerBox(text: card.back ?? "")
            case .gap:
                filled
                CardFigure(card: card, full: true)
            case .mcq:
                Txt(card.question ?? "", .heading, selectable: true)
                CardFigure(card: card, full: true)
                VStack(spacing: Space.xs) {
                    ForEach(Array((card.options ?? []).enumerated()), id: \.offset) { i, o in
                        OptionTile(text: o, right: i == card.correct, enabled: false) {}
                    }
                }
                if let why = card.why, !why.isEmpty { AnswerBox(text: ChoiceCard.why(card)) }
            case .match:
                Txt(card.prompt ?? "", .heading, selectable: true)
                CardFigure(card: card, full: true)
                VStack(alignment: .leading, spacing: Space.xs) {
                    ForEach(Array((card.pairs ?? []).filter { $0.count > 1 }.enumerated()), id: \.offset) { _, pair in
                        VStack(alignment: .leading, spacing: 2) {
                            Txt(pair[0], .bodyStrong)
                            Txt(pair[1], .body, color: Palette.green)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(Space.sm)
                        .background(Palette.greenSoft, in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
                    }
                }
            }
        }
    }

    /// The sentence with its gaps filled in.
    private var filled: some View {
        let parts = (card.gapText ?? "").components(separatedBy: "___")
        let answers = card.gapAnswers
        var text = Text("")
        for (i, part) in parts.enumerated() {
            text = text + Text(verbatim: part)
            if i < parts.count - 1, i < answers.count {
                text = text + Text(verbatim: answers[i].first ?? "").foregroundColor(Palette.green).underline()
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

private struct AnsweredQuestion: View {
    let q: Question

    var body: some View {
        CardFace {
            Txt(q.question, .heading, selectable: true)
            if let diagram = q.diagram { SVGView(svg: diagram).frame(height: 240) }
            if q.kind != .numeric {
                VStack(spacing: Space.xs) {
                    ForEach(Array((q.options ?? []).enumerated()), id: \.offset) { i, o in
                        OptionTile(text: o, right: (q.answerIndexes ?? []).contains(i), enabled: false) {}
                    }
                }
            }
            AnswerBox(title: q.kind == .numeric ? Marking.answerText(q) : nil, text: q.explanation)
        }
    }
}

private struct AnswerBox: View {
    var title: String? = nil
    let text: String

    var body: some View {
        if title != nil || !text.isEmpty {
            VStack(alignment: .leading, spacing: Space.xxs) {
                if let title { Txt(title, .heading, color: Palette.green, selectable: true) }
                if !text.isEmpty { Txt(text, .body, selectable: true) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Space.md)
            .background(Palette.greenSoft, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        }
    }
}
