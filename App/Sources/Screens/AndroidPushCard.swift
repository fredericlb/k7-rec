// Settings' "Send to Android" card: the phones found, the code to type once, then one button that sends the library.
import SwiftUI

struct AndroidPushCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var push = model.androidPush
        SettingsCard("Send to Android", note: "Opens the Android app's Receive screen, keep it open. The phone shows a code once; after that, one button sends the songs and takes.") {
            if let device = push.paired {
                SettingRow("Phone") { Value(device.name) }
                Separator()
                ActionRow(title: "Send library", busy: push.busy, enabled: !push.busy) { Task { await push.send() } }
                Separator()
                ActionRow(title: "Forget this phone", busy: false, enabled: !push.busy) { push.forget() }
            } else {
                ForEach(push.found) { phone in
                    ActionRow(title: "Pair with \(phone.name)", busy: push.busy, enabled: !push.busy && push.code.filter(\.isNumber).count == 6) {
                        Task { await push.pair(phone) }
                    }
                    Separator()
                }
                if push.found.isEmpty {
                    SettingRow("Phones found") { Value("none yet") }
                    Separator()
                }
                FieldRow(label: "Code", text: $push.code, placeholder: "6 digits", keyboard: .numberPad)
                Separator()
                FieldRow(label: "Address", text: $push.address, placeholder: "host:port, if none is found", keyboard: .URL)
                Separator()
                ActionRow(title: "Pair by address", busy: push.busy, enabled: !push.busy && !push.address.isEmpty) { Task { await push.pairTyped() } }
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
    }
}
