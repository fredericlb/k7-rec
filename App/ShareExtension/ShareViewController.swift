// Share extension: copies the shared audio file into the App Group inbox and opens K7 REC, which asks what it is (docs/app.md).
import UIKit
import UniformTypeIdentifiers

final class ShareViewController: UIViewController {
    private let group = "group.rocks.k7.rec"

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        Task { await run() }
    }

    private func run() async {
        let providers = (extensionContext?.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
        var kept = 0
        for provider in providers {
            guard let url = await load(provider), copy(url) else { continue }
            kept += 1
        }
        if kept == 0 { await fail("K7 REC takes audio files only.") } else { open(); extensionContext?.completeRequest(returningItems: nil) }
    }

    /// The audio file of an attachment: its own audio type (the share sheet) or a Finder file URL that turns out to be audio.
    private func load(_ provider: NSItemProvider) async -> URL? {
        let types = provider.registeredTypeIdentifiers.compactMap { UTType($0) }
        if let audio = types.first(where: { $0.conforms(to: .audio) }) {
            return await withCheckedContinuation { cont in
                provider.loadFileRepresentation(forTypeIdentifier: audio.identifier) { url, _ in
                    // The system deletes `url` when this returns, so the copy is made here.
                    cont.resume(returning: url.flatMap { self.hold($0) })
                }
            }
        }
        guard provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) else { return nil }
        return await withCheckedContinuation { cont in
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier) { item, _ in
                guard let url = (item as? URL) ?? (item as? Data).flatMap({ URL(dataRepresentation: $0, relativeTo: nil) }),
                      (try? url.resourceValues(forKeys: [.contentTypeKey]).contentType)?.conforms(to: .audio) == true else { return cont.resume(returning: nil) }
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                cont.resume(returning: self.hold(url))
            }
        }
    }

    private func hold(_ url: URL) -> URL? {
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let held = temp.appendingPathComponent(url.lastPathComponent)
        do { try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true); try FileManager.default.copyItem(at: url, to: held) } catch { return nil }
        return held
    }

    private func copy(_ url: URL) -> Bool {
        guard let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else { return false }
        let folder = root.appendingPathComponent("Inbox/\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: url, to: folder.appendingPathComponent(url.lastPathComponent))
            return true
        } catch { return false }
    }

    /// An extension has no UIApplication; the responder chain reaches the host's, which opens the app's own URL.
    private func open() {
        guard let url = URL(string: "k7rec://shared") else { return }
        var responder: UIResponder? = self
        while let current = responder {
            if let application = current as? UIApplication { application.open(url); return }
            responder = current.next
        }
    }

    private func fail(_ message: String) async {
        let alert = UIAlertController(title: "K7 REC", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in self.extensionContext?.cancelRequest(withError: CocoaError(.userCancelled)) })
        present(alert, animated: true)
    }
}
