// Productions: audio files the user adds by hand or from another app's share sheet, each with a name and its versions; docs/app.md.
import Foundation
import Observation
import UniformTypeIdentifiers

struct ProductionVersion: Identifiable, Hashable {
    let number: Int
    var added: Date
    var audioURL: URL
    /// The file's name on the server once it is there, nil until then.
    var remote: String?
    var id: Int { number }
}

struct Production: Identifiable, Hashable {
    let id: String
    var name: String
    /// Oldest first, numbered from 1; never empty.
    var versions: [ProductionVersion]
    /// Published: its versions are kept on the user's file server.
    var published = false
    /// The versions the server does not hold yet.
    var pending: [ProductionVersion] { versions.filter { $0.remote == nil } }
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

    private struct VersionSide: Codable { var number: Int; var added: Double; var file: String; var remote: String? }
    /// `file` and `added` alone are a production made before versions existed: version 1.
    private struct Sidecar: Codable {
        var name: String
        var versions: [VersionSide]?
        var published: Bool?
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
                return ProductionVersion(number: v.number, added: Date(timeIntervalSince1970: v.added), audioURL: audio, remote: v.remote)
            }
            guard !versions.isEmpty else { return nil }
            return Production(id: json.deletingPathExtension().lastPathComponent, name: side.name, versions: versions, published: side.published ?? false)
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
            try write(Sidecar(name: production.name, versions: Self.sides(production) + [VersionSide(number: number, added: Date().timeIntervalSince1970, file: file)], published: production.published), id: production.id)
        } catch { return message(error, url) }
        refresh()
        return nil
    }

    /// Gives a production another name; a blank one keeps the old.
    @discardableResult
    func rename(_ production: Production, to name: String) -> String? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != production.name else { return nil }
        do { try write(Sidecar(name: name, versions: Self.sides(production), published: production.published), id: production.id) } catch {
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

    private static func sides(_ p: Production) -> [VersionSide] {
        p.versions.map { VersionSide(number: $0.number, added: $0.added.timeIntervalSince1970, file: $0.audioURL.lastPathComponent, remote: $0.remote) }
    }

    /// Publishes a production, or stops keeping it on the server (what is already there stays).
    @discardableResult
    func setPublished(_ published: Bool, for production: Production) -> String? {
        guard production.published != published else { return nil }
        do { try write(Sidecar(name: production.name, versions: Self.sides(production), published: published), id: production.id) } catch {
            return "The status could not be saved: \(error.localizedDescription)"
        }
        refresh()
        return nil
    }

    /// Notes that version `number` is on the server under `remote`.
    func markUploaded(_ number: Int, of production: Production, as remote: String) {
        guard let current = productions.first(where: { $0.id == production.id }) else { return }
        var sides = Self.sides(current)
        guard let i = sides.firstIndex(where: { $0.number == number }) else { return }
        sides[i].remote = remote
        try? write(Sidecar(name: current.name, versions: sides, published: current.published), id: current.id)
        refresh()
    }

    /// The server's name for a version: "Name v2.ext", the name made safe for a path; another production already holding
    /// that name on the server gets the first characters of its id, so two never overwrite each other.
    func remoteName(of version: ProductionVersion, in production: Production) -> String {
        let bad = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters)
        let safe = production.name.components(separatedBy: bad).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        let base = safe.isEmpty ? "Production" : safe
        let ext = version.audioURL.pathExtension
        let plain = "\(base) v\(version.number).\(ext)"
        let taken = productions.contains { $0.id != production.id && $0.versions.contains { $0.remote == plain } }
        return taken ? "\(base) (\(production.id.prefix(4))) v\(version.number).\(ext)" : plain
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
