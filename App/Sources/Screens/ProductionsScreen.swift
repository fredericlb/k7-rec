// The Productions list: a row's play button plays its latest version, the rest of the row opens the production's page.
import SwiftUI
import UniformTypeIdentifiers

struct ProductionsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var metrics: Metrics { Metrics(sizeClass) }
    @State private var picking = false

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
            .navigationDestination(for: String.self) { ProductionScreen(productionID: $0) }
            .onAppear { model.productions.refresh(); Task { await model.syncProductions() } }
        }
    }

    private func row(_ production: Production) -> some View {
        let id = Self.playID(production.id, production.latest)
        let playing = model.player.loadedID == id && model.player.isPlaying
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
            NavigationLink(value: production.id) {
                RowLabel(title: production.name, second: Self.second(production, syncing: model.productionsSyncing)) { EmptyView() }
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 14).padding(.trailing, K7Space.s16)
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
