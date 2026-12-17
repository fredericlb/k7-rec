// A staff drawn with Canvas: a clef, noteheads on lines and spaces with ledger lines, accidentals in columns and
// chords as stacks. The glyphs are Bravura's outlines (BravuraGlyphs.swift). Choices in docs/training.md.
import RehearsalTraining
import SwiftUI

/// A note to draw: its diatonic offset from the bottom line, an accidental, and how it reads.
struct StaffMark: Identifiable {
    enum Tone { case plain, current, right, wrong, ghost }
    let id: Int
    let offset: Int
    var accidental = 0
    var tone = Tone.plain
}

/// One column of the staff: a note, or a chord's stack of them.
struct StaffColumn: Identifiable {
    let id: Int
    var marks: [StaffMark]
}

struct StaffView: View {
    let clef: Clef
    let columns: [StaffColumn]
    /// A staff space in points.
    var space: CGFloat = 12

    /// Staff steps shown above and below the lines: three ledger lines each way and a little air.
    private let reach = (below: 8, above: 16)

    var body: some View {
        let height = CGFloat(reach.below + reach.above) * space / 2
        Canvas { context, size in
            let bottom = CGFloat(reach.above) * space / 2
            draw(&context, size: size, bottom: bottom)
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }

    /// `bottom` is the y of the bottom staff line.
    private func draw(_ context: inout GraphicsContext, size: CGSize, bottom: CGFloat) {
        let half = space / 2
        let left: CGFloat = 4, clefWidth = space * 3.6
        let lineColor = k7.textTertiary
        for line in 0..<5 {
            var p = Path()
            let y = bottom - CGFloat(line) * space
            p.move(to: CGPoint(x: left, y: y)); p.addLine(to: CGPoint(x: size.width - left, y: y))
            context.stroke(p, with: .color(lineColor), lineWidth: 1)
        }
        let clefPath = Glyph.path(clef == .treble ? Bravura.gClef : Bravura.fClef, scale: space * 4 / Bravura.unitsPerEm)
        // The G clef's origin is the G line (second from the bottom), the F clef's the F line (second from the top).
        let origin = CGPoint(x: left + space * 0.4, y: bottom - (clef == .treble ? space : 3 * space))
        context.fill(clefPath.offsetBy(dx: origin.x, dy: origin.y), with: .color(k7.text))

        let count = max(1, columns.count)
        let span = size.width - clefWidth - left - space * 1.5
        for (i, column) in columns.enumerated() {
            let cx = left + clefWidth + span * (CGFloat(i) + 0.5) / CGFloat(count)
            drawColumn(&context, column, cx: cx, bottom: bottom, half: half)
        }
    }

    private func drawColumn(_ context: inout GraphicsContext, _ column: StaffColumn, cx: CGFloat, bottom: CGFloat, half: CGFloat) {
        let marks = column.marks.sorted { $0.offset < $1.offset }
        // A second (adjacent steps) puts the upper note on the other side of the stem line.
        var side: [Int: CGFloat] = [:]
        for (i, mark) in marks.enumerated() {
            side[mark.id] = i > 0 && mark.offset - marks[i - 1].offset == 1 && side[marks[i - 1].id] == 0 ? 1 : 0
        }
        let headW = space * 1.35, headH = space * 0.95
        // Ledger lines span the whole stack once, so a chord shares them.
        let low = marks.first?.offset ?? 0, high = marks.last?.offset ?? 0
        var ledgers = Set<Int>()
        if low < 0 { for o in stride(from: -2, through: low, by: -2) { ledgers.insert(o) } }
        if high > 8 { for o in stride(from: 10, through: high, by: 2) { ledgers.insert(o) } }
        for o in ledgers {
            var p = Path()
            let y = bottom - CGFloat(o) * half
            p.move(to: CGPoint(x: cx - headW * 0.95, y: y)); p.addLine(to: CGPoint(x: cx + headW * 0.95 + headW, y: y))
            context.stroke(p, with: .color(k7.textTertiary), lineWidth: 1)
        }
        var lastColumnTop: [CGFloat] = []
        for mark in marks {
            let x = cx + (side[mark.id] ?? 0) * headW * 0.95
            let y = bottom - CGFloat(mark.offset) * half
            let rect = CGRect(x: x - headW / 2, y: y - headH / 2, width: headW, height: headH)
            let head = Path(ellipseIn: rect)
            let color = tone(mark.tone)
            context.fill(head, with: .color(color))
            if mark.accidental != 0 {
                // Accidentals stack leftward in columns, a new column when one would touch the one above it.
                var col = 0
                while col < lastColumnTop.count, abs(lastColumnTop[col] - y) < space * 2.6 { col += 1 }
                if col == lastColumnTop.count { lastColumnTop.append(y) } else { lastColumnTop[col] = y }
                let path = Glyph.path(mark.accidental > 0 ? Bravura.sharp : Bravura.flat, scale: space * 4 / Bravura.unitsPerEm)
                context.fill(path.offsetBy(dx: x - headW / 2 - space * 0.95 - CGFloat(col) * space * 1.05, dy: y), with: .color(color))
            }
        }
    }

    private func tone(_ tone: StaffMark.Tone) -> Color {
        switch tone {
        case .plain: k7.text
        case .current: k7.accent
        case .right: k7.accentSoft
        case .wrong: k7.record
        case .ghost: k7.textPlaceholder.opacity(0.6)
        }
    }
}

/// A Bravura outline from its SVG path data: M, L, C, Z only, y up in font units.
enum Glyph {
    nonisolated(unsafe) private static var cache: [String: [Segment]] = [:]
    private enum Segment { case move(CGPoint), line(CGPoint), curve(CGPoint, CGPoint, CGPoint), close }

    static func path(_ data: String, scale: CGFloat) -> Path {
        let segments = cache[data] ?? parse(data)
        cache[data] = segments
        var path = Path()
        func p(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x * scale, y: -point.y * scale) }
        for s in segments {
            switch s {
            case .move(let a): path.move(to: p(a))
            case .line(let a): path.addLine(to: p(a))
            case .curve(let a, let b, let c): path.addCurve(to: p(c), control1: p(a), control2: p(b))
            case .close: path.closeSubpath()
            }
        }
        return path
    }

    private static func parse(_ data: String) -> [Segment] {
        var tokens: [String] = []
        var number = ""
        for ch in data {
            if ch.isLetter {
                if !number.isEmpty { tokens.append(number); number = "" }
                tokens.append(String(ch))
            } else if ch == "-" || ch == "," || ch == " " {
                if !number.isEmpty { tokens.append(number); number = "" }
                if ch == "-" { number = "-" }
            } else { number.append(ch) }
        }
        if !number.isEmpty { tokens.append(number) }
        var out: [Segment] = []
        var i = 0
        var command = "M"
        func next() -> CGFloat { defer { i += 1 }; return CGFloat(Double(tokens[i]) ?? 0) }
        while i < tokens.count {
            if tokens[i].first?.isLetter == true { command = tokens[i]; i += 1 }
            switch command {
            case "M": out.append(.move(CGPoint(x: next(), y: next())))
            case "L": out.append(.line(CGPoint(x: next(), y: next())))
            case "H": let x = next(); out.append(.line(CGPoint(x: x, y: lastY(out))))
            case "V": let y = next(); out.append(.line(CGPoint(x: lastX(out), y: y)))
            case "C": out.append(.curve(CGPoint(x: next(), y: next()), CGPoint(x: next(), y: next()), CGPoint(x: next(), y: next())))
            case "Z", "z": out.append(.close)
            default: i += 1
            }
        }
        return out
    }

    private static func end(_ segments: [Segment]) -> CGPoint {
        for s in segments.reversed() {
            switch s {
            case .move(let a), .line(let a), .curve(_, _, let a): return a
            case .close: continue
            }
        }
        return .zero
    }
    private static func lastX(_ s: [Segment]) -> CGFloat { end(s).x }
    private static func lastY(_ s: [Segment]) -> CGFloat { end(s).y }
}
