// The list of songs and the Receive screen.
import RehearsalReceive
import SwiftUI

struct TVSongsScreen: View {
    @Environment(TVModel.self) private var model
    @State private var playFirst = TVDebug.play

    var body: some View {
        NavigationStack {
            Group {
                if model.songs.isEmpty {
                    ContentUnavailableView("No songs yet", systemImage: "music.note", description: Text("Open the Receive tab, then send your library from the iPhone."))
                } else {
                    List(model.songs) { song in
                        NavigationLink {
                            TVPlayerScreen(song: song)
                        } label: {
                            HStack {
                                if song.song.favorite { Image(systemName: "star.fill") }
                                VStack(alignment: .leading) {
                                    Text(song.song.title)
                                    if !song.song.artist.isEmpty { Text(song.song.artist).font(.caption).foregroundStyle(.secondary) }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Songs")
            .navigationDestination(isPresented: $playFirst) {
                if let song = model.songs.first { TVPlayerScreen(song: song, autoplay: true) }
            }
        }
    }
}

struct TVReceiveScreen: View {
    @Environment(TVModel.self) private var model

    var body: some View {
        VStack(spacing: 40) {
            if let failure = model.failure {
                Text(failure)
            } else if let port = model.port {
                Text("On the iPhone, open Settings, then pair this Apple TV under “Send to Android or Apple TV”.").font(.headline)
                if let code = model.code {
                    Text(code).font(.system(size: 120, weight: .bold, design: .monospaced))
                } else {
                    Button("New code") { model.newCode() }
                }
                Text("Port \(String(port)) · \(model.songs.count == 1 ? "1 song" : "\(model.songs.count) songs") here").foregroundStyle(.secondary)
            } else {
                ProgressView()
            }
        }
        .padding(80)
        .task { await model.startReceiving() }
        .onDisappear { model.stopReceiving() }
    }
}
