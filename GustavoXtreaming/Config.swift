import Foundation

enum AppConfig {
    static let appName = "GUSTAVO XTREAMING"
    static let activationBaseURL = URL(string: "https://mundofiaspo.com/VU/a/")!
    static let activationURL = URL(string: "https://mundofiaspo.com/VU/a/getappuserFzStore.php")!
    static let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148"
}

enum PortalType: String, Codable, CaseIterable, Identifiable {
    case xtream = "xtream"
    case m3u = "m3u"
    case stalker = "stalker"
    var id: String { rawValue }
}
