import Foundation
import Security

/// Logins live only in the iPhone's Keychain, on this device.
enum Keychain {
    private static var base: [String: Any] { [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "CamposTV", kSecAttrAccount as String: "logins"] }

    static func read() -> [Login] {
        var q = base
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return [] }
        return (try? JSONDecoder().decode([Login].self, from: d)) ?? []
    }

    static func write(_ logins: [Login]) {
        SecItemDelete(base as CFDictionary)
        guard !logins.isEmpty, let d = try? JSONEncoder().encode(logins) else { return }
        var q = base
        q[kSecValueData as String] = d
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(q as CFDictionary, nil)
    }
}

/// The library and your own lists, one pair of files per login.
enum Files {
    static let folder: URL = {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("CamposTV", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()

    static func url(_ kind: String, _ login: Login) -> URL {
        var h: UInt64 = 0xcbf29ce484222325 // a steady short name, so no username ends up in a file name
        for b in login.id.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return folder.appendingPathComponent("\(kind)-\(String(h, radix: 16)).json")
    }

    static func read<T: Decodable>(_ type: T.Type, _ url: URL) -> T? {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    static func write<T: Encodable>(_ value: T, _ url: URL, backup: Bool = true) {
        guard let d = try? JSONEncoder().encode(value) else { return }
        try? d.write(to: url, options: .atomic)
        if !backup {
            var u = url, v = URLResourceValues()
            v.isExcludedFromBackup = true
            try? u.setResourceValues(v)
        }
    }

    static func remove(_ login: Login) {
        for k in ["catalog", "saved", "holidays"] { try? FileManager.default.removeItem(at: url(k, login)) }
    }
}
