// Settings' "Send to a screen" card: each paired Android phone or Apple TV with its send button, and pairing another.
import SwiftUI

struct AndroidPushCard: View {
    @Environment(AppModel.self) private var model
    /// The pairing rows are open beside paired devices; with none paired they always show.
    @State private var adding = false

    var body: some View {
        @Bindable var push = model.androidPush
        SettingsCard("Send to Android or Apple TV", note: "Open Receive in K7 REC on the other screen and keep it open. It shows a code once; after that, one button sends your library.") {
            ForEach(push.paired, id: \.fingerprint) { device in
                SettingRow("Paired") { Value(device.name) }
                Separator()
                ActionRow(title: "Send library", busy: push.busy, enabled: !push.busy) { Task { await push.send(to: device) } }
                Separator()
                ActionRow(title: "Forget \(device.name)", busy: false, enabled: !push.busy) { push.forget(device) }
                Separator()
            }
            if push.paired.isEmpty || adding {
                pairing(push)
            } else {
                ActionRow(title: "Add another device", busy: false, enabled: !push.busy) { adding = true }
            }
            if !push.status.isEmpty {
                Text(push.status).font(.footnote).foregroundStyle(k7.textSecondary)
                    .padding(.horizontal, K7Space.s20).padding(.vertical, 12).frame(maxWidth: .infinity, alignment: .leading)
            }
            if let failure = push.failure {
                Text(failure).font(.footnote).foregroundStyle(k7.statusError)
                    .padding(.horizontal, K7Space.s20).padding(.bottom, 12).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .onAppear { push.startBrowsing() }
        .onDisappear { push.stopBrowsing() }
        .onChange(of: push.paired.count) { adding = false }
    }

    @ViewBuilder private func pairing(_ push: AndroidPush) -> some View {
        @Bindable var push = push
        let found = push.found.filter { phone in !push.paired.contains { $0.service == phone.name } }
        ForEach(found) { phone in
            ActionRow(title: "Pair with \(phone.name)", busy: push.busy, enabled: !push.busy && push.code.filter(\.isNumber).count == 6) {
                Task { await push.pair(phone) }
            }
            Separator()
        }
        if found.isEmpty {
            SettingRow("Devices found") { Value("none yet") }
            Separator()
        }
        FieldRow(label: "Code", text: $push.code, placeholder: "6 digits", keyboard: .numberPad)
        Separator()
        FieldRow(label: "Address", text: $push.address, placeholder: "host:port, if none is found", keyboard: .URL)
        Separator()
        ActionRow(title: "Pair by address", busy: push.busy, enabled: !push.busy && !push.address.isEmpty) { Task { await push.pairTyped() } }
    }
}
