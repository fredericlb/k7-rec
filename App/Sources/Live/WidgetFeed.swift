// Hands the song list to the widget whenever the library changes.
import WidgetKit

enum WidgetFeed {
    static func publish(_ songs: [Song]) {
        let list = songs.favoritesFirst.map { WidgetSong(id: $0.id, title: $0.title, artist: $0.artist, tags: $0.tags) }
        if WidgetSongs.write(list) { WidgetCenter.shared.reloadAllTimelines() }
    }
}
