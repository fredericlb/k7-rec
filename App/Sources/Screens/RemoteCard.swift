// Settings' "Remote control" card: a switch, the code to type on the phone, the phones paired, the way to reach this K7.
import Darwin
import SwiftUI

/// The IPv4 addresses of this device on Wi-Fi or Ethernet, for a phone that cannot find it by name.
enum LocalAddresses {
    static func ipv4() -> [String] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return [] }
        defer { freeifaddrs(head) }
        var out: [String] = []
        for p in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let flags = Int32(p.pointee.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0, p.pointee.ifa_addr?.pointee.sa_family == UInt8(AF_INET) else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(p.pointee.ifa_addr, socklen_t(p.pointee.ifa_addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                out.append(String(cString: host))
            }
        }
        return out
    }
}

struct RemoteCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let remote = model.remote { card(remote) }
    }

    private func card(_ remote: RemoteServer) -> some View {
        SettingsCard("Remote control", note: "A phone you pair can start, pause and stop a take here. The recording stays on this device. Keep K7 REC open and this screen on while you use it.") {
            SettingRow("Let a phone record") {
                Toggle("Let a phone record", isOn: Binding(get: { remote.enabled }, set: { remote.setEnabled($0) })).labelsHidden()
            }
            if remote.enabled {
                // The code and the phones change without a view of their own noticing, so the card reads them again each second.
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    VStack(spacing: 0) {
                        Separator()
                        if let code = remote.code {
                            SettingRow("Code") { Text(code).font(.system(size: 24, weight: .bold, design: .monospaced)).foregroundStyle(k7.accentSoft) }
                        } else {
                            SettingRow("Code") { Value("none open") }
                        }
                        Separator()
                        ActionRow(title: "New code", busy: false, enabled: true) { remote.newCode() }
                        Separator()
                        SettingRow("Address") { Value(address(remote)) }
                        ForEach(remote.controllers) { c in
                            Separator()
                            SettingRow(c.name) {
                                Button("Remove") { remote.revoke(c.id) }.buttonStyle(.borderless).foregroundStyle(k7.accentSoft)
                                    .accessibilityLabel("Remove \(c.name)")
                            }
                        }
                    }
                }
            }
            if let failure = remote.failure {
                Text(failure).font(.footnote).foregroundStyle(k7.statusError)
                    .padding(.horizontal, K7Space.s20).padding(.vertical, 12).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func address(_ remote: RemoteServer) -> String {
        guard let port = remote.port else { return "starting" }
        return (LocalAddresses.ipv4().first ?? "no network") + ":\(port)"
    }
}
