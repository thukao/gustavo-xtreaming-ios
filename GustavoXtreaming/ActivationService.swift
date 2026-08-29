import Foundation

actor ActivationService {
    static let shared = ActivationService()

    func activate() async throws -> ActivationPayload {
        var request = URLRequest(url: AppConfig.activationURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.setValue(AppConfig.userAgent, forHTTPHeaderField: "User-Agent")

        let mac = DeviceIdentity.shared.virtualMAC
        let device = DeviceIdentity.shared.installationID
        let fields: [String: String] = [
            "mac_address": mac,
            "device_id": device,
            "app_device_id": device,
            "app_name": AppConfig.appName,
            "platform": "ios"
        ]
        request.httpBody = fields
            .map { key, value in "\(escape(key))=\(escape(value))" }
            .joined(separator: "&")
            .data(using: .utf8)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw AppError.network("Falha de ativação no servidor.")
        }
        return try parseFlexibleActivation(data: data)
    }

    private func parseFlexibleActivation(data: Data) throws -> ActivationPayload {
        guard let raw = try JSONSerialization.jsonObject(with: data) as? Any else {
            throw AppError.invalidData("Resposta de ativação inválida.")
        }

        var dictionaries: [[String: Any]] = []
        var root: [String: Any] = [:]
        if let dict = raw as? [String: Any] {
            root = dict
            if let list = dict["profiles"] as? [[String: Any]] { dictionaries = list }
            else if let list = dict["servers"] as? [[String: Any]] { dictionaries = list }
            else if let list = dict["data"] as? [[String: Any]] { dictionaries = list }
            else { dictionaries = [dict] }
        } else if let list = raw as? [[String: Any]] {
            dictionaries = list
        }

        let explicitStatus = boolValue(root["active"] ?? root["activated"] ?? root["status"])
        let message = stringValue(root["message"] ?? root["msg"]) ?? ""
        let profiles = dictionaries.compactMap(profile(from:))
        let deniedByText = message.lowercased().contains("not activated") || message.lowercased().contains("não ativ") || message.lowercased().contains("blocked") || message.lowercased().contains("bloque")
        let active = explicitStatus ?? (!profiles.isEmpty && !deniedByText)
        return ActivationPayload(active: active, message: message, profiles: profiles)
    }

    private func profile(from dict: [String: Any]) -> PortalProfile? {
        let server = stringValue(dict["server_url"] ?? dict["server"] ?? dict["dns"] ?? dict["url"] ?? dict["portal"]) ?? ""
        let playlist = stringValue(dict["playlist_url"] ?? dict["playlist"] ?? dict["m3u_url"]) ?? ""
        let username = stringValue(dict["username"] ?? dict["user"] ?? dict["xui_username"]) ?? ""
        let password = stringValue(dict["password"] ?? dict["pass"] ?? dict["xui_password"]) ?? ""
        let mac = stringValue(dict["mac_address"] ?? dict["mac"]) ?? DeviceIdentity.shared.virtualMAC
        let name = stringValue(dict["name"] ?? dict["app_name"] ?? dict["title"]) ?? "Minha lista"
        let rawType = (stringValue(dict["portal_type"] ?? dict["type"]) ?? "").lowercased()

        let type: PortalType
        if rawType.contains("stalker") || rawType.contains("mag") { type = .stalker }
        else if rawType.contains("m3u") || (!playlist.isEmpty && server.isEmpty) { type = .m3u }
        else { type = .xtream }

        if server.isEmpty && playlist.isEmpty { return nil }
        return PortalProfile(name: name, type: type, serverURL: server, username: username, password: password, playlistURL: playlist, macAddress: mac)
    }

    private func stringValue(_ any: Any?) -> String? {
        if let string = any as? String { return string }
        if let number = any as? NSNumber { return number.stringValue }
        return nil
    }

    private func boolValue(_ any: Any?) -> Bool? {
        if let bool = any as? Bool { return bool }
        if let number = any as? NSNumber { return number.boolValue }
        if let text = any as? String {
            switch text.lowercased() {
            case "1", "true", "active", "activated", "success", "ok": return true
            case "0", "false", "inactive", "blocked", "disabled", "error": return false
            default: return nil
            }
        }
        return nil
    }

    private func escape(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? value
    }
}

enum AppError: LocalizedError {
    case network(String)
    case invalidData(String)
    case invalidURL

    var errorDescription: String? {
        switch self {
        case .network(let message), .invalidData(let message): return message
        case .invalidURL: return "Endereço do servidor inválido."
        }
    }
}
