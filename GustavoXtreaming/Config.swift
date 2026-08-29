import Foundation

enum AppConfig {
    static let appName = "GUSTAVO XTREAMING"
    static let activationBaseURL = URL(string: "https://mundofiaspo.com/VU/a/")!
    static let activationURL = URL(string: "https://mundofiaspo.com/VU/a/getappuserFzStore.php")!

    // O APK original usa exatamente este User-Agent na chamada ao painel.
    static let userAgent = "smart-tv"
    static let backendAppType = "tv"
    static let backendVersion = "1.0"
}

enum PortalType: String, Codable, CaseIterable, Identifiable {
    case xtream = "xtream"
    case m3u = "m3u"
    case stalker = "stalker"
    var id: String { rawValue }
}
