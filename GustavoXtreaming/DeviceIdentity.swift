import Foundation
import CryptoKit

final class DeviceIdentity {
    static let shared = DeviceIdentity()
    private let key = "gx.ios.installation.id"

    var installationID: String {
        if let existing = UserDefaults.standard.string(forKey: key) { return existing }
        let value = UUID().uuidString.lowercased()
        UserDefaults.standard.set(value, forKey: key)
        return value
    }

    /// iOS does not expose the hardware MAC address. This creates a stable,
    /// app-specific address that can be registered in the same panel workflow.
    var virtualMAC: String {
        let digest = SHA256.hash(data: Data(installationID.utf8))
        let bytes = Array(digest.prefix(6))
        let normalized = [UInt8(0x02)] + Array(bytes.dropFirst()) // locally administered unicast
        return normalized.map { String(format: "%02X", $0) }.joined(separator: ":")
    }
}
