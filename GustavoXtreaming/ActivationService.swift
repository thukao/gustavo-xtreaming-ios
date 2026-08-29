import Foundation

actor ActivationService {
    static let shared = ActivationService()

    private let alphabet = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ1234567890")

    func activate() async throws -> ActivationPayload {
        var request = URLRequest(url: AppConfig.activationURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.setValue(AppConfig.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        // Mesmo payload usado pelo APK Android.
        let inner: [String: Any] = [
            "app_device_id": DeviceIdentity.shared.backendDeviceID,
            "app_type": AppConfig.backendAppType,
            "version": AppConfig.backendVersion,
            "is_paid": false
        ]

        let innerData = try JSONSerialization.data(withJSONObject: inner, options: [])
        guard let innerJSON = String(data: innerData, encoding: .utf8) else {
            throw AppError.invalidData("Não foi possível preparar a identificação do aparelho.")
        }

        let encoded = encodeLikeAndroid(innerJSON)
        request.httpBody = try JSONSerialization.data(withJSONObject: ["data": encoded], options: [])

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw AppError.network("Resposta inválida do servidor.")
        }
        guard (200...299).contains(http.statusCode) else {
            throw AppError.network("Falha de ativação no servidor (HTTP \(http.statusCode)).")
        }

        return try parseServerResponse(data: data)
    }

    private func parseServerResponse(data: Data) throws -> ActivationPayload {
        guard let raw = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AppError.invalidData("Resposta de ativação inválida.")
        }

        var root = raw

        // O APK recebe {"data":"..."} e chama Security.getDecodedString().
        if let encrypted = stringValue(raw["data"]), !encrypted.isEmpty,
           let decoded = decodeLikeAndroid(encrypted),
           let decodedData = decoded.data(using: .utf8),
           let decodedObject = try? JSONSerialization.jsonObject(with: decodedData) as? [String: Any] {
            root = decodedObject
        }

        let mac = stringValue(root["mac_address"] ?? root["mac"])
        let deviceKey = stringValue(root["device_key"])
        DeviceIdentity.shared.saveServerIdentity(mac: mac, deviceKey: deviceKey)

        let message = stringValue(root["message"] ?? root["msg"] ?? root["description"]) ?? ""

        var dictionaries: [[String: Any]] = []
        if let result = root["result"] as? [[String: Any]] { dictionaries = result }
        else if let profiles = root["profiles"] as? [[String: Any]] { dictionaries = profiles }
        else if let servers = root["servers"] as? [[String: Any]] { dictionaries = servers }
        else if let list = root["data"] as? [[String: Any]] { dictionaries = list }

        let profiles = dictionaries.compactMap { profile(from: $0, serverMAC: mac) }
        let explicitSuccess = boolValue(root["success"] ?? root["active"] ?? root["activated"] ?? root["status"])
        let deniedByText = message.lowercased().contains("not activated") ||
            message.lowercased().contains("não ativ") ||
            message.lowercased().contains("blocked") ||
            message.lowercased().contains("bloque")

        // No APK o aparelho pode existir e receber MAC mesmo sem lista ativa.
        // Consideramos liberado apenas quando o painel devolve pelo menos uma lista/servidor.
        let active = (explicitSuccess ?? true) && !profiles.isEmpty && !deniedByText

        return ActivationPayload(active: active, message: message, profiles: profiles)
    }

    /// Replica Security.getStringData() do APK.
    /// Base64(JSON) + chave aleatória inserida + 2 caracteres finais que codificam
    /// posição e tamanho da chave.
    private func encodeLikeAndroid(_ json: String) -> String {
        let base64 = Data(json.utf8).base64EncodedString()
        guard !base64.isEmpty else { return base64 }

        let keyLength = Int.random(in: 0..<20)
        let randomPosition = Int.random(in: 0..<base64.count)
        let position = min(randomPosition, 42)
        let key = String((0..<keyLength).map { _ in alphabet.randomElement()! })

        let split = base64.index(base64.startIndex, offsetBy: position)
        let mixed = String(base64[..<split]) + key + String(base64[split...])
        return mixed + String(alphabet[position]) + String(alphabet[keyLength])
    }

    /// Replica Security.getDecodedString() do APK.
    private func decodeLikeAndroid(_ value: String) -> String? {
        guard value.count >= 2 else { return nil }

        let chars = Array(value)
        guard let position = alphabet.firstIndex(of: chars[chars.count - 2]),
              let keyLength = alphabet.firstIndex(of: chars[chars.count - 1]) else {
            return nil
        }

        let payload = String(chars.dropLast(2))
        guard position <= payload.count, position + keyLength <= payload.count else { return nil }

        let start = payload.index(payload.startIndex, offsetBy: position)
        let end = payload.index(start, offsetBy: keyLength)
        let cleanBase64 = String(payload[..<start]) + String(payload[end...])

        // Android Base64.DEFAULT tolera quebras de linha/espaços.
        let normalized = cleanBase64.components(separatedBy: .whitespacesAndNewlines).joined()
        guard let decoded = Data(base64Encoded: normalized, options: [.ignoreUnknownCharacters]) else { return nil }
        return String(data: decoded, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func profile(from dict: [String: Any], serverMAC: String?) -> PortalProfile? {
        let directURL = stringValue(dict["url"] ?? dict["server_url"] ?? dict["server"] ?? dict["dns"] ?? dict["portal"]) ?? ""
        let playlist = stringValue(dict["playlist_url"] ?? dict["playlist"] ?? dict["m3u_url"]) ?? ""
        var username = stringValue(dict["username"] ?? dict["user"] ?? dict["xui_username"]) ?? ""
        var password = stringValue(dict["password"] ?? dict["pass"] ?? dict["xui_password"]) ?? ""
        var server = directURL
        let mac = stringValue(dict["mac_address"] ?? dict["mac"]) ?? serverMAC ?? DeviceIdentity.shared.virtualMAC
        let name = stringValue(dict["name"] ?? dict["app_name"] ?? dict["title"]) ?? "Minha lista"
        let rawType = (stringValue(dict["portal_type"] ?? dict["type"] ?? dict["playlist_type"]) ?? "").lowercased()

        var type: PortalType
        if rawType.contains("portal") || rawType.contains("stalker") || rawType.contains("mag") {
            type = .stalker
        } else if rawType.contains("m3u") {
            type = .m3u
        } else {
            type = .xtream
        }

        // O painel do APK pode devolver Xtream como URL get.php completa.
        if type == .xtream, let components = URLComponents(string: directURL) {
            let items = components.queryItems ?? []
            if username.isEmpty { username = items.first(where: { $0.name == "username" })?.value ?? "" }
            if password.isEmpty { password = items.first(where: { $0.name == "password" })?.value ?? "" }

            if !username.isEmpty, !password.isEmpty, let scheme = components.scheme, let host = components.host {
                var base = "\(scheme)://\(host)"
                if let port = components.port { base += ":\(port)" }
                server = base
            }
        }

        if type == .m3u {
            let m3u = playlist.isEmpty ? directURL : playlist
            guard !m3u.isEmpty else { return nil }
            return PortalProfile(name: name, type: .m3u, serverURL: "", username: "", password: "", playlistURL: m3u, macAddress: mac)
        }

        guard !server.isEmpty else { return nil }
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
