import Foundation

actor StalkerService {
    let profile: PortalProfile
    private var token = ""

    init(profile: PortalProfile) { self.profile = profile }

    func handshake() async throws {
        let root = try await request(path: portalPath("?action=handshake&type=stb&token=&JsHttpRequest=1-xml"), authorized: false)
        if let js = root["js"] as? [String: Any], let value = js["token"] as? String { token = value }
        if token.isEmpty, let value = root["token"] as? String { token = value }
        if token.isEmpty { throw AppError.invalidData("Portal Stalker não retornou token.") }
        _ = try? await request(path: portalPath("?type=stb&action=get_profile&JsHttpRequest=1-xml"), authorized: true)
    }

    func liveGenres() async throws -> [MediaCategory] {
        try await ensureHandshake()
        let root = try await request(path: portalPath("?type=itv&action=get_genres&JsHttpRequest=1-xml"), authorized: true)
        return extractArray(root).compactMap { row in
            let id = string(row["id"] ?? row["alias"])
            let name = string(row["title"] ?? row["name"])
            guard let id, let name else { return nil }
            return MediaCategory(id: id, name: name)
        }
    }


    func categories(kind: MediaItem.Kind) async throws -> [MediaCategory] {
        try await ensureHandshake()
        if kind == .live { return try await liveGenres() }
        let type = kind == .series ? "series" : "vod"
        let root = try await request(path: portalPath("?type=\(type)&action=get_categories&JsHttpRequest=1-xml"), authorized: true)
        return extractArray(root).compactMap { row in
            let id = string(row["id"] ?? row["alias"] ?? row["category_id"])
            let name = string(row["title"] ?? row["name"] ?? row["category_name"])
            guard let id, let name else { return nil }
            return MediaCategory(id: id, name: name)
        }
    }

    func items(kind: MediaItem.Kind, categoryID: String? = nil) async throws -> [MediaItem] {
        try await ensureHandshake()
        if kind == .live {
            let all = try await liveChannels()
            guard let categoryID else { return all }
            return all.filter { $0.categoryID == categoryID }
        }
        let type = kind == .series ? "series" : "vod"
        var query = "?type=\(type)&action=get_ordered_list&movie_id=0&season_id=0&episode_id=0&row=0&fav=0&sortby=added&hd=0&not_ended=0&JsHttpRequest=1-xml"
        if let categoryID, !categoryID.isEmpty {
            let encoded = categoryID.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? categoryID
            query += "&category=\(encoded)"
        }
        let root = try await request(path: portalPath(query), authorized: true)
        return extractArray(root).compactMap { row in
            let rawID = int(row["id"] ?? row["movie_id"] ?? row["series_id"]) ?? abs((string(row["name"]) ?? UUID().uuidString).hashValue)
            let command = string(row["cmd"] ?? row["command"])
            return MediaItem(
                id: String(rawID),
                name: string(row["name"] ?? row["title"]) ?? "Sem título",
                image: string(row["screenshot_uri"] ?? row["cover"] ?? row["logo"]),
                categoryID: string(row["category_id"] ?? row["category"]),
                streamID: rawID,
                seriesID: kind == .series ? rawID : nil,
                containerExtension: nil,
                kind: kind,
                streamURL: command,
                description: string(row["description"] ?? row["plot"]),
                rating: string(row["rating_imdb"] ?? row["rating"]),
                year: string(row["year"]),
                duration: string(row["time"] ?? row["duration"])
            )
        }
    }

    func playableURL(command: String, mediaType: String = "itv") async throws -> String {
        try await ensureHandshake()
        let encoded = command.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? command
        let query: String
        if mediaType == "vod" || mediaType == "series" {
            query = "?type=vod&action=create_link&cmd=\(encoded)&forced_storage=0&disable_ad=0&download=0&force_ch_link_check=0&JsHttpRequest=1-xml"
        } else {
            query = "?type=itv&action=create_link&cmd=\(encoded)&series=&forced_storage=0&disable_ad=0&download=0&force_ch_link_check=0&JsHttpRequest=1-xml"
        }
        let root = try await request(path: portalPath(query), authorized: true)
        if let js = root["js"] as? [String: Any], let cmd = js["cmd"] as? String { return cleanCommand(cmd) }
        if let cmd = root["cmd"] as? String { return cleanCommand(cmd) }
        throw AppError.invalidData("Portal Stalker não retornou o link do conteúdo.")
    }

    func liveChannels() async throws -> [MediaItem] {
        try await ensureHandshake()
        let root = try await request(path: portalPath("?type=itv&action=get_all_channels&force_ch_link_check=&JsHttpRequest=1-xml"), authorized: true)
        return extractArray(root).compactMap { row in
            guard let id = int(row["id"]) else { return nil }
            return MediaItem(id: String(id), name: string(row["name"]) ?? "Canal", image: string(row["logo"]), categoryID: string(row["tv_genre_id"]), streamID: id, seriesID: nil, containerExtension: nil, kind: .live, streamURL: string(row["cmd"]), description: nil, rating: nil, year: nil, duration: nil)
        }
    }


    private func ensureHandshake() async throws { if token.isEmpty { try await handshake() } }

    private func request(path: String, authorized: Bool) async throws -> [String: Any] {
        guard let url = URL(string: profile.normalizedBaseURL + path) else { throw AppError.invalidURL }
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.setValue(AppConfig.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("mac=\(profile.macAddress.isEmpty ? DeviceIdentity.shared.virtualMAC : profile.macAddress); stb_lang=en; timezone=America/Sao_Paulo", forHTTPHeaderField: "Cookie")
        request.setValue("Model: MAG250; Link: WiFi", forHTTPHeaderField: "X-User-Agent")
        if authorized { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else { throw AppError.network("Portal Stalker indisponível.") }
        return (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }

    private func portalPath(_ query: String) -> String {
        if profile.normalizedBaseURL.lowercased().contains("stalker_portal") { return "/server/load.php\(query)" }
        return "/portal.php\(query)"
    }

    private func extractArray(_ root: [String: Any]) -> [[String: Any]] {
        if let js = root["js"] as? [[String: Any]] { return js }
        if let js = root["js"] as? [String: Any] {
            if let data = js["data"] as? [[String: Any]] { return data }
            if let data = js["items"] as? [[String: Any]] { return data }
        }
        if let data = root["data"] as? [[String: Any]] { return data }
        return []
    }
    private func string(_ value: Any?) -> String? { if let s = value as? String { return s }; if let n = value as? NSNumber { return n.stringValue }; return nil }
    private func int(_ value: Any?) -> Int? { if let i = value as? Int { return i }; if let n = value as? NSNumber { return n.intValue }; if let s = value as? String { return Int(s) }; return nil }
    private func cleanCommand(_ command: String) -> String {
        var value = command.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("ffmpeg ") { value = String(value.dropFirst(7)) }
        if value.hasPrefix("auto ") { value = String(value.dropFirst(5)) }
        return value
    }
}
