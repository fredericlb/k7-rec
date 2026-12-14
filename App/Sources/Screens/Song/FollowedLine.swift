// A line of a text tab: highlighted while it is the one sung, and tappable when it carries a time.
import RehearsalText
import SwiftUI

extension View {
    func followed(index: Int, active: Int?, timed: Set<Int>, onTap: @escaping (Int) -> Void) -> some View {
        self
            .padding(.vertical, 2).padding(.horizontal, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(active == index ? Color.accentColor.opacity(0.22) : .clear, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
            .onTapGesture { if timed.contains(index) { onTap(index) } }
            .accessibilityAddTraits(timed.contains(index) ? .isButton : [])
            .accessibilityAction { if timed.contains(index) { onTap(index) } }
            .id(index)
            .modifier(LineMeasure(index: index))
    }
}

/// Where each line stands in the column: a sideways scroll nested in it keeps `scrollTo(id)` from moving the column.
private final class LineOffsets {
    var y: [Int: Double] = [:]
    static let space = "followed"
}

extension EnvironmentValues {
    @Entry fileprivate var lineOffsets: LineOffsets?
}

private struct LineMeasure: ViewModifier {
    let index: Int
    @Environment(\.lineOffsets) private var offsets

    func body(content: Content) -> some View {
        content.onGeometryChange(for: Double.self) { $0.frame(in: .named(LineOffsets.space)).minY } action: { offsets?.y[index] = $0 }
    }
}

/// A scrolling column of lines that brings `active` to its top: the sung line, or where an untimed take has reached.
struct FollowedScroll<Content: View>: View {
    var axes: Axis.Set = .vertical
    var active: Int?
    @ViewBuilder var content: Content
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var height = 0.0
    @State private var offsets = LineOffsets()
    @State private var position = ScrollPosition()

    var body: some View {
        let margin = Metrics(sizeClass).margin
        // While it follows, room under the text lets the last lines reach the top too.
        let room = active == nil ? 0 : max(height - 60, 0)
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    // A two-axis ScrollView centres short content, so the sideways scroll is nested.
                    if axes.contains(.horizontal) {
                        ScrollView(.horizontal) { content.padding(.horizontal, margin).padding(.vertical, 6) }
                    } else { content.padding(.horizontal, margin).padding(.vertical, 6) }
                    Color.clear.frame(height: room)
                }
                .coordinateSpace(.named(LineOffsets.space))
                .environment(\.lineOffsets, offsets)
            }
            .scrollPosition($position)
            .onGeometryChange(for: Double.self) { $0.size.height } action: { height = $0 }
            // A turn later, so the room under the text is laid out before the last lines are asked for.
            .task(id: active) {
                guard let line = active else { return }
                await Task.yield()
                withAnimation { if let y = offsets.y[line] { position.scrollTo(y: y) } else { proxy.scrollTo(line, anchor: .topLeading) } }
            }
        }
    }
}

/// The parsed lines of one text and its timed line numbers, parsed again only when the text or the transposition changes.
final class ParsedMemo {
    typealias Value = (lines: [ParsedLine], timed: Set<Int>)
    private var key: (text: String, semitones: Int)?
    private var value: Value = ([], [])
    private(set) var parses = 0

    func get(_ text: String, _ semitones: Int, parse: (String, Int) -> Value) -> Value {
        if let key, key.text == text, key.semitones == semitones { return value }
        parses += 1
        value = parse(text, semitones)
        key = (text, semitones)
        return value
    }
}
