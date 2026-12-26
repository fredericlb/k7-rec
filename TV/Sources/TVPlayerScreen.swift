// One song on the TV: its chords or lyrics, large, following the playback; play/pause on the remote.
import AVFoundation
import RehearsalReceive
import RehearsalText
import SwiftUI

struct TVPlayerScreen: View {
    let song: ReceivedSong
    var autoplay = false
    @State private var player: AVAudioPlayer?
    @State private var playing = false
    @State private var showsChords = true
    @State private var line: Int?
    @State private var highlighted = false
    @State private var page = 0

    private var text: String { showsChords && !song.chords.isEmpty || song.lyrics.isEmpty ? song.chords : song.lyrics }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 20) {
                Button(playing ? "Pause" : "Play", systemImage: playing ? "pause.fill" : "play.fill", action: toggle).disabled(player == nil)
                Button("Restart", systemImage: "backward.end.fill") { player?.currentTime = 0; follow() }.disabled(player == nil)
                if !song.chords.isEmpty, !song.lyrics.isEmpty {
                    Button(showsChords ? "Show lyrics" : "Show chords") { showsChords.toggle(); page = 0; follow() }
                }
                Spacer()
                Text(song.song.capo > 0 ? "\(song.song.title) · Capo \(song.song.capo)" : song.song.title).foregroundStyle(.secondary).lineLimit(1)
            }
            .font(.system(size: 24))
            .controlSize(.small)
            sheet
        }
        .padding(.top, 40)
        .ignoresSafeArea(edges: .vertical)
        // The sheet takes the screen: no tab bar, no title bar.
        .toolbar(.hidden, for: .tabBar, .navigationBar)
        .onPlayPauseCommand(perform: toggle)
        .onAppear {
            guard let url = song.audio else { return }
            try? AVAudioSession.sharedInstance().setCategory(.playback)
            player = try? AVAudioPlayer(contentsOf: url)
            if autoplay { toggle() }
        }
        .onDisappear { player?.stop() }
        .task(id: playing) {
            while playing, !Task.isCancelled {
                follow()
                if player?.isPlaying != true { playing = false }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    /// The height of one line and the width of one monospaced character, at the largest size.
    private static let size = 26.0, rowHeight = 34.0, advance = 0.6

    /// Two columns a page; the page holding the sung line is shown, left and right turn pages by hand.
    private var sheet: some View {
        let lines = SongText.displayLines(text, semitones: 0)
        let longest = lines.map(Self.length).max() ?? 1
        return GeometryReader { space in
            let width = (space.size.width - 60) / 2
            // Every line shrinks together when one is too long, so chords stay over their words.
            let scale = min(1, (width - 24) / (Double(max(longest, 1)) * Self.size * Self.advance))
            let columns = SheetColumns.split(lines, rows: Int(space.size.height / (Self.rowHeight * scale)))
            let pages = max((columns.count + 1) / 2, 1)
            let shown = min(page, pages - 1)
            HStack(alignment: .top, spacing: 60) {
                ForEach([shown * 2, shown * 2 + 1], id: \.self) { c in
                    VStack(alignment: .leading, spacing: 0) {
                        if c < columns.count {
                            ForEach(columns[c], id: \.self) { i in
                                row(lines[i], size: Self.size * scale)
                                    .lineLimit(1)
                                    .padding(.horizontal, 12)
                                    .frame(maxWidth: .infinity, minHeight: Self.rowHeight * scale, maxHeight: Self.rowHeight * scale, alignment: .leading)
                                    .background(highlighted && line == i ? Color.accentColor.opacity(0.3) : .clear, in: RoundedRectangle(cornerRadius: 8))
                            }
                        }
                    }
                    .frame(width: width, alignment: .topLeading)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .overlay(alignment: .bottomTrailing) {
                if pages > 1 { Text("\(shown + 1) / \(pages)").font(.system(size: 22)).foregroundStyle(.secondary) }
            }
            .onChange(of: line) { _, i in
                if let i, let c = columns.firstIndex(where: { $0.contains(i) }) { page = c / 2 }
            }
            .focusable()
            .onMoveCommand { direction in
                if direction == .left { page = max(shown - 1, 0) }
                if direction == .right { page = min(shown + 1, pages - 1) }
            }
        }
    }

    private static func length(_ line: ParsedLine) -> Int {
        switch line {
        case .empty: 0
        case .section(let label): label.count
        case .chords(let text): text.count
        case .lyrics(let segments): segments.reduce(0) { $0 + $1.text.count + ($1.chord.map { $0.count + 2 } ?? 0) }
        }
    }

    @ViewBuilder private func row(_ parsed: ParsedLine, size: Double) -> some View {
        let font = Font.system(size: size, design: showsChords ? .monospaced : .default)
        switch parsed {
        case .empty: Text(" ").font(font)
        case .section(let label): Text(label).font(font.bold()).foregroundStyle(.secondary)
        case .chords(let t): Text(t).font(font.bold()).foregroundStyle(Color.accentColor)
        case .lyrics(let segments):
            segments.reduce(Text("")) { out, s in
                let chord = showsChords ? s.chord.map { Text("[\($0)]").bold().foregroundStyle(Color.accentColor) } ?? Text("") : Text("")
                return Text("\(out)\(chord)\(Text(s.text))")
            }
            .font(font)
        }
    }

    private func toggle() {
        guard let player else { return }
        if player.isPlaying { player.pause() } else {
            try? AVAudioSession.sharedInstance().setActive(true)
            player.play()
        }
        playing = player.isPlaying
    }

    private func follow() {
        guard let player else { return }
        let at = SongText.takeLine(text, at: player.currentTime, length: player.duration)
        (line, highlighted) = (at?.line, at?.timed ?? false)
    }
}
