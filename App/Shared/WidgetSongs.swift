// The song list the app leaves in the App Group for the widget: titles and tags, never a song's files.
import Foundation

struct WidgetSong: Codable, Equatable, Identifiable {
    let id: String
    var title: String
    var artist: String
    var tags: [String]
}

enum WidgetSongs {
    static func file(in root: URL? = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.rocks.k7.rec")) -> URL? {
        root?.appendingPathComponent("widget-songs.json")
    }

    static func read(_ file: URL? = file()) -> [WidgetSong] {
        guard let file, let data = try? Data(contentsOf: file) else { return [] }
        return (try? JSONDecoder().decode([WidgetSong].self, from: data)) ?? []
    }

    /// Writes the list when it differs from the one there; true when it did, so the widgets are drawn again.
    @discardableResult
    static func write(_ songs: [WidgetSong], to file: URL? = file()) -> Bool {
        guard let file, songs != read(file) || !FileManager.default.fileExists(atPath: file.path) else { return false }
        guard let data = try? JSONEncoder().encode(songs) else { return false }
        return (try? data.write(to: file, options: .atomic)) != nil
    }

    /// Every tag in use, once whatever its case, sorted.
    static func tags(_ songs: [WidgetSong]) -> [String] {
        var seen = Set<String>()
        return songs.flatMap(\.tags).filter { seen.insert($0.lowercased()).inserted }.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    /// The songs that carry `tag`, whatever its case; all of them without one.
    static func tagged(_ songs: [WidgetSong], _ tag: String?) -> [WidgetSong] {
        guard let tag, !tag.isEmpty else { return songs }
        return songs.filter { $0.tags.contains { $0.lowercased() == tag.lowercased() } }
    }
}
