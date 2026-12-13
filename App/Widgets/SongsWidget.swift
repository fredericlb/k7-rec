// The songs of one tag, picked in the widget's settings; a tap on a title opens the song.
import AppIntents
import SwiftUI
import WidgetKit

struct SongsWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "rocks.k7.rec.songs", intent: PickTag.self, provider: SongsProvider()) { entry in SongsView(entry: entry) }
            .configurationDisplayName("Songs by tag")
            .description("The songs that carry a tag. Edit the widget to pick it.")
            .supportedFamilies([.systemMedium])
    }
}

struct PickTag: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Songs by tag"
    @Parameter(title: "Tag", optionsProvider: Tags()) var tag: String?

    struct Tags: DynamicOptionsProvider {
        func results() async throws -> [String] { WidgetSongs.tags(WidgetSongs.read()) }
    }
}

struct SongsEntry: TimelineEntry {
    let date = Date()
    let tag: String?
    let songs: [WidgetSong]
}

struct SongsProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> SongsEntry { SongsEntry(tag: nil, songs: []) }
    func snapshot(for configuration: PickTag, in context: Context) async -> SongsEntry { entry(configuration) }
    func timeline(for configuration: PickTag, in context: Context) async -> Timeline<SongsEntry> { Timeline(entries: [entry(configuration)], policy: .never) }

    private func entry(_ configuration: PickTag) -> SongsEntry {
        SongsEntry(tag: configuration.tag, songs: WidgetSongs.tagged(WidgetSongs.read(), configuration.tag))
    }
}

private struct SongsView: View {
    let entry: SongsEntry
    /// Two columns of four rows are what the medium size holds.
    private let room = 8

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(entry.tag ?? "All songs", systemImage: entry.tag == nil ? "music.note" : "tag.fill")
                    .font(.system(size: 14, weight: .bold)).foregroundStyle(Ink.accent).lineLimit(1)
                Spacer()
                if entry.songs.count > room { Text("+\(entry.songs.count - room)").font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.textSecondary) }
            }
            if entry.songs.isEmpty {
                Text(entry.tag == nil ? "Open K7 REC to list your songs." : "No song carries this tag.")
                    .font(.system(size: 14)).foregroundStyle(Ink.textSecondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(alignment: .top, spacing: 12) {
                    column(Array(entry.songs.prefix(room / 2)))
                    column(Array(entry.songs.prefix(room).dropFirst(room / 2)))
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .containerBackground(Ink.ground, for: .widget)
    }

    private func column(_ songs: [WidgetSong]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(songs) { song in
                Link(destination: K7Link.song(song.id).url) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(song.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.text).lineLimit(1)
                        Text(song.artist.isEmpty ? " " : song.artist).font(.system(size: 10)).foregroundStyle(Ink.textSecondary).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(maxHeight: 31)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}
