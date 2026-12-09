// The Productions list: each row plays its latest version; the row's menu adds a version, lists the older ones, renames or removes it.
import SwiftUI
import UniformTypeIdentifiers

struct ProductionsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var metrics: Metrics { Metrics(sizeClass) }
    @State private var picking = false
    /// The production a picked file becomes the next version of; nil when the file is a new production.
    @State private var versionTarget: Production?
    @State private var listing: Production?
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
                    Button { versionTarget = nil; picking = true } label: { Image(systemName: "plus") }.accessibilityLabel("Add production")
                }
            }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.audio], allowsMultipleSelection: true) { result in
                guard case .success(let urls) = result else { return }
                if let target = versionTarget {
                    if let url = urls.first { Task { await model.addProductionVersion(url, to: target) } }
                } else if let failure = model.productions.add(urls) { model.notice = failure }
            }
            .sheet(item: $listing) { VersionsSheet(production: $0).environment(model) }
            .alert("Rename", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("Name", text: $newName)
                Button("Cancel", role: .cancel) {}
                Button("Save") { if let p = renaming, let failure = model.productions.rename(p, to: newName) { model.notice = failure } }
            }
            .onAppear { model.productions.refresh(); Task { await model.syncProductions() } }
        }
    }

    private func row(_ production: Production) -> some View {
        let id = Self.playID(production.id, production.latest)
        let playing = model.player.loadedID == id && model.player.isPlaying
        let link = production.published ? production.latest.remote.flatMap { model.server.listenURL(ofRemote: $0) } : nil
        return HStack(spacing: 10) {
            Button { model.togglePlay(id: id, url: production.latest.audioURL) } label: {
                Image(systemName: playing ? "pause.fill" : "play.fill")
                    .font(.system(size: 18)).foregroundStyle(k7.accentIcon)
                    .frame(width: K7Size.touch, height: K7Size.touch)
                    .background(k7.accentTile, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(playing ? "Pause" : "Play")
            VStack(alignment: .leading, spacing: 2) {
                RowLabel(title: production.name, second: Self.second(production, syncing: model.productionsSyncing), chevron: false) { EmptyView() }
                if let link { Link(link.absoluteString, destination: link).font(.system(size: 13)).foregroundStyle(k7.accentIcon).lineLimit(1).truncationMode(.middle) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, 14).padding(.trailing, K7Space.s16)
        .contextMenu {
            if let link { Button("Copy link", systemImage: "link") { UIPasteboard.general.string = link.absoluteString } }
            Button("Add a version", systemImage: "plus.circle") { versionTarget = production; picking = true }
            if production.versions.count > 1 { Button("Versions", systemImage: "clock.arrow.circlepath") { listing = production } }
            if production.published {
                Button("Stop publishing", systemImage: "icloud.slash") { Task { await model.setPublished(false, for: production) } }
            } else if model.server.connected {
                Button("Publish to the server", systemImage: "icloud.and.arrow.up") { Task { await model.setPublished(true, for: production) } }
            }
            Button("Rename", systemImage: "pencil") { newName = production.name; renaming = production }
            Button("Delete", systemImage: "trash", role: .destructive) {
                if let loaded = model.player.loadedID, loaded.hasPrefix("production-" + production.id) { model.player.unload() }
                model.productions.delete(production)
            }
        }
    }

    static func playID(_ id: String, _ version: ProductionVersion) -> String { "production-\(id)-\(version.number)" }

    /// "v3 · 12 Dec 2026" once a production has more than one version, the date alone before.
    static func second(_ p: Production, syncing: Bool = false) -> String {
        let date = p.added.formatted(date: .abbreviated, time: .omitted)
        var line = p.versions.count > 1 ? "v\(p.latest.number) · \(date)" : date
        if p.published { line += p.pending.isEmpty ? " · Published" : syncing ? " · Sending…" : " · Waiting to send" }
        return line
    }
}

/// Every version of a production, the latest first, each with a play button to hear an earlier one again.
private struct VersionsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let production: Production

    var body: some View {
        NavigationStack {
            // The library's copy, so a version added while the sheet is open shows.
            let current = model.productions.productions.first { $0.id == production.id } ?? production
            ScrollView {
                CardRows(items: Array(current.versions.reversed()), separatorInset: 68) { v in
                    let id = ProductionsScreen.playID(current.id, v)
                    let playing = model.player.loadedID == id && model.player.isPlaying
                    HStack(spacing: 10) {
                        Button { model.togglePlay(id: id, url: v.audioURL) } label: {
                            Image(systemName: playing ? "pause.fill" : "play.fill")
                                .font(.system(size: 18)).foregroundStyle(k7.accentIcon)
                                .frame(width: K7Size.touch, height: K7Size.touch)
                                .background(k7.accentTile, in: Circle())
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(playing ? "Pause version \(v.number)" : "Play version \(v.number)")
                        RowLabel(title: "Version \(v.number)" + (v == current.latest ? " (latest)" : ""), second: v.added.formatted(date: .abbreviated, time: .shortened) + (v.remote == nil ? "" : " · On the server"), chevron: false) { EmptyView() }
                    }
                    .padding(.leading, 14).padding(.trailing, K7Space.s16)
                }
                .padding(.horizontal, K7Space.s16).padding(.top, 8)
            }
            .screenBackground()
            .navigationTitle(current.name).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
        }
        .preferredColorScheme(.dark)
    }
}
