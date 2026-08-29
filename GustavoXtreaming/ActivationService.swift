import Foundation

actor ActivationService {
    static let shared = ActivationService()

    private let alphabet = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ1234567890")

    func activate() async throws -> ActivationPayload {
        var request = URLRequest(url: AppConfig.activationURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 25
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.setValue(AppConfig.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")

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

        request.httpBody = try JSONSerialization.data(
            withJSONObject: ["data": encodeLikeAndroid(innerJSON)],
            options: []
        )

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
        let jsonObject = try JSONSerialization.jsonObject(with: data)
        guard let raw = jsonObject as? [String: Any] else {
            throw AppError.invalidData("Resposta de ativação inválida.")
        }

        let root = decodeRoot(raw)

        let mac = firstString(in: root, keys: ["mac_address", "mac", "macAddress"])
        let deviceKey = firstString(in: root, keys: ["device_key", "deviceKey", "key"])
        DeviceIdentity.shared.saveServerIdentity(mac: mac, deviceKey: deviceKey)

        var message = firstString(in: root, keys: ["message", "msg", "description", "error"]) ?? ""

        // O backend VU normalmente devolve as listas em `result`, mas algumas
        // versões usam profiles/servers/playlists/data e outras serializam a lista
        // como texto JSON. Normalizamos todos esses formatos.
        var candidates: [[String: Any]] = []
        for key in ["urls", "result", "profiles", "servers", "playlists", "playlist", "items", "data"] {
            if let value = root[key] {
                candidates.append(contentsOf: dictionaries(from: value))
            }
        }

        // Alguns backends devolvem uma única lista diretamente no objeto raiz.
        if looksLikeProfile(root) {
            candidates.append(root)
        }

        // Também procura um nível aninhado comum, sem transformar metadados em perfil.
        for key in ["response", "payload", "app_info", "appInfo", "user", "account"] {
            if let nested = root[key] {
                for dict in dictionaries(from: nested) {
                    if looksLikeProfile(dict) { candidates.append(dict) }
                    for innerKey in ["urls", "result", "profiles", "servers", "playlists", "data"] {
                        if let innerValue = dict[innerKey] {
                            candidates.append(contentsOf: dictionaries(from: innerValue))
                        }
                    }
                }
            }
        }

        var profiles: [PortalProfile] = []
        var seen = Set<String>()
        for dict in candidates {
            guard let profile = profile(from: dict, serverMAC: mac) else { continue }
            let signature = "\(profile.type.rawValue)|\(profile.serverURL)|\(profile.username)|\(profile.playlistURL)|\(profile.macAddress)"
            if seen.insert(signature).inserted {
                profiles.append(profile)
            }
        }

        // O PHP original usa `mac_registered` como o status real de liberação.
        // `success` (quando existe) significa apenas que a requisição foi processada.
        let macRegistered = firstBool(in: root, keys: ["mac_registered", "macRegistered"])
        let explicitSuccess = firstBool(in: root, keys: ["success", "active", "activated", "is_active", "enabled", "status"])
        let deniedByText = isDeniedMessage(message)

        let serverAccepted = explicitSuccess ?? true
        let active = (macRegistered ?? (serverAccepted && !profiles.isEmpty)) && !deniedByText

        if macRegistered == false && !deniedByText {
            if message.isEmpty {
                message = "Dispositivo encontrado, mas ainda não está liberado no painel ou não possui servidor configurado."
            }
        } else if serverAccepted && profiles.isEmpty && !deniedByText {
            if message.isEmpty {
                message = "Ativação reconhecida, mas o painel ainda não retornou nenhuma lista/servidor para este aparelho. Confira DNS, usuário e senha do cliente e tente novamente."
            } else {
                message += " — O painel não retornou nenhuma lista/servidor."
            }
        } else if active && message.isEmpty {
            message = "Ativação confirmada."
        }

        return ActivationPayload(active: active, message: message, profiles: profiles)
    }

    private func decodeRoot(_ raw: [String: Any]) -> [String: Any] {
        guard let value = raw["data"] else { return raw }

        if let dict = value as? [String: Any] { return dict }

        if let text = stringValue(value), !text.isEmpty {
            // 1) Protocolo ofuscado original do APK.
            if let decoded = decodeLikeAndroid(text), let dict = jsonDictionary(from: decoded) {
                return dict
            }
            // 2) Algumas versões devolvem JSON puro dentro de `data`.
            if let dict = jsonDictionary(from: text) {
                return dict
            }
            // 3) Compatibilidade com Base64 simples.
            let normalized = text.components(separatedBy: .whitespacesAndNewlines).joined()
            if let plain = Data(base64Encoded: normalized, options: [.ignoreUnknownCharacters]),
               let plainText = String(data: plain, encoding: .utf8),
               let dict = jsonDictionary(from: plainText) {
                return dict
            }
        }

        return raw
    }

    private func dictionaries(from value: Any) -> [[String: Any]] {
        if let dict = value as? [String: Any] { return [dict] }
        if let list = value as? [[String: Any]] { return list }
        if let list = value as? [Any] {
            return list.flatMap { dictionaries(from: $0) }
        }
        if let text = stringValue(value) {
            if let data = text.data(using: .utf8), let obj = try? JSONSerialization.jsonObject(with: data) {
                return dictionaries(from: obj)
            }
            if let decoded = Data(base64Encoded: text, options: [.ignoreUnknownCharacters]),
               let obj = try? JSONSerialization.jsonObject(with: decoded) {
                return dictionaries(from: obj)
            }
        }
        return []
    }

    private func jsonDictionary(from text: String) -> [String: Any]? {
        guard let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data),
              let dict = obj as? [String: Any] else { return nil }
        return dict
    }

    private func looksLikeProfile(_ dict: [String: Any]) -> Bool {
        let keys = Set(dict.keys.map { $0.lowercased() })
        return keys.contains("url") || keys.contains("server_url") || keys.contains("dns") ||
               keys.contains("portal") || keys.contains("playlist_url") || keys.contains("m3u_url") ||
               (keys.contains("username") && (keys.contains("password") || keys.contains("pass")))
    }

    private func profile(from dict: [String: Any], serverMAC: String?) -> PortalProfile? {
        let directURL = firstString(in: dict, keys: ["url", "server_url", "server", "dns", "host", "portal", "portal_url", "base_url"]) ?? ""
        let playlist = firstString(in: dict, keys: ["playlist_url", "playlist", "m3u_url", "m3u", "m3u8_url"]) ?? ""
        var username = firstString(in: dict, keys: ["username", "user", "xui_username", "login"]) ?? ""
        var password = firstString(in: dict, keys: ["password", "pass", "xui_password", "pwd"]) ?? ""
        var server = directURL
        let mac = firstString(in: dict, keys: ["mac_address", "mac", "macAddress"]) ?? serverMAC ?? DeviceIdentity.shared.virtualMAC
        let name = firstString(in: dict, keys: ["name", "app_name", "title", "label"]) ?? "Minha lista"
        let rawType = (firstString(in: dict, keys: ["portal_type", "type", "playlist_type", "kind"]) ?? "").lowercased()

        var type: PortalType
        if rawType.contains("portal") || rawType.contains("stalker") || rawType.contains("mag") {
            type = .stalker
        } else if rawType.contains("m3u") {
            type = .m3u
        } else {
            type = .xtream
        }

        // O protocolo original retorna Xtream como get.php completo, por exemplo
        // https://host/get.php?username=...&password=...&type=m3u_plus&output=ts
        if type == .xtream, let components = URLComponents(string: directURL) {
            let items = components.queryItems ?? []
            if username.isEmpty { username = items.first(where: { $0.name.lowercased() == "username" })?.value ?? "" }
            if password.isEmpty { password = items.first(where: { $0.name.lowercased() == "password" })?.value ?? "" }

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

        // Xtream precisa das credenciais. Se elas vierem separadas, aceita DNS puro;
        // se vierem em get.php, já foram extraídas acima.
        if type == .xtream && (username.isEmpty || password.isEmpty) {
            // Alguns painéis usam uma URL M3U inteira mesmo marcando type=xc.
            if directURL.lowercased().contains("/get.php?") {
                return nil
            }
        }

        return PortalProfile(
            name: name,
            type: type,
            serverURL: server,
            username: username,
            password: password,
            playlistURL: playlist,
            macAddress: mac
        )
    }

    private func firstString(in dict: [String: Any], keys: [String]) -> String? {
        for key in keys {
            if let value = dict[key], let text = stringValue(value), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return text.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        // Compatibilidade com diferença de maiúsculas/minúsculas.
        for (existingKey, value) in dict {
            if keys.contains(where: { $0.caseInsensitiveCompare(existingKey) == .orderedSame }),
               let text = stringValue(value), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return text.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return nil
    }

    private func firstBool(in dict: [String: Any], keys: [String]) -> Bool? {
        for key in keys {
            if let value = dict[key], let result = boolValue(value) { return result }
        }
        for (existingKey, value) in dict {
            if keys.contains(where: { $0.caseInsensitiveCompare(existingKey) == .orderedSame }),
               let result = boolValue(value) { return result }
        }
        return nil
    }

    private func isDeniedMessage(_ message: String) -> Bool {
        let text = message.lowercased()
        return text.contains("not activated") || text.contains("não ativ") || text.contains("nao ativ") ||
               text.contains("blocked") || text.contains("bloque") || text.contains("disabled") ||
               text.contains("expired") || text.contains("expirado")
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
            switch text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "1", "true", "active", "activated", "success", "ok", "enabled", "yes": return true
            case "0", "false", "inactive", "blocked", "disabled", "error", "no": return false
            default: return nil
            }
        }
        return nil
    }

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
        let normalized = cleanBase64.components(separatedBy: .whitespacesAndNewlines).joined()
        guard let decoded = Data(base64Encoded: normalized, options: [.ignoreUnknownCharacters]) else { return nil }
        return String(data: decoded, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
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
