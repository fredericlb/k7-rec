// Productions: audio files the user adds by hand or from another app's share sheet, each with a name; docs/app.md.
import Foundation
import Observation
import UniformTypeIdentifiers

struct Production: Identifiable, Hashable {
    let id: String
    var name: String
    var added: Date
    var audioURL: URL
}

/// The Productions folder: an audio file `<id>.<ext>` and its `<id>.json` (name, date, file), so a rename never rewrites audio.
@MainActor @Observable
final class ProductionLibrary {
    private(set) var productions: [Production] = []
    @ObservationIgnored private let folder: URL?

    private struct Sidecar: Codable { var name: String; var added: Double; var file: String }

    /// A nil folder is a library that cannot add: the previews and the tests that do not touch files.
    init(folder: URL? = nil) { self.folder = folder; refresh() }

    /// Reads the folder again, newest first; a record whose audio is gone is left out.
    func refresh() {
        guard let folder, let items = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { productions = []; return }
        productions = items.filter { $0.pathExtension == "json" }.compactMap { json in
            guard let data = try? Data(contentsOf: json), let side = try? JSONDecoder().decode(Sidecar.self, from: data) else { return nil }
            let audio = folder.appendingPathComponent(side.file)
            guard FileManager.default.fileExists(atPath: audio.path) else { return nil }
            return Production(id: json.deletingPathExtension().lastPathComponent, name: side.name, added: Date(timeIntervalSince1970: side.added), audioURL: audio)
        }
        .sorted { ($0.added, $0.id) > ($1.added, $1.id) }
    }

    /// Copies each audio file in, named for its file; says why when one could not be added.
    @discardableResult
    func add(_ urls: [URL]) -> String? {
        guard let folder else { return "The Productions folder is not available." }
        var failures: [String] = []
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard UTType(filenameExtension: url.pathExtension)?.conforms(to: .audio) == true else { failures.append("\(url.lastPathComponent) is not an audio file."); continue }
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let id = UUID().uuidString, file = id + "." + url.pathExtension.lowercased()
                try FileManager.default.copyItem(at: url, to: folder.appendingPathComponent(file))
                let name = url.deletingPathExtension().lastPathComponent
                try write(Sidecar(name: name, added: Date().timeIntervalSince1970, file: file), id: id)
            } catch { failures.append("\(url.lastPathComponent) could not be added: \(error.localizedDescription)") }
        }
        refresh()
        return failures.isEmpty ? nil : failures.joined(separator: "\n")
    }

    /// Gives a production another name; a blank one keeps the old.
    @discardableResult
    func rename(_ production: Production, to name: String) -> String? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != production.name else { return nil }
        do { try write(Sidecar(name: name, added: production.added.timeIntervalSince1970, file: production.audioURL.lastPathComponent), id: production.id) } catch {
            return "The name could not be saved: \(error.localizedDescription)"
        }
        refresh()
        return nil
    }

    func delete(_ production: Production) {
        guard let folder else { return }
        try? FileManager.default.removeItem(at: production.audioURL)
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(production.id + ".json"))
        refresh()
    }

    private func write(_ side: Sidecar, id: String) throws {
        guard let folder else { return }
        try JSONEncoder().encode(side).write(to: folder.appendingPathComponent(id + ".json"), options: .atomic)
    }
}
