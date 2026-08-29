import Foundation
import CryptoKit

final class DeviceIdentity {
    static let shared = DeviceIdentity()

    private let installationKey = "gx.ios.installation.id"
    private let serverMACKey = "gx.ios.server.mac"
    private let deviceKeyKey = "gx.ios.server.device_key"

    var installationID: String {
        if let existing = UserDefaults.standard.string(forKey: installationKey), !existing.isEmpty {
            return existing
        }
        let value = UUID().uuidString.lowercased()
        UserDefaults.standard.set(value, forKey: installationKey)
        return value
    }

    /// Reproduz o formato que o APK envia: Base64(Android ID).
    /// Como o iOS não expõe Android ID/MAC, criamos um ID estável de 16 hexadecimais
    /// a partir da instalação e então aplicamos Base64, igual ao aplicativo Android.
    var backendDeviceID: String {
        let digest = SHA256.hash(data: Data(installationID.utf8))
        let androidLikeID = digest.prefix(8).map { String(format: "%02x", $0) }.joined()
        return Data(androidLikeID.utf8).base64EncodedString()
    }

    var serverMAC: String? {
        let value = UserDefaults.standard.string(forKey: serverMACKey)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (value?.isEmpty == false) ? value : nil
    }

    var deviceKey: String? {
        UserDefaults.standard.string(forKey: deviceKeyKey)
    }

    var displayCode: String {
        serverMAC ?? "Obtendo código…"
    }

    func saveServerIdentity(mac: String?, deviceKey: String?) {
        if let mac = mac?.trimmingCharacters(in: .whitespacesAndNewlines), !mac.isEmpty {
            UserDefaults.standard.set(mac, forKey: serverMACKey)
        }
        if let deviceKey = deviceKey?.trimmingCharacters(in: .whitespacesAndNewlines), !deviceKey.isEmpty {
            UserDefaults.standard.set(deviceKey, forKey: deviceKeyKey)
        }
    }

    // Mantido apenas como fallback interno para compatibilidade com perfis Stalker.
    var virtualMAC: String {
        if let serverMAC { return serverMAC }
        let digest = SHA256.hash(data: Data(installationID.utf8))
        let bytes = Array(digest.prefix(6))
        let normalized = [UInt8(0x02)] + Array(bytes.dropFirst())
        return normalized.map { String(format: "%02X", $0) }.joined(separator: ":")
    }
}
