// Productions: audio files the user adds by hand or from another app's share sheet, each with a name and its versions; docs/app.md.
import Foundation
import Observation
import UniformTypeIdentifiers

struct ProductionVersion: Identifiable, Hashable {
    let number: Int
    var added: Date
    var audioURL: URL
    var id: Int { number }
}

struct Production: Identifiable, Hashable {
    let id: String
    var name: String
    /// Oldest first, numbered from 1; never empty.
    var versions: [ProductionVersion]
    var latest: ProductionVersion { versions[versions.count - 1] }
    /// When the latest version came.
    var added: Date { latest.added }
}

/// The Productions folder: audio files `<id>-<n>.<ext>` and an `<id>.json` (name and the versions' numbers, dates and
/// files), so a rename never rewrites audio and a new version never touches an older one.
@MainActor @Observable
final class ProductionLibrary {
    private(set) var productions: [Production] = []
    @ObservationIgnored private let folder: URL?

    private struct VersionSide: Codable { var number: Int; var added: Double; var file: String }
    /// `file` and `added` alone are a production made before versions existed: version 1.
    private struct Sidecar: Codable {
        var name: String
        var versions: [VersionSide]?
        var added: Double?
        var file: String?
        var all: [VersionSide] { versions ?? [VersionSide(number: 1, added: added ?? 0, file: file ?? "")] }
    }

    /// A nil folder is a library that cannot add: the previews and the tests that do not touch files.
    init(folder: URL? = nil) { self.folder = folder; refresh() }

    /// Reads the folder again, newest first; a version whose audio is gone is left out, and a production with none too.
    func refresh() {
        guard let folder, let items = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { productions = []; return }
        productions = items.filter { $0.pathExtension == "json" }.compactMap { json in
            guard let data = try? Data(contentsOf: json), let side = try? JSONDecoder().decode(Sidecar.self, from: data) else { return nil }
            let versions = side.all.sorted { $0.number < $1.number }.compactMap { v -> ProductionVersion? in
                let audio = folder.appendingPathComponent(v.file)
                guard FileManager.default.fileExists(atPath: audio.path) else { return nil }
                return ProductionVersion(number: v.number, added: Date(timeIntervalSince1970: v.added), audioURL: audio)
            }
            guard !versions.isEmpty else { return nil }
            return Production(id: json.deletingPathExtension().lastPathComponent, name: side.name, versions: versions)
        }
        .sorted { ($0.added, $0.id) > ($1.added, $1.id) }
    }

    /// Copies each audio file in as a production of its own, named for its file; says why when one could not be added.
    @discardableResult
    func add(_ urls: [URL]) -> String? {
        var failures: [String] = []
        for url in urls {
            do {
                let id = UUID().uuidString
                let file = try copyIn(url, as: id + "-1")
                try write(Sidecar(name: url.deletingPathExtension().lastPathComponent, versions: [VersionSide(number: 1, added: Date().timeIntervalSince1970, file: file)]), id: id)
            } catch { failures.append(message(error, url)) }
        }
        refresh()
        return failures.isEmpty ? nil : failures.joined(separator: "\n")
    }

    /// Adds `url` as the next version of `production`; the older versions stay.
    @discardableResult
    func addVersion(_ url: URL, to production: Production) -> String? {
        do {
            let number = (production.versions.map(\.number).max() ?? 0) + 1
            let file = try copyIn(url, as: "\(production.id)-\(number)")
            let versions = production.versions.map { VersionSide(number: $0.number, added: $0.added.timeIntervalSince1970, file: $0.audioURL.lastPathComponent) }
            try write(Sidecar(name: production.name, versions: versions + [VersionSide(number: number, added: Date().timeIntervalSince1970, file: file)]), id: production.id)
        } catch { return message(error, url) }
        refresh()
        return nil
    }

    /// Gives a production another name; a blank one keeps the old.
    @discardableResult
    func rename(_ production: Production, to name: String) -> String? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != production.name else { return nil }
        let versions = production.versions.map { VersionSide(number: $0.number, added: $0.added.timeIntervalSince1970, file: $0.audioURL.lastPathComponent) }
        do { try write(Sidecar(name: name, versions: versions), id: production.id) } catch {
            return "The name could not be saved: \(error.localizedDescription)"
        }
        refresh()
        return nil
    }

    /// Removes the production and every version of it.
    func delete(_ production: Production) {
        guard let folder else { return }
        for v in production.versions { try? FileManager.default.removeItem(at: v.audioURL) }
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(production.id + ".json"))
        refresh()
    }

    private func message(_ error: Error, _ url: URL) -> String {
        (error as? ProductionError)?.text(url) ?? "\(url.lastPathComponent) could not be added: \(error.localizedDescription)"
    }

    private enum ProductionError: Error {
        case notAudio, noFolder
        func text(_ url: URL) -> String { self == .notAudio ? "\(url.lastPathComponent) is not an audio file." : "The Productions folder is not available." }
    }

    /// Copies an audio file into the folder under `stem` and its own extension; returns the file's name.
    private func copyIn(_ url: URL, as stem: String) throws -> String {
        guard let folder else { throw ProductionError.noFolder }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard UTType(filenameExtension: url.pathExtension)?.conforms(to: .audio) == true else { throw ProductionError.notAudio }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = stem + "." + url.pathExtension.lowercased()
        try FileManager.default.copyItem(at: url, to: folder.appendingPathComponent(file))
        return file
    }

    private func write(_ side: Sidecar, id: String) throws {
        guard let folder else { return }
        try JSONEncoder().encode(side).write(to: folder.appendingPathComponent(id + ".json"), options: .atomic)
    }
}
