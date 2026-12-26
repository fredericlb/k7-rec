// What the screens share: the received library and the listener an iPhone sends to.
// What a reader gets wrong: the library lives in Caches, the only room tvOS gives; a purge is undone by sending again.
import Foundation
import Network
import Observation
import RehearsalReceive
import RehearsalRemote
import Security
import UIKit

@Observable @MainActor
final class TVModel {
    private(set) var songs: [ReceivedSong] = []
    private(set) var code: String?
    private(set) var port: Int?
    private(set) var failure: String?

    @ObservationIgnored private let library = ReceiveLibrary(
        root: URL.cachesDirectory.appendingPathComponent("Library", isDirectory: true))
    @ObservationIgnored private var server: ReceiveServer?
    @ObservationIgnored private var pairing: RemotePairing?
    private static let portKey = "receive.port"

    init() { songs = library.songs() }

    private func reload() {
        songs = library.songs()
        code = pairing?.code
    }

    /// Listens while the Receive screen is shown, as the Android side does.
    func startReceiving() async {
        guard server == nil else { return }
        do {
            let identity = try RemoteIdentity.load()
            let pairing = RemotePairing(fingerprint: identity.fingerprint, vault: KeychainControllerVault())
            self.pairing = pairing
            let service = ReceiveService(library: library, pairing: pairing) { [weak self] in Task { @MainActor in self?.reload() } }
            let advert = NWListener.Service(
                name: UIDevice.current.name, type: "_k7rec._tcp",
                txtRecord: NWTXTRecord(["fp": identity.fingerprint.prefix(8).map { String(format: "%02x", $0) }.joined()]))
            // The port is kept between launches, so the iPhone's saved address stays good; a taken one is replaced.
            let saved = NWEndpoint.Port(rawValue: UInt16(clamping: UserDefaults.standard.integer(forKey: Self.portKey))) ?? .any
            var made = try ReceiveServer(service: service, parameters: Self.tls(identity), port: saved, bonjour: advert)
            let bound: Int
            do { bound = try await made.start() } catch {
                made.stop()
                made = try ReceiveServer(service: service, parameters: Self.tls(identity), bonjour: advert)
                bound = try await made.start()
            }
            server = made
            port = bound
            UserDefaults.standard.set(bound, forKey: Self.portKey)
            code = pairing.newCode()
            failure = nil
            UIApplication.shared.isIdleTimerDisabled = true
        } catch { failure = "The Apple TV cannot receive: \(error.localizedDescription)" }
    }

    func stopReceiving() {
        server?.stop()
        server = nil
        pairing?.closeCode()
        (pairing, code, port) = (nil, nil, nil)
        UIApplication.shared.isIdleTimerDisabled = false
    }

    func newCode() { code = pairing?.newCode() }

    private static func tls(_ identity: RemoteIdentity.Made) -> NWParameters {
        let tls = NWProtocolTLS.Options()
        sec_protocol_options_set_local_identity(tls.securityProtocolOptions, sec_identity_create(identity.identity)!)
        sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
        return NWParameters(tls: tls)
    }
}
