import Foundation
import CryptoKit
import Security

enum BoltVaultError: Error {
    case invalidLocation, invalidEnvelope, sizeLimit, keyMissing, invalidKeyMetadata, keychain(OSStatus)
}

enum BoltVaultScope: Sendable {
    case memorySnapshot
    case chatSession(UUID)

    fileprivate var context: String {
        switch self {
        case .memorySnapshot: "memory.snapshot.v1"
        case .chatSession(let id): "chat.session.v1."+id.uuidString.lowercased()
        }
    }

    fileprivate var account: String {
        switch self {
        case .memorySnapshot: "memory.v1"
        case .chatSession: "chat.v1"
        }
    }
}

enum BoltVaultEnvelope {
    // Envelope v1 = exactly this header followed by CryptoKit combined format (nonce, ciphertext, tag).
    private static let header = Data("BoltVault|1|".utf8)
    private static let overhead = 12+16
    private static let maxPayload = 16*1024*1024
    static var maxFileBytes: Int { header.count+overhead+maxPayload }

    private static func aad(_ scope: BoltVaultScope) -> Data {
        var result=header
        result.append(contentsOf: "com.nickel.boltreframe/vault/".utf8)
        result.append(contentsOf: scope.context.utf8)
        return result
    }

    static func seal(_ plain: Data, key: SymmetricKey, scope: BoltVaultScope) throws -> Data {
        guard plain.count<=maxPayload else { throw BoltVaultError.sizeLimit }
        guard key.bitCount==256 else { throw BoltVaultError.invalidKeyMetadata }
        let box=try AES.GCM.seal(plain,using:key,authenticating:aad(scope))
        guard let combined=box.combined else { throw BoltVaultError.invalidEnvelope }
        var result=header
        result.append(combined)
        return result
    }
    static func validateStructure(_ data: Data) throws {
        guard data.count<=maxFileBytes else { throw BoltVaultError.sizeLimit }
        guard data.count>=header.count+overhead,data.starts(with:header) else { throw BoltVaultError.invalidEnvelope }
    }
    static func open(_ data: Data, key: SymmetricKey, scope: BoltVaultScope) throws -> Data {
        try validateStructure(data)
        guard key.bitCount==256 else { throw BoltVaultError.invalidKeyMetadata }
        let box=try AES.GCM.SealedBox(combined:Data(data.dropFirst(header.count)))
        return try AES.GCM.open(box,using:key,authenticating:aad(scope))
    }
}

protocol BoltVaultKeySource: Sendable {
    func existingKey(for scope: BoltVaultScope) throws -> SymmetricKey?
    func createKeyIfAbsent(for scope: BoltVaultScope) throws -> SymmetricKey
}

struct BoltVaultKeychain: BoltVaultKeySource {
    private func query(_ scope: BoltVaultScope) -> [String:Any] {
        [
            kSecClass as String:kSecClassGenericPassword,
            kSecAttrService as String:"com.nickel.boltreframe.encrypted.vault.v1",
            kSecAttrAccount as String:scope.account,
            kSecAttrSynchronizable as String:false,
            kSecUseDataProtectionKeychain as String:true
        ]
    }
    func existingKey(for scope: BoltVaultScope) throws -> SymmetricKey? {
        var q=query(scope)
        q[kSecReturnAttributes as String]=true
        q[kSecReturnData as String]=true
        q[kSecMatchLimit as String]=kSecMatchLimitOne
        var item:CFTypeRef?
        let status=SecItemCopyMatching(q as CFDictionary,&item)
        if status==errSecItemNotFound{return nil}
        guard status==errSecSuccess else { throw BoltVaultError.keychain(status) }
        guard let attrs=item as? [String:Any],
              let accessibility=attrs[kSecAttrAccessible as String] as? String,
              accessibility==(kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String),
              let raw=attrs[kSecValueData as String] as? Data,raw.count==32 else {
            throw BoltVaultError.invalidKeyMetadata
        }
        return SymmetricKey(data:raw)
    }
    func createKeyIfAbsent(for scope: BoltVaultScope) throws -> SymmetricKey {
        if let found=try existingKey(for:scope){return found}
        let fresh=SymmetricKey(size:.bits256)
        var q=query(scope)
        q[kSecAttrAccessible as String]=kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        q[kSecValueData as String]=fresh.withUnsafeBytes { Data($0) }
        let status=SecItemAdd(q as CFDictionary,nil)
        guard status==errSecSuccess || status==errSecDuplicateItem else { throw BoltVaultError.keychain(status) }
        // Re-read the actual item rather than treating an add (or race) as a usable key.
        guard let saved=try existingKey(for:scope) else { throw BoltVaultError.keyMissing }
        return saved
    }
}

/// Detached: one instance per location and one app-sandbox writer. No migration, reset, export or key deletion.
/// Caller must supply an existing private Application Support directory, not Documents or an app group.
actor BoltEncryptedVault {
    private let url: URL
    private let scope: BoltVaultScope
    private let keys: any BoltVaultKeySource

    init(url: URL, scope: BoltVaultScope, keys: any BoltVaultKeySource = BoltVaultKeychain()) throws {
        guard url.isFileURL,url.pathExtension=="boltvault" else { throw BoltVaultError.invalidLocation }
        let parent=try url.deletingLastPathComponent().resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
        guard parent.isDirectory==true,parent.isSymbolicLink==false else { throw BoltVaultError.invalidLocation }
        self.url=url; self.scope=scope; self.keys=keys
    }

    func load() throws -> Data? {
        guard let contents=try readCiphertext() else { return nil }
        guard let key=try keys.existingKey(for:scope) else { throw BoltVaultError.keyMissing }
        return try BoltVaultEnvelope.open(contents,key:key,scope:scope)
    }

    func save(_ plaintext: Data) throws {
        let key: SymmetricKey
        if let previous=try readCiphertext(){
            // Never overwrite an existing encrypted file if inaccessible, corrupt, misplaced, or missing its key.
            guard let existing=try keys.existingKey(for:scope) else { throw BoltVaultError.keyMissing }
            _=try BoltVaultEnvelope.open(previous,key:existing,scope:scope)
            key=existing
        } else {
            key=try keys.createKeyIfAbsent(for:scope)
        }
        let sealed=try BoltVaultEnvelope.seal(plaintext,key:key,scope:scope)
        #if os(iOS)
        try sealed.write(to:url,options:[.atomic,.completeFileProtection])
        #else
        // Apple host tests may verify codec/Security separately; never silently relax protected writes.
        throw BoltVaultError.invalidLocation
        #endif
    }

    private func readCiphertext() throws -> Data? {
        let v: [FileAttributeKey:Any]
        do { v=try FileManager.default.attributesOfItem(atPath:url.path) }
        catch let e as CocoaError where e.code == .fileReadNoSuchFile || e.code == .fileNoSuchFile { return nil }
        guard (v[.type] as? FileAttributeType) == .typeRegular,let count=(v[.size] as? NSNumber)?.intValue else {
            throw BoltVaultError.invalidLocation
        }
        guard count<=BoltVaultEnvelope.maxFileBytes else {throw BoltVaultError.sizeLimit}
        let fd=try FileHandle(forReadingFrom:url)
        defer {try? fd.close()}
        let data=try fd.read(upToCount:BoltVaultEnvelope.maxFileBytes+1) ?? Data()
        try BoltVaultEnvelope.validateStructure(data)
        return data
    }
}
