import Foundation

struct PortalProfile: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var type: PortalType
    var serverURL: String
    var username: String = ""
    var password: String = ""
    var playlistURL: String = ""
    var macAddress: String = ""

    var normalizedBaseURL: String {
        var value = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while value.hasSuffix("/") { value.removeLast() }
        return value
    }
}

struct MediaCategory: Codable, Identifiable, Hashable {
    let id: String
    let name: String
}

struct MediaItem: Codable, Identifiable, Hashable {
    enum Kind: String, Codable { case live, movie, series, episode, catchup }
    let id: String
    var name: String
    var image: String?
    var categoryID: String?
    var streamID: Int?
    var seriesID: Int?
    var containerExtension: String?
    var kind: Kind
    var streamURL: String?
    var description: String?
    var rating: String?
    var year: String?
    var duration: String?
}

struct SeriesDetails: Codable, Hashable {
    struct Season: Codable, Identifiable, Hashable {
        let id: Int
        var name: String
        var episodes: [MediaItem]
    }
    var title: String
    var plot: String?
    var cover: String?
    var seasons: [Season]
}

struct EPGEntry: Codable, Identifiable, Hashable {
    var id: String { "\(start)-\(title)" }
    var title: String
    var description: String
    var start: Date
    var end: Date
    var hasArchive: Bool = false
}

struct ActivationPayload: Codable, Hashable {
    var active: Bool
    var message: String
    var profiles: [PortalProfile]
}
