// The rec button: a tap opens K7 REC and starts a take.
import SwiftUI
import WidgetKit

struct RecordWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "rocks.k7.rec.record", provider: OneEntry()) { _ in RecordView() }
            .configurationDisplayName("REC")
            .description("Opens K7 REC and starts recording.")
            .supportedFamilies(families)
    }

    private var families: [WidgetFamily] {
        #if targetEnvironment(macCatalyst)
        [.systemSmall]
        #else
        [.systemSmall, .accessoryCircular]
        #endif
    }
}

private struct Now: TimelineEntry { let date = Date() }

private struct OneEntry: TimelineProvider {
    func placeholder(in context: Context) -> Now { Now() }
    func getSnapshot(in context: Context, completion: @escaping (Now) -> Void) { completion(Now()) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Now>) -> Void) { completion(Timeline(entries: [Now()], policy: .never)) }
}

private struct RecordView: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if family == .systemSmall {
                VStack(spacing: 10) {
                    button(ring: 84, dot: 40, line: 5)
                    Text("REC").font(.system(size: 15, weight: .bold)).foregroundStyle(Ink.text)
                }
            } else {
                ZStack {
                    AccessoryWidgetBackground()
                    button(ring: 36, dot: 18, line: 3)
                }
                .widgetAccentable()
            }
        }
        .containerBackground(Ink.ground, for: .widget)
        .widgetURL(K7Link.record.url)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Record a take")
    }

    private func button(ring: CGFloat, dot: CGFloat, line: CGFloat) -> some View {
        ZStack {
            Circle().strokeBorder(Ink.record, lineWidth: line).frame(width: ring, height: ring)
            Circle().fill(Ink.record).frame(width: dot, height: dot)
        }
    }
}
