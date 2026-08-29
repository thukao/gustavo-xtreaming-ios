import Foundation

struct M3UService {
    func load(urlString: String) async throws -> [MediaItem] {
        guard let url = URL(string: urlString) else { throw AppError.invalidURL }
        var request = URLRequest(url: url)
        request.setValue(AppConfig.userAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode), let text = String(data: data, encoding: .utf8) else { throw AppError.network("Não foi possível carregar a lista M3U.") }
        return parse(text)
    }

    func parse(_ text: String) -> [MediaItem] {
        let lines = text.components(separatedBy: .newlines)
        var items: [MediaItem] = []
        var pendingName = "Canal"
        var pendingLogo: String?
        var pendingGroup: String?
        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.hasPrefix("#EXTINF") {
                pendingName = line.components(separatedBy: ",").last?.trimmingCharacters(in: .whitespaces) ?? "Canal"
                pendingLogo = attribute("tvg-logo", in: line)
                pendingGroup = attribute("group-title", in: line)
            } else if line.hasPrefix("http://") || line.hasPrefix("https://") {
                let id = String(items.count + 1)
                items.append(MediaItem(id: id, name: pendingName, image: pendingLogo, categoryID: pendingGroup, streamID: nil, seriesID: nil, containerExtension: nil, kind: .live, streamURL: line, description: nil, rating: nil, year: nil, duration: nil))
            }
        }
        return items
    }

    private func attribute(_ key: String, in line: String) -> String? {
        guard let range = line.range(of: "\(key)=\"") else { return nil }
        let rest = line[range.upperBound...]
        guard let end = rest.firstIndex(of: "\"") else { return nil }
        return String(rest[..<end])
    }
}
