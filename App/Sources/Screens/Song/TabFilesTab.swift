// The Tab view of a song that has PDFs or images beside its written tab: chips for the text and each file, the picked one shown.
// What a reader gets wrong: the written tab is one chip among the files, and a file is removed here, never the text.
import SwiftUI

struct TabFilesTab: View {
    @Environment(AppModel.self) private var model
    let song: Song
    let progress: Double?
    /// Asks for another file, through the song screen's one file importer.
    let add: () -> Void
    /// The id of the picked file, nil for the written tab.
    @State private var pickedID: String?
    @State private var confirmRemove = false
    @State private var fullScreen = false
    private var picked: SongSheet? { song.tabFiles.first { $0.id == pickedID } ?? (song.hasTab ? nil : song.tabFiles.first) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                chips
                if picked != nil { expandButton.buttonStyle(.borderless).padding(.trailing) }
            }
            Divider()
            if let file = picked {
                SheetViewer(url: file.url, songID: song.id).id(file.id)
            } else {
                TabTab(text: song.tab, progress: progress)
            }
        }
        .fullScreenCover(isPresented: $fullScreen) {
            if let file = picked { FullScreenSheet(sheet: file, songID: song.id) { fullScreen = false }.environment(model) }
        }
        .confirmationDialog("Remove this file?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                if let file = picked { pickedID = nil; Task { if let failure = await model.library.removeSheet(file, from: song) { model.notice = failure } } }
            }
        }
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack {
                if song.hasTab {
                    Button("Text") { pickedID = nil }.buttonStyle(.bordered).tint(picked == nil ? .accentColor : .secondary)
                }
                ForEach(song.tabFiles) { file in
                    Button(file.name) { pickedID = file.id }
                        .buttonStyle(.bordered).tint(file.id == picked?.id ? .accentColor : .secondary)
                }
                Button(action: add) { Image(systemName: "plus").frame(minWidth: 30, minHeight: 30) }
                    .buttonStyle(.bordered).tint(.secondary)
                    .accessibilityLabel("Add a tab file")
                if picked != nil {
                    Button("Remove", systemImage: "trash", role: .destructive) { confirmRemove = true }.buttonStyle(.borderless)
                }
            }
            .padding(.horizontal).padding(.vertical, 6)
        }
    }

    private var expandButton: some View {
        Button { fullScreen = true } label: { Image(systemName: "arrow.up.left.and.arrow.down.right").target() }
            .accessibilityLabel("Full screen")
    }
}
