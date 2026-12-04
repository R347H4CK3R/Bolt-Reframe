import Foundation
import Testing
@testable import FlashCore

private func temp() throws -> URL {
    let p = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: p, withIntermediateDirectories: false)
    return p
}

private func expectError(_ error: BrokerError, _ block: () async throws -> Void,
                         sourceLocation: SourceLocation = #_sourceLocation) async {
    do {
        try await block()
        Issue.record("Expected broker failure: \(error)", sourceLocation: sourceLocation)
    } catch let e as BrokerError {
        #expect(e == error, sourceLocation: sourceLocation)
    } catch {
        Issue.record("Wrong error type: \(error)", sourceLocation: sourceLocation)
    }
}

@Test func grantIsExactAndAbsencePersistsNothing() async throws {
    let dir = try temp()
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appendingPathComponent("tool-journal.json")
    let b = try LocalToolBroker(journalURL: file)
    let p = UUID()
    let r = ToolRequest(projectID: p, operation: .add, lhs: 30, rhs: 12)
    let changedProject = ToolRequest(id: r.id, projectID: UUID(), operation: r.operation, lhs: r.lhs, rhs: r.rhs)
    await expectError(.permissionDenied) { _ = try await b.prepare(r, grant: nil) }
    await expectError(.permissionDenied) { _ = try await b.prepare(r, grant: ToolGrant(authorizing: changedProject)) }
    let wrongTool = ToolRequest(projectID: p, tool: "not.registered", operation: .add, lhs: 30, rhs: 12)
    await expectError(.unknownTool) { _ = try await b.prepare(wrongTool, grant: ToolGrant(authorizing: wrongTool)) }
    let wrongVersion = ToolRequest(schemaVersion: 2, projectID: p, operation: .add, lhs: 30, rhs: 12)
    await expectError(.unsupportedSchema) { _ = try await b.prepare(wrongVersion, grant: ToolGrant(authorizing: wrongVersion)) }
    #expect(!FileManager.default.fileExists(atPath: file.path))
    let rows = await b.history(projectID: p)
    #expect(rows.isEmpty)
}

@Test func authorizedArithmeticPersistsAndDeduplicatesAfterReopen() async throws {
    let dir = try temp()
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appendingPathComponent("tool-journal.json")
    let p = UUID()
    let r = ToolRequest(projectID: p, operation: .add, lhs: 30, rhs: 12)
    let g = ToolGrant(authorizing: r)
    let first: ToolRecord
    do {
        let b = try LocalToolBroker(journalURL: file)
        let queued = try await b.prepare(r, grant: g)
        #expect(queued.status == .queued)
        await expectError(.permissionDenied) { _ = try await b.execute(r.id, grant: nil) }
        first = try await b.execute(r.id, grant: g)
        #expect(first.status == .completed)
        #expect(first.output?.value == 42)
        #expect(first.output?.schemaVersion == 1)
    }
    let persisted = try Data(contentsOf: file)
    let reopened = try LocalToolBroker(journalURL: file)
    #expect(try await reopened.prepare(r, grant: g) == first)
    #expect(try await reopened.execute(r.id, grant: g) == first)
    #expect(await reopened.history(projectID: p) == [first])
    #expect(await reopened.history(projectID: UUID()).isEmpty)
    let changed = ToolRequest(id: r.id, projectID: p, operation: .add, lhs: 31, rhs: 12)
    await expectError(.idConflict) { _ = try await reopened.prepare(changed, grant: ToolGrant(authorizing: changed)) }
    #expect(try Data(contentsOf: file) == persisted)
}

@Test func checkedArithmeticAvoidsTraps() async throws {
    let dir = try temp()
    defer { try? FileManager.default.removeItem(at: dir) }
    let b = try LocalToolBroker(journalURL: dir.appendingPathComponent("journal.json"))
    let project = UUID()
    let cases: [(FlashCore.Operation, Int64, Int64, Int64?, ToolFailure?)] = [
        (.add, .max, 1, nil, .overflow),
        (.subtract, .min, 1, nil, .overflow),
        (.multiply, .max, 2, nil, .overflow),
        (.divide, .min, -1, nil, .overflow),
        (.divide, 4, 0, nil, .divisionByZero),
        (.subtract, 13, 3, 10, nil),
        (.multiply, -7, 6, -42, nil),
        (.divide, -5, 2, -2, nil),
    ]
    for (op, a, c, result, failure) in cases {
        let r = ToolRequest(projectID: project, operation: op, lhs: a, rhs: c)
        let g = ToolGrant(authorizing: r)
        try await b.prepare(r, grant: g)
        let row = try await b.execute(r.id, grant: g)
        #expect(row.output?.value == result)
        #expect(row.failure == failure)
        let expectedStatus: ToolStatus = failure == nil ? .completed : .failed
        #expect(row.status == expectedStatus)
    }
}

@Test func cancellationAndInterruptedJournalNeverReplay() async throws {
    let dir = try temp()
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appendingPathComponent("journal.json")
    let p = UUID()
    let a = ToolRequest(projectID: p, operation: .add, lhs: 1, rhs: 2)
    let b = ToolRequest(projectID: p, operation: .multiply, lhs: 2, rhs: 4)
    let c = ToolRequest(projectID: p, operation: .subtract, lhs: 6, rhs: 5)
    let ga = ToolGrant(authorizing: a)
    let gb = ToolGrant(authorizing: b)
    let gc = ToolGrant(authorizing: c)
    do {
        let old = try LocalToolBroker(journalURL: file)
        try await old.prepare(a, grant: ga)
        try await old.prepare(b, grant: gb)
        try await old.prepare(c, grant: gc)
        await expectError(.permissionDenied) { _ = try await old.cancel(a.id, grant: gb) }
        let cancelled = try await old.cancel(a.id, grant: ga)
        #expect(cancelled.status == .cancelled)
    }
    // Fixture for interruption after the durable running write; no forced OS kill claimed.
    let bytes = try Data(contentsOf: file)
    var payload = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
    var entries = try #require(payload["records"] as? [[String: Any]])
    entries[2]["status"] = "running"
    payload["records"] = entries
    try JSONSerialization.data(withJSONObject: payload).write(to: file, options: .atomic)
    do {
        let reopened = try LocalToolBroker(journalURL: file)
        #expect(try await reopened.execute(a.id, grant: ga).status == .cancelled)
        for (r, g) in [(b, gb), (c, gc)] {
            let row = try await reopened.execute(r.id, grant: g)
            #expect(row.status == .failed)
            #expect(row.failure == .interrupted)
            #expect(row.output == nil)
        }
    }
    let again = try LocalToolBroker(journalURL: file)
    #expect(await again.history(projectID: p).map(\.status) == [.cancelled, .failed, .failed])
}

@Test func corruptAndSymbolicJournalFailClosed() throws {
    let d = try temp()
    defer { try? FileManager.default.removeItem(at: d) }
    let file = d.appendingPathComponent("journal.json")
    let bytes = Data("invalid journal".utf8)
    try bytes.write(to: file)
    #expect(throws: BrokerError.invalidJournal) { _ = try LocalToolBroker(journalURL: file) }
    #expect(try Data(contentsOf: file) == bytes)
    let alias = d.appendingPathComponent("alias")
    try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: file)
    #expect(throws: BrokerError.invalidLocation) { _ = try LocalToolBroker(journalURL: alias) }
    #expect(try Data(contentsOf: file) == bytes)
}

@Test func journalBoundsDoNotDiscardCorrelationIds() async throws {
    let d = try temp()
    defer { try? FileManager.default.removeItem(at: d) }
    let file = d.appendingPathComponent("journal.json")
    let b = try LocalToolBroker(journalURL: file)
    let p = UUID()
    for _ in 0..<LocalToolBroker.maximumRecords {
        let r = ToolRequest(projectID: p, operation: .add, lhs: 1, rhs: 1)
        try await b.prepare(r, grant: ToolGrant(authorizing: r))
    }
    let r = ToolRequest(projectID: p, operation: .add, lhs: 1, rhs: 2)
    await expectError(.journalFull) { _ = try await b.prepare(r, grant: ToolGrant(authorizing: r)) }
    #expect(await b.history(projectID: p).count == LocalToolBroker.maximumRecords)
}
