import Foundation

struct XtreamService {
    let profile: PortalProfile
    init(profile: PortalProfile) { self.profile = profile }

    func categories(kind: MediaItem.Kind) async throws -> [MediaCategory] {
        let action: String
        switch kind {
        case .live: action = "get_live_categories"
        case .movie: action = "get_vod_categories"
        case .series: action = "get_series_categories"
        default: return []
        }
        let data = try await api(action: action)
        let rows = (try JSONSerialization.jsonObject(with: data) as? [[String: Any]]) ?? []
        return rows.compactMap { row in
            guard let id = string(row["category_id"]), let name = string(row["category_name"]) else { return nil }
            return MediaCategory(id: id, name: name)
        }
    }

    func items(kind: MediaItem.Kind, categoryID: String? = nil) async throws -> [MediaItem] {
        let action: String
        switch kind {
        case .live: action = "get_live_streams"
        case .movie: action = "get_vod_streams"
        case .series: action = "get_series"
        default: return []
        }
        var extra: [URLQueryItem] = []
        if let categoryID, !categoryID.isEmpty { extra.append(URLQueryItem(name: "category_id", value: categoryID)) }
        let data = try await api(action: action, extra: extra)
        let rows = (try JSONSerialization.jsonObject(with: data) as? [[String: Any]]) ?? []
        return rows.compactMap { row in
            let name = string(row["name"]) ?? "Sem título"
            let image = string(row["stream_icon"] ?? row["cover"])
            let category = string(row["category_id"])
            let streamId = int(row["stream_id"])
            let seriesId = int(row["series_id"])
            let ext = string(row["container_extension"])
            let itemID = String(seriesId ?? streamId ?? Int.random(in: 1...Int.max))
            var item = MediaItem(id: itemID, name: name, image: image, categoryID: category, streamID: streamId, seriesID: seriesId, containerExtension: ext, kind: kind, streamURL: nil, description: string(row["plot"]), rating: string(row["rating"]), year: string(row["releaseDate"] ?? row["year"]), duration: string(row["duration"]))
            if kind != .series { item.streamURL = streamURL(for: item) }
            return item
        }
    }

    func seriesDetails(id: Int) async throws -> SeriesDetails {
        let data = try await api(action: "get_series_info", extra: [URLQueryItem(name: "series_id", value: String(id))])
        let root = (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        let info = root["info"] as? [String: Any] ?? [:]
        let episodesRaw = root["episodes"] as? [String: Any] ?? [:]
        var seasons: [SeriesDetails.Season] = []
        for (seasonKey, value) in episodesRaw {
            guard let episodeRows = value as? [[String: Any]] else { continue }
            let seasonNumber = Int(seasonKey) ?? int(episodeRows.first?["season"]) ?? 0
            let episodes = episodeRows.compactMap { row -> MediaItem? in
                guard let eid = int(row["id"]) else { return nil }
                let ext = string(row["container_extension"]) ?? "mp4"
                let title = string(row["title"]) ?? "Episódio \(eid)"
                return MediaItem(id: String(eid), name: title, image: string((row["info"] as? [String: Any])?["movie_image"]), categoryID: nil, streamID: eid, seriesID: id, containerExtension: ext, kind: .episode, streamURL: seriesStreamURL(episodeID: eid, ext: ext), description: string((row["info"] as? [String: Any])?["plot"]), rating: string((row["info"] as? [String: Any])?["rating"]), year: nil, duration: string((row["info"] as? [String: Any])?["duration"]))
            }
            seasons.append(.init(id: seasonNumber, name: "Temporada \(seasonNumber)", episodes: episodes))
        }
        seasons.sort { $0.id < $1.id }
        return SeriesDetails(title: string(info["name"]) ?? "Série", plot: string(info["plot"]), cover: string(info["cover"]), seasons: seasons)
    }

    func epg(streamID: Int, limit: Int = 12) async throws -> [EPGEntry] {
        let data = try await api(action: "get_short_epg", extra: [
            URLQueryItem(name: "stream_id", value: String(streamID)),
            URLQueryItem(name: "limit", value: String(limit))
        ])
        let root = (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        let listings = root["epg_listings"] as? [[String: Any]] ?? []
        return listings.compactMap { row in
            guard let start = parseDate(string(row["start"])), let end = parseDate(string(row["end"])) else { return nil }
            let title = decodeBase64(string(row["title"]) ?? "")
            let desc = decodeBase64(string(row["description"]) ?? "")
            return EPGEntry(title: title, description: desc, start: start, end: end, hasArchive: (int(row["has_archive"]) ?? 0) == 1)
        }
    }

    func streamURL(for item: MediaItem) -> String? {
        guard let sid = item.streamID else { return item.streamURL }
        let base = profile.normalizedBaseURL
        switch item.kind {
        case .live:
            return "\(base)/live/\(profile.username)/\(profile.password)/\(sid).m3u8"
        case .movie:
            let ext = item.containerExtension ?? "mp4"
            return "\(base)/movie/\(profile.username)/\(profile.password)/\(sid).\(ext)"
        case .episode:
            return seriesStreamURL(episodeID: sid, ext: item.containerExtension ?? "mp4")
        default:
            return item.streamURL
        }
    }

    func catchupURL(streamID: Int, start: Date, durationMinutes: Int) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd:HH-mm"
        let value = formatter.string(from: start)
        return "\(profile.normalizedBaseURL)/timeshift/\(profile.username)/\(profile.password)/\(durationMinutes)/\(value)/\(streamID).ts"
    }

    private func seriesStreamURL(episodeID: Int, ext: String) -> String {
        "\(profile.normalizedBaseURL)/series/\(profile.username)/\(profile.password)/\(episodeID).\(ext)"
    }

    private func api(action: String, extra: [URLQueryItem] = []) async throws -> Data {
        guard var components = URLComponents(string: "\(profile.normalizedBaseURL)/player_api.php") else { throw AppError.invalidURL }
        components.queryItems = [
            URLQueryItem(name: "username", value: profile.username),
            URLQueryItem(name: "password", value: profile.password),
            URLQueryItem(name: "action", value: action)
        ] + extra
        guard let url = components.url else { throw AppError.invalidURL }
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.setValue(AppConfig.userAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else { throw AppError.network("Servidor Xtream indisponível.") }
        return data
    }

    private func string(_ value: Any?) -> String? {
        if let s = value as? String { return s }
        if let n = value as? NSNumber { return n.stringValue }
        return nil
    }
    private func int(_ value: Any?) -> Int? {
        if let i = value as? Int { return i }
        if let n = value as? NSNumber { return n.intValue }
        if let s = value as? String { return Int(s) }
        return nil
    }
    private func decodeBase64(_ value: String) -> String {
        guard let data = Data(base64Encoded: value), let decoded = String(data: data, encoding: .utf8) else { return value }
        return decoded
    }
    private func parseDate(_ value: String?) -> Date? {
        guard let value else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for format in ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ssZ"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: value) { return date }
        }
        return nil
    }
}
