// The widget extension: the rec button and the songs of a tag (docs/app.md, "Widgets").
import SwiftUI
import WidgetKit

@main
struct K7Widgets: WidgetBundle {
    var body: some Widget {
        RecordWidget()
        SongsWidget()
    }
}

/// The app's "rec" tokens the widgets need.
enum Ink {
    static let ground = Color(red: 0.059, green: 0.027, blue: 0.012)
    static let accent = Color(red: 1, green: 0.478, blue: 0.102)
    static let accentSoft = Color(red: 1, green: 0.851, blue: 0.69)
    static let text = Color(red: 0.984, green: 0.961, blue: 0.937)
    static let textSecondary = Color(red: 0.788, green: 0.733, blue: 0.682)
    static let record = Color(red: 1, green: 0.271, blue: 0.227)
}
