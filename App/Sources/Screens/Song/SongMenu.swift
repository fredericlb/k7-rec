// The ⋮ popover: the date, on iPhone the star, Info and the instrumental switch, then the buttons that edit the texts,
// fetch lyrics and split stems.
// What a reader gets wrong: it is a popover on the iPhone, so a control is used in place; the Mac lists the same actions in a Menu.
import SwiftUI

struct SongMenu: View {
    let song: Song
    let edit: (TextKind) -> Void
    let importLRC: () -> Void
    let downloadLyrics: () -> Void
    let stems: () -> Void
    let addSheet: () -> Void
    let addTabFile: () -> Void
    /// What does not fit beside the iPhone's view switch: Info, and the instrumental switch once there are stems.
    var info: (() -> Void)?
    /// What does not fit in the iPhone's bar: the star.
    var favorite: (() -> Void)?
    var instrumental: Bool?
    var switchVersion: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Added \(song.added.formatted(date: .abbreviated, time: .omitted))").font(.caption).foregroundStyle(k7.textSecondary)
            Divider()
            if let favorite {
                Button(song.favorite ? "Remove from favourites" : "Add to favourites", systemImage: song.favorite ? "star.slash" : "star", action: favorite)
            }
            if let info { Button("Info", systemImage: "info.circle", action: info) }
            if let instrumental {
                Button(instrumental ? "Play the full song" : "Play the instrumental", systemImage: instrumental ? "mic" : "mic.slash", action: switchVersion)
                    .accessibilityIdentifier("versionSwitch")
            }
            if favorite != nil || info != nil || instrumental != nil { Divider() }
            SongActions(song: song, edit: edit, importLRC: importLRC, downloadLyrics: downloadLyrics, stems: stems, addSheet: addSheet, addTabFile: addTabFile)
        }
        .tint(k7.text)
        .padding()
        .frame(minWidth: 280, idealWidth: 360, maxWidth: 400)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// The song's actions as buttons: the popover lays them out, a Mac menu lists them.
struct SongActions: View {
    @Environment(AppModel.self) private var model
    let song: Song
    let edit: (TextKind) -> Void
    let importLRC: () -> Void
    let downloadLyrics: () -> Void
    let stems: () -> Void
    let addSheet: () -> Void
    let addTabFile: () -> Void

    var body: some View {
        Group {
            // Adding a missing text or a sheet is the tab switch's (its + tabs) and the Sheets tab's chips, except beside a lone sheet.
            ForEach(TextKind.allCases.filter(has)) { kind in
                Button("Edit \(kind.title.lowercased())", systemImage: "text.alignleft") { edit(kind) }
            }
            Button("Add a tab file", systemImage: "doc.badge.plus") { addTabFile() }
            if song.sheets.count == 1 { Button("Add another sheet", systemImage: "doc.badge.plus") { addSheet() } }
            // Timing, LRCLIB and stems follow a recording; a song made without audio has none of them.
            if song.audioURL != nil {
                Button("Import timing from an LRC file", systemImage: "clock") { importLRC() }.disabled(!song.hasLyrics)
                Button(song.hasLyrics ? "Download timing from LRCLIB" : "Download lyrics from LRCLIB", systemImage: "arrow.down.circle") { downloadLyrics() }
                    .disabled(model.lyricsBusy)
                Button("Separate into stems", systemImage: "waveform.path") { stems() }
            }
        }
    }

    private func has(_ kind: TextKind) -> Bool {
        switch kind {
        case .lyrics: song.hasLyrics
        case .chords: song.hasChords
        case .tabs: song.hasTab
        }
    }
}
