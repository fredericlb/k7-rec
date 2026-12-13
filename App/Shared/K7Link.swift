// The `k7rec://` addresses the widgets and the share extension open the app with.
import Foundation

enum K7Link: Equatable {
    case record
    case song(String)

    var url: URL {
        var parts = URLComponents()
        parts.scheme = "k7rec"
        switch self {
        case .record: parts.host = "record"
        case .song(let id): (parts.host, parts.path) = ("song", "/" + id)
        }
        return parts.url!
    }

    init?(_ url: URL) {
        guard url.scheme == "k7rec", let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        switch parts.host {
        case "record": self = .record
        case "song" where parts.path.count > 1: self = .song(String(parts.path.dropFirst()))
        default: return nil
        }
    }
}
