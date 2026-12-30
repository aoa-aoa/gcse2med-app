import SwiftUI

/// GCSE2MED's own icon set, drawn in code so it stays sharp at any size and
/// matches the brand: a blue line drawing with one highlighter-yellow accent,
/// on a light blue tile. Used instead of emojis in onboarding and the app.
enum BrandGlyph: String, CaseIterable {
    // Subjects
    case maths, biology, chemistry, physics, english
    // Where marks go
    case forgetting, calculations, longAnswers, technique, careless
    // Aims
    case catchUp, mocks, topMarks, everyDay
    // App features
    case flashcards, questions, mistakes, path, sheets, papers, checklist, flame, clock, bell, bellOff, target, people

    static func subject(_ s: SubjectID) -> BrandGlyph {
        switch s {
        case .maths: .maths
        case .biology: .biology
        case .chemistry: .chemistry
        case .physics: .physics
        case .english: .english
        }
    }
}

/// A glyph on its rounded tile.
struct BrandIcon: View {
    let glyph: BrandGlyph
    var size: CGFloat = 44
    /// Drawn on a solid blue background (a selected option): white tile.
    var onBlue = false
    var tint: Color = Palette.blue
    var fill: Color = Palette.blueSoft

    /// A subject's icon in the subject's own colour.
    init(subject: SubjectID, size: CGFloat = 44) {
        glyph = .subject(subject)
        self.size = size
        tint = Palette.subject(subject)
        fill = Palette.subject(subject).opacity(0.12)
    }

    init(glyph: BrandGlyph, size: CGFloat = 44, onBlue: Bool = false, tint: Color = Palette.blue, fill: Color = Palette.blueSoft) {
        self.glyph = glyph
        self.size = size
        self.onBlue = onBlue
        self.tint = tint
        self.fill = fill
    }

    var body: some View {
        GlyphShape(glyph: glyph, line: onBlue ? Palette.blue : tint, accent: Palette.highlight)
            .frame(width: size * 0.62, height: size * 0.62)
            .frame(width: size, height: size)
            .background(onBlue ? Palette.white : fill, in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// The drawing itself, on a 24 × 24 grid.
struct GlyphShape: View {
    let glyph: BrandGlyph
    var line: Color = Palette.blue
    var accent: Color = Palette.highlight

    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width, size.height) / 24
            let ox = (size.width - 24 * s) / 2
            let oy = (size.height - 24 * s) / 2
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: ox + x * s, y: oy + y * s) }
            func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: ox + x * s, y: oy + y * s, width: w * s, height: h * s) }
            let stroke = StrokeStyle(lineWidth: 2 * s, lineCap: .round, lineJoin: .round)
            func draw(_ path: Path) { ctx.stroke(path, with: .color(line), style: stroke) }
            func fillAccent(_ path: Path) { ctx.fill(path, with: .color(accent)) }
            func fillLine(_ path: Path) { ctx.fill(path, with: .color(line)) }
            func seg(_ a: CGPoint, _ b: CGPoint) -> Path { var path = Path(); path.move(to: a); path.addLine(to: b); return path }

            switch glyph {
            case .maths:
                fillAccent(Path(roundedRect: r(13, 13, 8, 8), cornerRadius: 2 * s))
                draw(seg(p(4, 7), p(10, 7))); draw(seg(p(7, 4), p(7, 10)))
                draw(seg(p(14, 7), p(20, 7)))
                draw(seg(p(4.5, 14.5), p(9.5, 19.5))); draw(seg(p(9.5, 14.5), p(4.5, 19.5)))
                draw(seg(p(14, 16), p(20, 16))); draw(seg(p(14, 19), p(20, 19)))
            case .biology:
                fillAccent(Path(ellipseIn: r(9, 9, 6, 6)))
                draw(Path(roundedRect: r(3, 4, 18, 16), cornerRadius: 8 * s))
                draw(Path(ellipseIn: r(9, 9, 6, 6)))
                fillLine(Path(ellipseIn: r(6, 7, 2, 2))); fillLine(Path(ellipseIn: r(16, 15, 2, 2)))
            case .chemistry:
                var flask = Path()
                flask.move(to: p(9, 3)); flask.addLine(to: p(9, 10)); flask.addLine(to: p(4, 19))
                flask.addQuadCurve(to: p(6, 21), control: p(3.5, 21)); flask.addLine(to: p(18, 21))
                flask.addQuadCurve(to: p(20, 19), control: p(20.5, 21)); flask.addLine(to: p(15, 10)); flask.addLine(to: p(15, 3))
                var liquid = Path()
                liquid.move(to: p(6.5, 15)); liquid.addLine(to: p(17.5, 15)); liquid.addLine(to: p(19.4, 19))
                liquid.addQuadCurve(to: p(18, 20.2), control: p(19.6, 20.2)); liquid.addLine(to: p(6, 20.2))
                liquid.addQuadCurve(to: p(4.6, 19), control: p(4.4, 20.2)); liquid.closeSubpath()
                fillAccent(liquid)
                draw(flask); draw(seg(p(8, 3), p(16, 3)))
                fillLine(Path(ellipseIn: r(10.5, 11, 2, 2)))
            case .physics:
                fillAccent(Path(ellipseIn: r(10, 10, 4, 4)))
                draw(Path(ellipseIn: r(2, 8, 20, 8)))
                var tilt = Path(ellipseIn: r(2, 8, 20, 8))
                tilt = tilt.applying(CGAffineTransform(translationX: -p(12, 12).x, y: -p(12, 12).y).concatenating(CGAffineTransform(rotationAngle: .pi / 3)).concatenating(CGAffineTransform(translationX: p(12, 12).x, y: p(12, 12).y)))
                draw(tilt)
                let back = tilt.applying(CGAffineTransform(translationX: -p(12, 12).x, y: -p(12, 12).y).concatenating(CGAffineTransform(rotationAngle: .pi / 3)).concatenating(CGAffineTransform(translationX: p(12, 12).x, y: p(12, 12).y)))
                draw(back)
            case .english:
                fillAccent(Path(roundedRect: r(13, 6, 7, 3), cornerRadius: 1 * s))
                var book = Path()
                book.move(to: p(12, 6)); book.addQuadCurve(to: p(3, 5), control: p(8, 4)); book.addLine(to: p(3, 19))
                book.addQuadCurve(to: p(12, 20), control: p(8, 18)); book.addQuadCurve(to: p(21, 19), control: p(16, 18))
                book.addLine(to: p(21, 5)); book.addQuadCurve(to: p(12, 6), control: p(16, 4)); book.addLine(to: p(12, 20))
                draw(book)
                draw(seg(p(6, 10), p(9.5, 10.5))); draw(seg(p(6, 14), p(9.5, 14.5)))
            case .forgetting:
                fillAccent(Path(ellipseIn: r(14, 3, 7, 7)))
                var head = Path()
                head.move(to: p(7, 21)); head.addLine(to: p(7, 17)); head.addQuadCurve(to: p(4, 10), control: p(3, 14))
                head.addQuadCurve(to: p(12, 3), control: p(4, 3)); head.addQuadCurve(to: p(19, 11), control: p(19, 4))
                head.addLine(to: p(20.5, 14)); head.addLine(to: p(18.5, 14.5)); head.addLine(to: p(18.5, 17))
                head.addQuadCurve(to: p(15, 18), control: p(18.5, 18)); head.addLine(to: p(15, 21))
                draw(head)
                draw(seg(p(9, 9), p(9, 9))); draw(seg(p(12, 9), p(12, 9)))
            case .calculations:
                fillAccent(Path(roundedRect: r(7, 5, 10, 4), cornerRadius: 1 * s))
                draw(Path(roundedRect: r(5, 2.5, 14, 19), cornerRadius: 3 * s))
                draw(Path(roundedRect: r(7, 5, 10, 4), cornerRadius: 1 * s))
                for (x, y) in [(8.5, 13.0), (12.0, 13.0), (15.5, 13.0), (8.5, 17.0), (12.0, 17.0), (15.5, 17.0)] {
                    fillLine(Path(ellipseIn: r(CGFloat(x) - 1, CGFloat(y) - 1, 2, 2)))
                }
            case .longAnswers:
                fillAccent(Path(roundedRect: r(3, 15, 11, 4), cornerRadius: 2 * s))
                draw(seg(p(4, 5), p(20, 5))); draw(seg(p(4, 9), p(20, 9))); draw(seg(p(4, 13), p(16, 13)))
                var pen = Path()
                pen.move(to: p(15, 20)); pen.addLine(to: p(21, 14)); pen.addLine(to: p(22, 15)); pen.addLine(to: p(16, 21)); pen.addLine(to: p(14.5, 21.5)); pen.closeSubpath()
                draw(pen)
            case .technique, .target:
                fillAccent(Path(ellipseIn: r(9, 9, 6, 6)))
                draw(Path(ellipseIn: r(3, 3, 18, 18)))
                draw(Path(ellipseIn: r(7, 7, 10, 10)))
                fillLine(Path(ellipseIn: r(11, 11, 2, 2)))
            case .careless:
                fillAccent(Path(ellipseIn: r(4, 4, 11, 11)))
                draw(Path(ellipseIn: r(3, 3, 13, 13)))
                draw(seg(p(14, 14), p(21, 21)))
                draw(seg(p(7, 9.5), p(12, 9.5)))
            case .catchUp:
                fillAccent(Path(ellipseIn: r(9, 9, 6, 6)))
                var arc1 = Path()
                arc1.addArc(center: p(12, 12), radius: 8 * s, startAngle: .degrees(200), endAngle: .degrees(340), clockwise: false)
                draw(arc1)
                var arc2 = Path()
                arc2.addArc(center: p(12, 12), radius: 8 * s, startAngle: .degrees(20), endAngle: .degrees(160), clockwise: false)
                draw(arc2)
                draw(seg(p(19.5, 9.2), p(19.5, 5.5))); draw(seg(p(19.5, 9.2), p(16, 8.5)))
                draw(seg(p(4.5, 14.8), p(4.5, 18.5))); draw(seg(p(4.5, 14.8), p(8, 15.5)))
            case .mocks:
                fillAccent(Path(roundedRect: r(9, 2, 6, 4), cornerRadius: 1.5 * s))
                draw(Path(roundedRect: r(4.5, 4, 15, 18), cornerRadius: 3 * s))
                draw(Path(roundedRect: r(9, 2, 6, 4), cornerRadius: 1.5 * s))
                draw(seg(p(8, 12), p(10, 14))); draw(seg(p(10, 14), p(15, 9.5)))
                draw(seg(p(8, 18), p(16, 18)))
            case .topMarks:
                var star = Path()
                for i in 0..<10 {
                    let angle = Double(i) * .pi / 5 - .pi / 2
                    let radius: CGFloat = i % 2 == 0 ? 9.5 : 4.2
                    let point = p(12 + radius * CGFloat(cos(angle)), 12.5 + radius * CGFloat(sin(angle)))
                    if i == 0 { star.move(to: point) } else { star.addLine(to: point) }
                }
                star.closeSubpath()
                fillAccent(star)
                draw(star)
            case .everyDay:
                fillAccent(Path(roundedRect: r(13, 13, 5, 5), cornerRadius: 1.2 * s))
                draw(Path(roundedRect: r(3, 5, 18, 16), cornerRadius: 3 * s))
                draw(seg(p(3, 10), p(21, 10))); draw(seg(p(8, 3), p(8, 7))); draw(seg(p(16, 3), p(16, 7)))
            case .flashcards:
                fillAccent(Path(roundedRect: r(7, 3, 14, 10), cornerRadius: 2.5 * s))
                draw(Path(roundedRect: r(7, 3, 14, 10), cornerRadius: 2.5 * s))
                draw(Path(roundedRect: r(3, 9, 14, 12), cornerRadius: 2.5 * s))
                draw(seg(p(6.5, 14), p(13, 14))); draw(seg(p(6.5, 17.5), p(11, 17.5)))
            case .questions:
                fillAccent(Path(ellipseIn: r(14, 14, 8, 8)))
                draw(Path(roundedRect: r(3, 3, 16, 16), cornerRadius: 4 * s))
                var q = Path()
                q.move(to: p(8.5, 8.5)); q.addQuadCurve(to: p(13.5, 8.5), control: p(11, 5)); q.addQuadCurve(to: p(11, 12.5), control: p(14.5, 11))
                draw(q)
                fillLine(Path(ellipseIn: r(10, 14.5, 2, 2)))
            case .mistakes:
                fillAccent(Path(ellipseIn: r(15, 3, 6, 6)))
                var arc = Path()
                arc.addArc(center: p(12, 13), radius: 8 * s, startAngle: .degrees(-60), endAngle: .degrees(240), clockwise: false)
                draw(arc)
                draw(seg(p(4.5, 9.5), p(4, 5))); draw(seg(p(4.5, 9.5), p(9, 9)))
                draw(seg(p(9.5, 10.5), p(14.5, 15.5))); draw(seg(p(14.5, 10.5), p(9.5, 15.5)))
            case .path:
                fillAccent(Path(ellipseIn: r(15, 2, 7, 7)))
                var route = Path()
                route.move(to: p(5, 20)); route.addQuadCurve(to: p(12, 13), control: p(14, 20)); route.addQuadCurve(to: p(18.5, 5.5), control: p(10, 6))
                ctx.stroke(route, with: .color(line), style: StrokeStyle(lineWidth: 2 * s, lineCap: .round, dash: [0.1 * s, 3.4 * s]))
                draw(Path(ellipseIn: r(3, 18, 4, 4)))
                draw(Path(ellipseIn: r(15, 2, 7, 7)))
            case .sheets:
                draw(Path(roundedRect: r(5, 3, 14, 18), cornerRadius: 2.5 * s))
                fillAccent(Path(roundedRect: r(8, 6.5, 8, 4), cornerRadius: 1 * s))
                draw(seg(p(8.5, 14), p(15.5, 14))); draw(seg(p(8.5, 17.5), p(13, 17.5)))
            case .papers:
                draw(Path(roundedRect: r(3, 3, 18, 18), cornerRadius: 3 * s))
                var line = Path()
                line.move(to: p(6.5, 16)); line.addLine(to: p(10.5, 11.5)); line.addLine(to: p(13.5, 14)); line.addLine(to: p(17.5, 8))
                draw(line)
                fillAccent(Path(ellipseIn: r(15.5, 6, 4, 4)))
            case .checklist:
                fillAccent(Path(roundedRect: r(3, 4, 6, 6), cornerRadius: 1.5 * s))
                draw(Path(roundedRect: r(3, 4, 6, 6), cornerRadius: 1.5 * s))
                draw(Path(roundedRect: r(3, 14, 6, 6), cornerRadius: 1.5 * s))
                draw(seg(p(13, 7), p(21, 7))); draw(seg(p(13, 17), p(21, 17)))
            case .flame:
                var flame = Path()
                flame.move(to: p(12, 2.5)); flame.addQuadCurve(to: p(19, 14), control: p(19, 8)); flame.addQuadCurve(to: p(12, 21.5), control: p(19, 21.5))
                flame.addQuadCurve(to: p(5, 14), control: p(5, 21.5)); flame.addQuadCurve(to: p(8.5, 8.5), control: p(5, 10.5)); flame.addQuadCurve(to: p(12, 2.5), control: p(11, 8))
                fillAccent(flame); draw(flame)
            case .clock:
                fillAccent(Path(ellipseIn: r(5, 5, 14, 14)))
                draw(Path(ellipseIn: r(3, 3, 18, 18)))
                draw(seg(p(12, 7), p(12, 12))); draw(seg(p(12, 12), p(15.5, 14)))
            case .bell, .bellOff:
                fillAccent(Path(ellipseIn: r(10, 18, 4, 4)))
                var bell = Path()
                bell.move(to: p(4, 17)); bell.addLine(to: p(20, 17)); bell.addQuadCurve(to: p(18, 13.5), control: p(18, 16)); bell.addLine(to: p(18, 10))
                bell.addQuadCurve(to: p(6, 10), control: p(12, 1.5)); bell.addLine(to: p(6, 13.5)); bell.addQuadCurve(to: p(4, 17), control: p(6, 16))
                draw(bell)
                if glyph == .bellOff {
                    // A bar across the bell, with a gap either side so it reads at small sizes.
                    ctx.blendMode = .destinationOut
                    ctx.stroke(seg(p(4, 3.5), p(20.5, 20.5)), with: .color(.black), style: StrokeStyle(lineWidth: 5 * s, lineCap: .round))
                    ctx.blendMode = .normal
                    draw(seg(p(3.5, 3), p(20.5, 20.5)))
                }
            case .people:
                fillAccent(Path(ellipseIn: r(14, 5, 6, 6)))
                draw(Path(ellipseIn: r(5, 4, 7, 7)))
                var body1 = Path(); body1.move(to: p(2.5, 20)); body1.addQuadCurve(to: p(14.5, 20), control: p(8.5, 9)); draw(body1)
                var body2 = Path(); body2.move(to: p(15, 13.5)); body2.addQuadCurve(to: p(21.5, 19), control: p(21, 13)); draw(body2)
            }
        }
    }
}
