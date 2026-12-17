// The Songs list and the Add song menu: a new song without audio, or picked URLs and a file server's files for the library.
import SwiftUI
import UniformTypeIdentifiers

struct SongsScreen: View {
    @Environment(AppModel.self) private var model
    @State private var picking = false
    @State private var pickFolder = false
    @State private var path: [Song] = []
    @State private var browsingServer = false
    @State private var settingsOpen = false
    @State private var missingOpen = false
    @State private var missingArtist = ""
    @State private var missingTitle = ""
    @State private var newOpen = false
    @State private var newTitle = ""
    @State private var newArtist = ""
    @State private var pickedTags: Set<String> = []
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var metrics: Metrics { Metrics(sizeClass) }

    /// The tags in use as chips, to keep the songs that carry every picked one.
    @ViewBuilder private var tagBar: some View {
        let tags = model.library.songs.allTags
        if !tags.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: K7Space.s8) {
                    ForEach(tags, id: \.self) { tag in
                        let on = pickedTags.contains { $0.lowercased() == tag.lowercased() }
                        Button { toggle(tag) } label: {
                            Text(tag).font(.system(size: 15, weight: .semibold)).padding(.horizontal, 14).frame(minHeight: 36)
                                .foregroundStyle(on ? k7.onAccent : k7.text)
                                .background(on ? k7.accent : k7.fillControl, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(.horizontal, metrics.margin)
            }
            .padding(.top, 8)
        }
    }

    private func toggle(_ tag: String) {
        if let held = pickedTags.first(where: { $0.lowercased() == tag.lowercased() }) { pickedTags.remove(held) } else { pickedTags.insert(tag) }
    }

    var body: some View {
        NavigationStack(path: $path) {
            // A ZStack, not an overlay: an overlay of the scroll view proposed no width, and the empty state wrapped at every word.
            ZStack {
                ScrollView {
                    tagBar
                    CardRows(items: model.library.songs.tagged(pickedTags).favoritesFirst, separatorInset: 74) { song in
                        NavigationLink(value: song) {
                            RowLabel(title: song.title, second: song.artist) { IconTile(symbol: song.favorite ? "star.fill" : "music.note") }
                                .padding(.leading, K7Space.s20).padding(.trailing, K7Space.s16)
                        }
                        .buttonStyle(.plain)
                        .accessibilityValue(song.favorite ? "Favourite" : "")
                        .contextMenu {
                            Button(song.favorite ? "Remove from favourites" : "Add to favourites", systemImage: song.favorite ? "star.slash" : "star") {
                                Task { await model.toggleFavorite(song) }
                            }
                        }
                    }
                    .padding(.horizontal, metrics.margin).padding(.top, 8)
                    .opacity(model.library.songs.isEmpty ? 0 : 1)
                }
                if model.library.songs.isEmpty {
                    EmptyState(symbol: "music.note", title: "No songs yet", sentence: "Import a song folder or an audio file, or make a new song, with Add song.")
                }
            }
            .screenBackground()
            .k7Header("Songs", subtitle: count(model.library.songs.tagged(pickedTags).count, "song"))
            .onChange(of: model.library.songs.allTags) { _, tags in pickedTags = pickedTags.filter { p in tags.contains { $0.lowercased() == p.lowercased() } } }
            .onChange(of: model.library.songs.count) { if DebugLaunch.openFirst, path.isEmpty, let s = model.library.songs.first { path = [s] } }
            .navigationDestination(for: Song.self) { SongScreen(song: $0) }
            .navigationDestination(isPresented: $settingsOpen) { SettingsScreen() }
            .onChange(of: model.sharedSong, initial: true) { _, id in
                guard let id, let song = model.library.songs.first(where: { $0.id == id }) else { return }
                path = [song]
                model.sharedSong = nil
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { settingsOpen = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Settings")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("New song", systemImage: "square.and.pencil") { newOpen = true }
                        Divider()
                        Button("Import a folder", systemImage: "folder") { pickFolder = true; picking = true }
                        Button("Import audio files", systemImage: "waveform") { pickFolder = false; picking = true }
                        if model.server.connected {
                            Button("From the file server", systemImage: "externaldrive.connected.to.line.below") { browsingServer = true }
                            Button("Missing song", systemImage: "questionmark.circle") { missingOpen = true }
                        }
                    } label: {
                        if metrics.wide { Label("Add song", systemImage: "plus").labelStyle(.titleAndIcon) } else { Image(systemName: "plus") }
                    }
                    .accessibilityLabel("Add song")
                }
            }
            .sheet(isPresented: $browsingServer) { ServerImportSheet().environment(model) }
            .alert("New song", isPresented: $newOpen) {
                TextField("Title", text: $newTitle)
                TextField("Artist", text: $newArtist)
                Button("Cancel", role: .cancel) { (newTitle, newArtist) = ("", "") }
                Button("Create") {
                    let (title, artist) = (newTitle, newArtist)
                    (newTitle, newArtist) = ("", "")
                    Task { await model.createSong(title: title, artist: artist) }
                }
            } message: { Text("A song without audio: add its chords, lyrics, tab or sheets.") }
            .alert("Missing song", isPresented: $missingOpen) {
                TextField("Artist", text: $missingArtist)
                TextField("Title", text: $missingTitle)
                Button("Cancel", role: .cancel) { (missingArtist, missingTitle) = ("", "") }
                Button("Add") {
                    let (artist, title) = (missingArtist, missingTitle)
                    (missingArtist, missingTitle) = ("", "")
                    Task { await model.reportMissingSong(artist: artist, title: title) }
                }
            } message: { Text("It is written to MISSING-SONGS.md at the root of your file server.") }
            .fileImporter(
                isPresented: $picking,
                allowedContentTypes: pickFolder ? [.folder] : [.audio],
                allowsMultipleSelection: true
            ) { result in
                if case .success(let urls) = result { Task { await model.importURLs(urls) } }
            }
        }
    }
}

/// "1 song", "3 songs": a count and its noun for a screen's subtitle.
func count(_ n: Int, _ noun: String) -> String { "\(n) \(noun)\(n == 1 ? "" : "s")" }
