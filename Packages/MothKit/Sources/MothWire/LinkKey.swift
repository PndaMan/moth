import Foundation
import Security

/// The key that lets a recorded app and Moth recognise each other.
///
/// Moth makes it once and puts it in a Keychain group that only apps signed by the same team can open. An app on a
/// phone without Moth, or one signed by someone else, finds nothing here and stays silent.
public enum LinkKey {
    /// Without the team's prefix. Goes in the app's `keychain-access-groups` as `$(AppIdentifierPrefix)` + this.
    public static let group = "com.pndaman.moth.shared"
    static let service = "com.pndaman.moth.link"
    static let size = 32

    /// The key, or nil if there's none this app may see.
    public static func read() -> Data? {
        // No group named: the search covers every group the app is entitled to.
        var item: CFTypeRef?
        let status = SecItemCopyMatching([
            kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne, kSecUseDataProtectionKeychain: true,
        ] as CFDictionary, &item)
        guard status == errSecSuccess, let key = item as? Data, key.count == size else { return nil }
        return key
    }

    /// Moth's side: the key, made now if it isn't there yet. `prefix` is the team's, with its dot.
    public static func readOrMake(prefix: String) -> Data? {
        if let key = read() { return key }
        guard !prefix.isEmpty else { return nil }
        var bytes = [UInt8](repeating: 0, count: size)
        guard SecRandomCopyBytes(kSecRandomDefault, size, &bytes) == errSecSuccess else { return nil }
        let status = SecItemAdd([
            kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: "link",
            kSecAttrAccessGroup: prefix + group, kSecValueData: Data(bytes),
            // Never leaves this phone, not even in a backup.
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly, kSecUseDataProtectionKeychain: true,
        ] as CFDictionary, nil)
        return status == errSecSuccess ? Data(bytes) : read()
    }
}
