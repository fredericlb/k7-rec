// One production's page: play it, its address, every version, and the actions the list used to hide in a menu.
import SwiftUI
import UniformTypeIdentifiers

struct ProductionScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var metrics: Metrics { Metrics(sizeClass) }
    let productionID: String
    @State private var picking = false
    @State private var renaming = false
    @State private var newName = ""
    @State private var deleting = false
    @State private var copied = false

    private var production: Production? { model.productions.productions.first { $0.id == productionID } }

    var body: some View {
        Group {
            if let production { page(production) } else { Color.clear }
        }
        .screenBackground()
        .k7Header(production?.name ?? "Production", subtitle: production.map { ProductionsScreen.second($0, syncing: model.productionsSyncing) } ?? "")
        .fileImporter(isPresented: $picking, allowedContentTypes: [.audio], allowsMultipleSelection: false) { result in
            if case .success(let urls) = result, let url = urls.first, let production { Task { await model.addProductionVersion(url, to: production) } }
        }
        .alert("Rename", isPresented: $renaming) {
            TextField("Name", text: $newName)
            Button("Cancel", role: .cancel) {}
            Button("Save") { if let p = production, let failure = model.productions.rename(p, to: newName) { model.notice = failure } }
        }
        .confirmationDialog("Delete this production and all its versions?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { delete() }
        }
    }

    private func page(_ production: Production) -> some View {
        let link = production.published ? production.latest.remote.flatMap { model.server.listenURL(ofRemote: $0) } : nil
        return ScrollView {
            VStack(alignment: .leading, spacing: K7Space.s16) {
                if let link { address(link) }
                actions(production)
                Text("Versions").font(.headline).padding(.horizontal, 4)
                CardRows(items: Array(production.versions.reversed()), separatorInset: 68) { v in version(v, of: production) }
            }
            .padding(.horizontal, metrics.margin).padding(.top, 8)
        }
    }

    private func address(_ link: URL) -> some View {
        HStack(spacing: 10) {
            Link(destination: link) {
                Text(link.absoluteString).font(.system(size: 15)).foregroundStyle(k7.accentIcon).lineLimit(2).truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button { UIPasteboard.general.string = link.absoluteString; copied = true } label: {
                Image(systemName: copied ? "checkmark" : "doc.on.doc").frame(width: K7Size.touch, height: K7Size.touch).contentShape(Rectangle())
            }
            .buttonStyle(.plain).foregroundStyle(k7.accentIcon)
            .accessibilityLabel("Copy link")
        }
        .padding(.leading, K7Space.s16).padding(.trailing, 4)
        .card()
    }

    private func actions(_ production: Production) -> some View {
        VStack(spacing: 0) {
            action("Add a version", "plus.circle") { picking = true }
            if production.published {
                separator
                action("Stop publishing", "icloud.slash") { Task { await model.setPublished(false, for: production) } }
            } else if model.server.connected {
                separator
                action("Publish to the server", "icloud.and.arrow.up") { Task { await model.setPublished(true, for: production) } }
            }
            separator
            action("Rename", "pencil") { newName = production.name; renaming = true }
            separator
            action("Delete", "trash", destructive: true) { deleting = true }
        }
        .card()
    }

    private var separator: some View { Rectangle().fill(k7.separator).frame(height: 1).padding(.leading, 52) }

    private func action(_ title: String, _ symbol: String, destructive: Bool = false, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: K7Space.s12) {
                Image(systemName: symbol).frame(width: 24)
                Text(title)
                Spacer()
            }
            .foregroundStyle(destructive ? Color.red : k7.accentIcon)
            .padding(.horizontal, K7Space.s16).frame(minHeight: K7Size.rowList).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func version(_ v: ProductionVersion, of production: Production) -> some View {
        let id = ProductionsScreen.playID(production.id, v)
        let playing = model.player.loadedID == id && model.player.isPlaying
        return HStack(spacing: 10) {
            Button { model.togglePlay(id: id, url: v.audioURL) } label: {
                Image(systemName: playing ? "pause.fill" : "play.fill")
                    .font(.system(size: 18)).foregroundStyle(k7.accentIcon)
                    .frame(width: K7Size.touch, height: K7Size.touch)
                    .background(k7.accentTile, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(playing ? "Pause version \(v.number)" : "Play version \(v.number)")
            RowLabel(title: "Version \(v.number)" + (v == production.latest ? " (latest)" : ""), second: v.added.formatted(date: .abbreviated, time: .shortened) + (v.remote == nil ? "" : " · On the server"), chevron: false) { EmptyView() }
        }
        .padding(.leading, 14).padding(.trailing, K7Space.s16)
    }

    private func delete() {
        guard let production else { return }
        if let loaded = model.player.loadedID, loaded.hasPrefix("production-" + production.id) { model.player.unload() }
        model.productions.delete(production)
        dismiss()
    }
}
