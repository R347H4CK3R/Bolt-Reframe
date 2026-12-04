import Foundation

public enum Operation: String, Codable, CaseIterable, Sendable {
    case add, subtract, multiply, divide
}

/// Model output may propose this value; it cannot grant its own authority.
public struct ToolRequest: Codable, Equatable, Sendable {
    public static let integerTool = "local.integer-arithmetic"
    public let schemaVersion: Int
    public let id: UUID
    public let projectID: UUID
    public let tool: String
    public let operation: Operation
    public let lhs: Int64
    public let rhs: Int64

    public init(schemaVersion: Int = 1, id: UUID = UUID(), projectID: UUID,
                tool: String = ToolRequest.integerTool, operation: Operation, lhs: Int64, rhs: Int64) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.projectID = projectID
        self.tool = tool
        self.operation = operation
        self.lhs = lhs
        self.rhs = rhs
    }
}

/// Construct only at the trusted application boundary following explicit authorization.
/// Deliberately not Codable; there is no request/JSON conversion into authority.
public struct ToolGrant: Sendable {
    let request: ToolRequest
    public init(authorizing request: ToolRequest) { self.request = request }
}

public enum ToolStatus: String, Codable, Sendable {
    case queued, running, completed, failed, cancelled
}

public enum ToolFailure: String, Codable, Sendable {
    case overflow, divisionByZero, interrupted
}

public enum BrokerError: Error, Equatable, Sendable {
    case unsupportedSchema, unknownTool, permissionDenied, idConflict, missingRequest
    case journalFull, invalidJournal, invalidLocation
}

public struct ToolOutput: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public let value: Int64
}

public struct ToolRecord: Codable, Equatable, Sendable {
    public let request: ToolRequest
    public let status: ToolStatus
    public let output: ToolOutput?
    public let failure: ToolFailure?
}

private struct Journal: Codable {
    let schemaVersion: Int
    let records: [ToolRecord]
}

/// A bounded, app-local and single-owner journal backed by an atomic Foundation write.
/// One broker instance per journal URL. App must supply a trusted private file URL,
/// not a model path. No external effects, imports, or automatic re-execution on launch.
public actor LocalToolBroker {
    public static let maximumRecords = 128
    private static let maxBytes = 128 * 1024

    private let url: URL
    private var records: [ToolRecord]

    public init(journalURL: URL) throws {
        guard journalURL.isFileURL else { throw BrokerError.invalidLocation }
        let standardized = journalURL.standardizedFileURL
        guard !standardized.hasDirectoryPath else { throw BrokerError.invalidLocation }
        try Self.validateLocation(standardized)
        let previous: [ToolRecord]
        if FileManager.default.fileExists(atPath: standardized.path) {
            let handle = try FileHandle(forReadingFrom: standardized)
            defer { try? handle.close() }
            let bytes = try handle.read(upToCount: Self.maxBytes + 1) ?? Data()
            guard bytes.count <= Self.maxBytes,
                  let journal = try? JSONDecoder().decode(Journal.self, from: bytes),
                  journal.schemaVersion == 1, journal.records.count <= Self.maximumRecords,
                  Set(journal.records.map(\.request.id)).count == journal.records.count,
                  journal.records.allSatisfy(Self.validRecord) else {
                throw BrokerError.invalidJournal
            }
            previous = journal.records
        } else {
            previous = []
        }
        let reconciled = previous.map { record in
            switch record.status {
            case .queued, .running:
                ToolRecord(request: record.request, status: .failed, output: nil, failure: .interrupted)
            default:
                record
            }
        }
        if previous != reconciled { try Self.persist(reconciled, at: standardized) }
        self.url = standardized
        self.records = reconciled
    }

    @discardableResult
    public func prepare(_ request: ToolRequest, grant: ToolGrant?) throws -> ToolRecord {
        try Self.authorize(request, with: grant)
        if let existing = records.first(where: { $0.request.id == request.id }) {
            guard existing.request == request else { throw BrokerError.idConflict }
            return existing
        }
        guard records.count < Self.maximumRecords else { throw BrokerError.journalFull }
        let row = ToolRecord(request: request, status: .queued, output: nil, failure: nil)
        try commit(records + [row])
        return row
    }

    @discardableResult
    public func execute(_ id: UUID, grant: ToolGrant?) throws -> ToolRecord {
        let index = try authorizedIndex(id, grant: grant)
        let row = records[index]
        guard row.status == .queued else { return row }
        if Task.isCancelled { return try cancel(id, grant: grant) }
        try replace(index, with: ToolRecord(request: row.request, status: .running, output: nil, failure: nil))
        if Task.isCancelled { return try cancel(id, grant: grant) }
        return try replace(index, with: Self.result(for: row.request))
    }

    @discardableResult
    public func cancel(_ id: UUID, grant: ToolGrant?) throws -> ToolRecord {
        let index = try authorizedIndex(id, grant: grant)
        let row = records[index]
        guard row.status == .queued || row.status == .running else { return row }
        return try replace(index, with: ToolRecord(request: row.request, status: .cancelled, output: nil, failure: nil))
    }

    /// Trusted UI read, filtered to the supplied project; never place its output in a model's context by default.
    public func history(projectID: UUID) -> [ToolRecord] {
        records.filter { $0.request.projectID == projectID }
    }

    private func authorizedIndex(_ id: UUID, grant: ToolGrant?) throws -> Int {
        guard let grant, grant.request.id == id else { throw BrokerError.permissionDenied }
        guard let index = records.firstIndex(where: { $0.request.id == id }) else { throw BrokerError.missingRequest }
        try Self.authorize(records[index].request, with: grant)
        return index
    }

    private static func authorize(_ request: ToolRequest, with grant: ToolGrant?) throws {
        guard request.schemaVersion == 1 else { throw BrokerError.unsupportedSchema }
        guard request.tool == ToolRequest.integerTool else { throw BrokerError.unknownTool }
        guard grant?.request == request else { throw BrokerError.permissionDenied }
    }

    private static func result(for r: ToolRequest) -> ToolRecord {
        var value: Int64
        var overflow: Bool
        switch r.operation {
        case .add: (value, overflow) = r.lhs.addingReportingOverflow(r.rhs)
        case .subtract: (value, overflow) = r.lhs.subtractingReportingOverflow(r.rhs)
        case .multiply: (value, overflow) = r.lhs.multipliedReportingOverflow(by: r.rhs)
        case .divide:
            if r.rhs == 0 {
                return ToolRecord(request: r, status: .failed, output: nil, failure: .divisionByZero)
            }
            (value, overflow) = r.lhs.dividedReportingOverflow(by: r.rhs)
        }
        if overflow { return ToolRecord(request: r, status: .failed, output: nil, failure: .overflow) }
        return ToolRecord(request: r, status: .completed,
                          output: ToolOutput(schemaVersion: 1, value: value), failure: nil)
    }

    private static func validRecord(_ r: ToolRecord) -> Bool {
        guard r.request.schemaVersion == 1, r.request.tool == ToolRequest.integerTool else { return false }
        switch r.status {
        case .queued, .running, .cancelled: return r.output == nil && r.failure == nil
        case .completed: return r == result(for: r.request)
        case .failed: return r == result(for: r.request) || (r.output == nil && r.failure == .interrupted)
        }
    }

    @discardableResult
    private func replace(_ index: Int, with row: ToolRecord) throws -> ToolRecord {
        var updated = records
        updated[index] = row
        try commit(updated)
        return row
    }

    private func commit(_ updated: [ToolRecord]) throws {
        try Self.persist(updated, at: url)
        records = updated
    }

    private static func validateLocation(_ url: URL) throws {
        let fm = FileManager.default
        let parent = url.deletingLastPathComponent()
        let parentType = try fm.attributesOfItem(atPath: parent.path)[.type] as? FileAttributeType
        guard parentType == .typeDirectory else { throw BrokerError.invalidLocation }
        if (try? fm.destinationOfSymbolicLink(atPath: url.path)) != nil { throw BrokerError.invalidLocation }
        if fm.fileExists(atPath: url.path) {
            guard try fm.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType == .typeRegular
            else { throw BrokerError.invalidLocation }
        }
    }

    private static func persist(_ records: [ToolRecord], at url: URL) throws {
        try validateLocation(url)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let bytes = try encoder.encode(Journal(schemaVersion: 1, records: records))
        guard bytes.count <= maxBytes else { throw BrokerError.journalFull }
        #if os(iOS)
        try bytes.write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try bytes.write(to: url, options: [.atomic])
        #endif
    }
}
