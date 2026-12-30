import PDFKit
import SwiftUI

// GCSE2MED summary sheets, laid out for a phone: one tall page per topic, for
// each board (scripts/phone-sheets makes them from the landscape PDFs). To add a
// subject, drop its PDF in StudyFiles/ and list its pages in
// summary-sheets.json; "Coming soon" turns into the sheets by itself.

struct SheetSet: Decodable {
    struct Page: Decodable, Identifiable {
        var page: Int
        var title: String
        var detail: String
        var id: Int { page }
    }

    var subject: String
    var board: String
    var file: String
    var pages: [Page]
}

enum SummarySheets {
    private static let all: [SheetSet] = StudyFiles.json("summary-sheets.json", as: [SheetSet].self) ?? []

    static func set(_ subject: SubjectID, board: Board) -> SheetSet? {
        all.first { $0.subject == subject.rawValue && $0.board == board.rawValue }
    }
}

struct SheetListView: View {
    let subject: SubjectID
    @Environment(AuthStore.self) private var auth
    @Environment(Router.self) private var router

    var body: some View {
        let sheets = SummarySheets.set(subject, board: auth.profile?.board(for: subject) ?? .aqa)
        Screen {
            Header(title: "\(subject.name) sheets") {
                Txt(auth.profile?.board(for: subject).name ?? "", .small, color: Palette.slate)
            }
            if let sheets {
                CardBox(spacing: 0) {
                    ForEach(sheets.pages) { p in
                        if p.page > 1 { Rule() }
                        RowView(icon: "doc.richtext", title: p.detail.isEmpty ? p.title : p.detail, subtitle: p.detail.isEmpty ? nil : p.title, tint: Palette.subject(subject)) {
                            router.open(.sheet(subject, page: p.page))
                        }
                    }
                }
            } else {
                EmptyState(icon: "doc.richtext", title: "Coming soon")
            }
        }
    }
}

/// One sheet, held upright: scroll down it, pinch to zoom, arrows or a swipe for the next.
struct SheetView: View {
    let subject: SubjectID
    @State var page: Int
    @Environment(AuthStore.self) private var auth

    var body: some View {
        let sheets = SummarySheets.set(subject, board: auth.profile?.board(for: subject) ?? .aqa)
        let url = sheets.flatMap { StudyFiles.url($0.file) }
        let count = sheets?.pages.count ?? 0
        VStack(spacing: 0) {
            Header(title: sheets?.pages.first { $0.page == page }?.title ?? "Summary sheet") {
                if let url {
                    ShareLink(item: url) { circle("square.and.arrow.up") }
                        .buttonStyle(PressStyle())
                        .accessibilityLabel("Share or print")
                }
            }
            .padding(.horizontal, Space.lg)
            .padding(.vertical, Space.xs)
            if let url {
                SheetPage(url: url, page: page) { step in turn(step, count) }
                HStack {
                    arrow("chevron.left", "Previous sheet", on: page > 1) { turn(-1, count) }
                    Spacer()
                    Txt("\(page) of \(count)", .small, color: Palette.slate)
                    Spacer()
                    arrow("chevron.right", "Next sheet", on: page < count) { turn(1, count) }
                }
                .padding(.horizontal, Space.lg)
                .padding(.vertical, Space.xs)
                .background(Palette.white)
            } else {
                EmptyState(icon: "doc.richtext", title: "This sheet isn't in the app yet").padding(Space.lg)
                Spacer()
            }
        }
        .background(Palette.white.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
    }

    private func turn(_ step: Int, _ count: Int) {
        let next = page + step
        guard next >= 1, next <= count else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        page = next
    }

    private func arrow(_ icon: String, _ label: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { circle(icon) }
            .buttonStyle(PressStyle())
            .disabled(!on)
            .opacity(on ? 1 : 0.35)
            .accessibilityLabel(label)
    }

    private func circle(_ icon: String) -> some View {
        Image(systemName: icon).font(.system(size: 16, weight: .semibold)).foregroundStyle(Palette.ink)
            .frame(width: 44, height: 44).background(Palette.tile, in: Circle())
    }
}

/// One page of the PDF, as wide as the phone.
private struct SheetPage: UIViewRepresentable {
    let url: URL
    let page: Int
    let onSwipe: (Int) -> Void

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.backgroundColor = .white
        view.displayMode = .singlePageContinuous
        view.displaysPageBreaks = false
        view.pageShadowsEnabled = false
        for direction in [UISwipeGestureRecognizer.Direction.left, .right] {
            let swipe = UISwipeGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.swiped(_:)))
            swipe.direction = direction
            swipe.delegate = context.coordinator
            view.addGestureRecognizer(swipe)
        }
        context.coordinator.view = view
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {
        let c = context.coordinator
        c.onSwipe = onSwipe
        if c.source?.documentURL != url { c.source = PDFDocument(url: url); c.shown = nil }
        guard c.shown != page, let sheet = c.source?.page(at: page - 1)?.copy() as? PDFPage else { return }
        c.shown = page
        // Just this sheet, so it fits the width and starts at the top.
        let one = PDFDocument()
        one.insert(sheet, at: 0)
        view.document = one
        view.autoScales = true
        DispatchQueue.main.async {
            view.minScaleFactor = view.scaleFactorForSizeToFit
            view.maxScaleFactor = view.scaleFactorForSizeToFit * 5
            view.scaleFactor = view.scaleFactorForSizeToFit
            let box = sheet.bounds(for: .cropBox)
            view.go(to: PDFDestination(page: sheet, at: CGPoint(x: box.minX, y: box.maxY)))
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var source: PDFDocument?
        var shown: Int?
        var onSwipe: (Int) -> Void = { _ in }
        weak var view: PDFView?

        @objc func swiped(_ g: UISwipeGestureRecognizer) {
            // Zoomed in, a sideways swipe moves around the sheet instead.
            guard let view, view.scaleFactor <= view.scaleFactorForSizeToFit * 1.05 else { return }
            onSwipe(g.direction == .left ? 1 : -1)
        }

        func gestureRecognizer(_ a: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith b: UIGestureRecognizer) -> Bool { true }
    }
}
