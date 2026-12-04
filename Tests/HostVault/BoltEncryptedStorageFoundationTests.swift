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
}
