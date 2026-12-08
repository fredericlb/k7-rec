// The Productions list: audio files the user added, each with a name and a play button; the row's menu renames or removes it.
import SwiftUI
import UniformTypeIdentifiers

struct ProductionsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var metrics: Metrics { Metrics(sizeClass) }
    @State private var picking = false
    @State private var renaming: Production?
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            // A ZStack, not an overlay: an overlay of the scroll view proposed no width, and the empty state wrapped at every word.
            ZStack {
                ScrollView {
                    CardRows(items: model.productions.productions, separatorInset: 68) { production in row(production) }
                        .padding(.horizontal, metrics.margin).padding(.top, 8)
                        .opacity(model.productions.productions.isEmpty ? 0 : 1)
                }
                if model.productions.productions.isEmpty {
                    EmptyState(symbol: "headphones", title: "No productions yet", sentence: "Add an audio file with the plus, or share one to K7 REC from another app.")
                }
            }
            .screenBackground()
            .k7Header("Productions", subtitle: count(model.productions.productions.count, "production"))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { picking = true } label: { Image(systemName: "plus") }.accessibilityLabel("Add production")
                }
            }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.audio], allowsMultipleSelection: true) { result in
                if case .success(let urls) = result, let failure = model.productions.add(urls) { model.notice = failure }
            }
            .alert("Rename", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("Name", text: $newName)
                Button("Cancel", role: .cancel) {}
                Button("Save") { if let p = renaming, let failure = model.productions.rename(p, to: newName) { model.notice = failure } }
            }
            .onAppear { model.productions.refresh() }
        }
    }

    private func row(_ production: Production) -> some View {
        let id = "production-" + production.id
        let playing = model.player.loadedID == id && model.player.isPlaying
        return HStack(spacing: 10) {
            Button { model.togglePlay(id: id, url: production.audioURL) } label: {
                Image(systemName: playing ? "pause.fill" : "play.fill")
                    .font(.system(size: 18)).foregroundStyle(k7.accentIcon)
                    .frame(width: K7Size.touch, height: K7Size.touch)
                    .background(k7.accentTile, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(playing ? "Pause" : "Play")
            RowLabel(title: production.name, second: production.added.formatted(date: .abbreviated, time: .omitted), chevron: false) { EmptyView() }
        }
        .padding(.leading, 14).padding(.trailing, K7Space.s16)
        .contextMenu {
            Button("Rename", systemImage: "pencil") { newName = production.name; renaming = production }
            Button("Delete", systemImage: "trash", role: .destructive) {
                if model.player.loadedID == id { model.player.unload() }
                model.productions.delete(production)
            }
        }
    }
}
