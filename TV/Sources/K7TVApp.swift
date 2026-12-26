// The Apple TV app: the songs received from the iPhone, and the Receive screen that lets it send them.
import RehearsalReceive
import SwiftUI

@main
struct K7TVApp: App {
    @State private var model = TVModel()
    @State private var tab = TVDebug.receive ? 1 : 0

    var body: some Scene {
        WindowGroup {
            TabView(selection: $tab) {
                Tab("Songs", systemImage: "music.note.list", value: 0) { TVSongsScreen() }
                Tab("Receive", systemImage: "iphone.and.arrow.forward", value: 1) { TVReceiveScreen() }
            }
            .environment(model)
            .tint(Color(red: 1, green: 122 / 255, blue: 26 / 255))
        }
    }
}

/// Debug launch arguments, since a simulator has no remote to drive.
enum TVDebug {
    #if DEBUG
    static let receive = UserDefaults.standard.bool(forKey: "TVReceive")
    static let play = UserDefaults.standard.bool(forKey: "TVPlayFirst")
    #else
    static let receive = false
    static let play = false
    #endif
}
