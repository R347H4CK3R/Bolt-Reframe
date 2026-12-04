import Foundation
import CryptoKit
import XCTest
@testable import Bolt

final class BoltEncryptedStorageFoundationTests: XCTestCase {
    let key = SymmetricKey(size: .bits256)
    let other = SymmetricKey(size: .bits256)
    let sample = Data("synthetic only: BOLT_23CAF6".utf8)
    let id = UUID(uuidString: "14cd875b-1ed4-43db-9b55-0cd18f718ada")!
    func testRoundTripFreshNonceAndNoPlaintext() throws {
        let scope = BoltVaultScope.memorySnapshot
        let a = try BoltVaultEnvelope.seal(sample, key: key, scope: scope)
        let b = try BoltVaultEnvelope.seal(sample, key: key, scope: scope)
        XCTAssertNotEqual(a, b)
        XCTAssertNil(a.range(of: sample))
        XCTAssertEqual(try BoltVaultEnvelope.open(a, key: key, scope: scope), sample)
    }
    func testRejectWrongKeyHeaderCiphertextScopeAndSession() throws {
        let scope = BoltVaultScope.chatSession(id)
        let sealed = try BoltVaultEnvelope.seal(sample, key: key, scope: scope)
        XCTAssertThrowsError(try BoltVaultEnvelope.open(sealed, key: other, scope: scope))
        XCTAssertThrowsError(try BoltVaultEnvelope.open(sealed, key: key, scope: .memorySnapshot))
        XCTAssertThrowsError(try BoltVaultEnvelope.open(sealed, key: key, scope: .chatSession(UUID())))
        var bad = sealed
        bad[bad.startIndex] ^= 0x80
        XCTAssertThrowsError(try BoltVaultEnvelope.open(bad, key: key, scope: scope))
        bad = sealed
        bad[bad.index(before: bad.endIndex)] ^= 1
        XCTAssertThrowsError(try BoltVaultEnvelope.open(bad, key: key, scope: scope))
        XCTAssertThrowsError(try BoltVaultEnvelope.open(sample, key: key, scope: scope))
    }
    #if os(iOS)
    // Run only in a dedicated QA host app with its own Keychain/application access group.
    func testNativeKeychainAndProtectedAtomicRoundTrip() async throws {
        guard Bundle.main.bundleIdentifier=="com.nickel.boltreframe.VaultFoundationQA" else {
            throw XCTSkip("Requires the dedicated VaultFoundationQA iOS host bundle; never run against user Keychain")
        }
        let manager=FileManager.default
        let dir=manager.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try manager.createDirectory(at:dir,withIntermediateDirectories:false)
        defer { try? manager.removeItem(at:dir) }
        let file=dir.appendingPathComponent("memory.boltvault")
        let one=try BoltEncryptedVault(url:file,scope:.memorySnapshot)
        let initially=try await one.load()
        XCTAssertNil(initially)
        try await one.save(sample)
        let attributes=try manager.attributesOfItem(atPath:file.path)
        #if targetEnvironment(simulator)
        if attributes[.protectionKey] as? FileProtectionType != .complete {
            // Independent synthetic Foundation control; the vault assertion below always runs.
            let control = dir.appendingPathComponent("foundation-protection-probe")
            func flag(_ url: URL) -> String {
                guard let info = try? manager.attributesOfItem(atPath: url.path) else { return "stat-error" }
                guard let value = info[.protectionKey] else { return "missing" }
                return (value as? FileProtectionType) == .complete ? "complete" : "other"
            }
            func probe(_ operation: () throws -> Void) -> String {
                do { try operation(); return flag(control) }
                catch { return "operation-error-" + String((error as NSError).code) }
            }
            let direct = probe {
                try Data([0x5a]).write(to: control, options: [.atomic, .completeFileProtection])
            }
            let postSet = probe {
                try Data([0x5a]).write(to: control, options: [.atomic])
                try manager.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: control.path)
            }
            print("VAULT_SIM_CLASS_A vault=\(flag(file)) direct=\(direct) postSet=\(postSet)")
        }
        #endif
        XCTAssertEqual(attributes[.protectionKey] as? FileProtectionType,.complete)
        XCTAssertNil(try Data(contentsOf:file).range(of:sample))
        let reopened=try BoltEncryptedVault(url:file,scope:.memorySnapshot)
        let clear=try await reopened.load()
        XCTAssertEqual(clear,sample)
    }
    #endif
    // Explicit test-only providers exercise storage failures, never count as successful Keychain tests.
    struct FaultyProvider: BoltVaultKeySource {
        enum Fail: Error { case unavailable }
        func existingKey(for scope: BoltVaultScope) throws -> SymmetricKey? { throw Fail.unavailable }
        func createKeyIfAbsent(for scope: BoltVaultScope) throws -> SymmetricKey { throw Fail.unavailable }
    }
    struct MissingProvider: BoltVaultKeySource {
        func existingKey(for scope: BoltVaultScope) throws -> SymmetricKey? { nil }
        func createKeyIfAbsent(for scope: BoltVaultScope) throws -> SymmetricKey { XCTFail("Must not regenerate key for existing vault"); throw BoltVaultError.keyMissing }
    }
    func testExistingOrLegacyBytesAreNotReplacedOnFailures() async throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) } // synthetic fixture only
        let name=dir.appendingPathComponent("memory.boltvault")
        let legacy=dir.appendingPathComponent("memory.json")
        try sample.write(to: legacy)
        let corrupt=Data("wrong format".utf8)
        try corrupt.write(to: name)
        let failed=try BoltEncryptedVault(url: name, scope: .memorySnapshot, keys: FaultyProvider())
        do { try await failed.save(sample); XCTFail("unexpected save") } catch BoltVaultError.invalidEnvelope {}
        XCTAssertEqual(try Data(contentsOf: name),corrupt)
        XCTAssertEqual(try Data(contentsOf: legacy),sample)
        let valid=try BoltVaultEnvelope.seal(sample, key: key, scope: .memorySnapshot)
        try valid.write(to: name)
        do { try await failed.save(sample); XCTFail("unexpected save with unavailable key") } catch FaultyProvider.Fail.unavailable {}
        XCTAssertEqual(try Data(contentsOf: name),valid)
        let missing=try BoltEncryptedVault(url: name, scope: .memorySnapshot, keys: MissingProvider())
        do { _ = try await missing.load(); XCTFail("unexpected load") } catch BoltVaultError.keyMissing {}
        do { try await missing.save(sample); XCTFail("unexpected save") } catch BoltVaultError.keyMissing {}
        XCTAssertEqual(try Data(contentsOf: name),valid)
        XCTAssertEqual(try Data(contentsOf: legacy),sample)
        XCTAssertThrowsError(try BoltEncryptedVault(url: legacy, scope: .memorySnapshot, keys: FaultyProvider()))
    }

    // Auditable synthetic provider: returning an existing key cannot touch the real Keychain.
    struct ExistingOnlyProvider: BoltVaultKeySource {
        let bytes: Data
        enum Fail: Error { case unexpectedCreation }
        func existingKey(for scope: BoltVaultScope) throws -> SymmetricKey? { SymmetricKey(data: bytes) }
        func createKeyIfAbsent(for scope: BoltVaultScope) throws -> SymmetricKey {
            XCTFail("Must not attempt key creation for an existing authenticated envelope")
            throw Fail.unexpectedCreation
        }
    }

    func testExistingVaultWithWrongKeyIsNotOverwritten() async throws {
        let scope = BoltVaultScope.memorySnapshot
        let storedKey = SymmetricKey(data: Data(repeating: 0x3a, count: 32))
        let presentedKey = SymmetricKey(data: Data(repeating: 0xb7, count: 32))
        let prior = try BoltVaultEnvelope.seal(sample, key: storedKey, scope: scope)
        XCTAssertEqual(try BoltVaultEnvelope.open(prior, key: storedKey, scope: scope), sample)
        try await assertAuthenticationRefusalPreserves(prior, presentedKey: presentedKey, scope: scope)
    }

    func testExistingVaultWithTamperedTagIsNotOverwritten() async throws {
        let scope = BoltVaultScope.memorySnapshot
        let storedKey = SymmetricKey(data: Data(repeating: 0x65, count: 32))
        var prior = try BoltVaultEnvelope.seal(sample, key: storedKey, scope: scope)
        XCTAssertEqual(try BoltVaultEnvelope.open(prior, key: storedKey, scope: scope), sample)
        // The final byte is part of the authentication tag, not the envelope header.
        prior[prior.index(before: prior.endIndex)] ^= 1
        try await assertAuthenticationRefusalPreserves(prior, presentedKey: storedKey, scope: scope)
    }

    private func assertAuthenticationRefusalPreserves(
        _ prior: Data, presentedKey: SymmetricKey, scope: BoltVaultScope
    ) async throws {
        let manager = FileManager.default
        let dir = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: dir) }
        let vaultPath = dir.appendingPathComponent("memory.boltvault")
        let legacyPath = dir.appendingPathComponent("memory.json")
        let legacy = Data("synthetic legacy fixture".utf8)
        try BoltVaultEnvelope.validateStructure(prior)
        try prior.write(to: vaultPath)
        try legacy.write(to: legacyPath)
        let vault = try BoltEncryptedVault(url: vaultPath, scope: scope,
                                          keys: ExistingOnlyProvider(bytes: presentedKey.withUnsafeBytes { Data($0) }))
        do {
            try await vault.save(Data("synthetic replacement".utf8))
            XCTFail("An unverifiable existing vault must not be replaced")
        } catch CryptoKitError.authenticationFailure {
            // Distinguish authentication refusal from invalid structure, missing key,
            // unexpected key creation, or the macOS protected-write guard.
        } catch {
            XCTFail("Expected CryptoKit authenticationFailure, got \(error)")
        }
        XCTAssertEqual(try Data(contentsOf: vaultPath), prior)
        XCTAssertEqual(try Data(contentsOf: legacyPath), legacy)
    }
}
