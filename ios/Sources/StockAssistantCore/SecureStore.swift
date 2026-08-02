import Foundation
import CryptoKit
import Security

public enum SecureStoreError: LocalizedError {
    case keychain(OSStatus)
    case invalidData
    public var errorDescription: String? { "无法读取本机加密数据" }
}

/// Encrypted-at-rest local storage. Tokens belong in Keychain; this store is for the user's portfolio preferences only.
public actor LocalPortfolioStore {
    private let fileURL: URL
    private let keyAccount = "portfolio-encryption-key"
    private let keyService = "com.stockassistant.local"

    public init(fileName: String = "portfolio.enc") throws {
        let directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appending(path: "StockAssistant", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        self.fileURL = directory.appending(path: fileName)
    }

    public func save(_ portfolio: Portfolio) throws {
        let plain = try JSONEncoder().encode(portfolio)
        let sealed = try AES.GCM.seal(plain, using: try encryptionKey()).combined
        guard let sealed else { throw SecureStoreError.invalidData }
        try sealed.write(to: fileURL, options: .atomic)
    }

    public func load() throws -> Portfolio {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return Portfolio() }
        let data = try Data(contentsOf: fileURL)
        let sealed = try AES.GCM.SealedBox(combined: data)
        let plain = try AES.GCM.open(sealed, using: try encryptionKey())
        return try JSONDecoder().decode(Portfolio.self, from: plain)
    }

    public func deleteAll() throws {
        try? FileManager.default.removeItem(at: fileURL)
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: keyService, kSecAttrAccount as String: keyAccount]
        SecItemDelete(query as CFDictionary)
    }

    private func encryptionKey() throws -> SymmetricKey {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: keyService, kSecAttrAccount as String: keyAccount, kSecReturnData as String: true]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecSuccess, let data = result as? Data { return SymmetricKey(data: data) }
        guard status == errSecItemNotFound else { throw SecureStoreError.keychain(status) }
        let data = Data((0..<32).map { _ in UInt8.random(in: 0...255) })
        let add: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: keyService, kSecAttrAccount as String: keyAccount, kSecValueData as String: data, kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        let addStatus = SecItemAdd(add as CFDictionary, nil)
        guard addStatus == errSecSuccess else { throw SecureStoreError.keychain(addStatus) }
        return SymmetricKey(data: data)
    }
}
