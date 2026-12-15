import Foundation

/// The complete, deliberately small mirandro:// command surface. Parsing is
/// strict: unknown hosts/paths, fragments, credentials, extra query items, and
/// malformed package names never become commands.
enum MirandroURLCommand: Equatable, Sendable {
    case start
    case stop
    case screenshot
    case toggleRecording
    case open(package: String)

    init?(url: URL) {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == "mirandro",
              components.user == nil,
              components.password == nil,
              components.port == nil,
              components.fragment == nil,
              let host = components.host else {
            return nil
        }

        switch (host, components.path) {
        case ("start", ""):
            guard components.query == nil else { return nil }
            self = .start
        case ("stop", ""):
            guard components.query == nil else { return nil }
            self = .stop
        case ("screenshot", ""):
            guard components.query == nil else { return nil }
            self = .screenshot
        case ("record", "/toggle"):
            guard components.query == nil else { return nil }
            self = .toggleRecording
        case ("open", ""):
            guard let query = components.percentEncodedQuery,
                  !query.isEmpty,
                  query.split(separator: "&", omittingEmptySubsequences: false).count == 1,
                  let items = components.queryItems,
                  items.count == 1,
                  items[0].name == "package",
                  let package = items[0].value,
                  Self.isValidPackageName(package) else {
                return nil
            }
            self = .open(package: package)
        default:
            return nil
        }
    }

    var displayURL: String {
        switch self {
        case .start: return "mirandro://start"
        case .stop: return "mirandro://stop"
        case .screenshot: return "mirandro://screenshot"
        case .toggleRecording: return "mirandro://record/toggle"
        case .open(let package): return "mirandro://open?package=\(package)"
        }
    }

    private static func isValidPackageName(_ package: String) -> Bool {
        let pattern = #"^[A-Za-z_][A-Za-z0-9_]*(?:\.[A-Za-z_][A-Za-z0-9_]*)+$"#
        guard let range = package.range(of: pattern, options: .regularExpression) else { return false }
        return range == package.startIndex..<package.endIndex
    }
}
