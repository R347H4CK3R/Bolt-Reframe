import FlashCore
import SwiftUI

@MainActor
final class FlashCalculatorSession: ObservableObject {
    @Published private(set) var records: [ToolRecord] = []
    @Published private(set) var error: String?
    @Published private(set) var busy = false
    private var broker: LocalToolBroker?
    private var workspaceID: UUID?
    private let key = "flash.calculator.workspace-id"

    private func open() throws -> (LocalToolBroker, UUID) {
        if let broker, let workspaceID { return (broker, workspaceID) }
        let defaults = UserDefaults.standard
        let id: UUID
        if let saved = defaults.object(forKey: key) {
            guard let text = saved as? String, let valid = UUID(uuidString: text) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            id = valid
        } else {
            id = UUID()
            defaults.set(id.uuidString, forKey: key)
        }
        let home = try FlashWorkspaceStore.appPrivate().folder
        let directory = home.appendingPathComponent("Calculator", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let actor = try LocalToolBroker(journalURL: directory.appendingPathComponent("journal-v1.json"))
        broker = actor
        workspaceID = id
        return (actor, id)
    }

    func load() async {
        do {
            let (broker, id) = try open()
            records = Array(await broker.history(projectID: id).reversed())
            error = nil
        } catch {
            self.error = "Calculator history could not be opened. It was left unchanged."
        }
    }

    func proposal(_ op: FlashCore.Operation, _ left: Int64, _ right: Int64) throws -> ToolRequest {
        let (_, id) = try open()
        return ToolRequest(projectID: id, operation: op, lhs: left, rhs: right)
    }

    // Trusted UI invokes this only from its explicit approval action.
    func run(_ request: ToolRequest) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            let (broker, id) = try open()
            guard request.projectID == id else { return }
            let grant = ToolGrant(authorizing: request)
            try await broker.prepare(request, grant: grant)
            try await broker.execute(request.id, grant: grant)
            records = Array(await broker.history(projectID: id).reversed())
            error = nil
        } catch BrokerError.journalFull {
            self.error = "Calculator history is full. Nothing was run."
        } catch {
            self.error = "The calculation could not be completed or saved. Check calculator history."
            if let broker, let workspaceID {
                records = Array(await broker.history(projectID: workspaceID).reversed())
            }
        }
    }
}

struct FlashCalculatorView: View {
    @ObservedObject var session: FlashCalculatorSession
    @State private var lhs = ""
    @State private var rhs = ""
    @State private var operation = FlashCore.Operation.add.rawValue
    @State private var proposed: ToolRequest?
    @State private var reviewing = false
    @State private var issue: String?
    @FocusState private var focusedOperand: OperandField?
    private enum OperandField: Hashable { case left, right }

    private static let operandLimit: Int64 = 1_000_000_000

    private func operand(_ input: String) -> Int64? {
        let clean = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let digits = clean.utf8.first == 45 ? clean.utf8.dropFirst() : clean.utf8[...]
        guard (1...10).contains(digits.count), digits.allSatisfy({ (48...57).contains($0) }),
              let value = Int64(clean), (-Self.operandLimit...Self.operandLimit).contains(value) else { return nil }
        return value
    }

    var body: some View {
        Form {
            Section("Local integer calculator") {
                TextField("First whole number", text: $lhs)
                    .keyboardType(.numbersAndPunctuation)
                    .focused($focusedOperand, equals: .left)
                    .accessibilityIdentifier("flash-calculator-left")
                Picker("Operation", selection: $operation) {
                    ForEach(FlashCore.Operation.allCases, id: \.rawValue) { op in
                        Text(symbol(op)).tag(op.rawValue)
                    }
                }
                TextField("Second whole number", text: $rhs)
                    .keyboardType(.numbersAndPunctuation)
                    .focused($focusedOperand, equals: .right)
                    .accessibilityIdentifier("flash-calculator-right")
                Button("Review calculation", action: review)
                    .disabled(session.busy || reviewing)
                    .accessibilityIdentifier("flash-calculator-review")
                Text("Whole numbers from −1 billion to 1 billion. Division rounds toward zero. Inputs and results stay in this installation’s local history.")
                    .font(.footnote).foregroundStyle(.secondary)
                if session.busy { ProgressView("Calculating locally") }
                if let message = issue ?? session.error {
                    Text(message).foregroundStyle(.red)
                }
            }
            Section("Calculation history") {
                if session.records.isEmpty {
                    Text("No calculations recorded.").accessibilityIdentifier("flash-calculator-empty")
                }
                ForEach(session.records, id: \.request.id) { record in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(expression(record.request)).font(.headline)
                        if let value = record.output?.value {
                            Text("Result: " + String(value))
                                .accessibilityIdentifier("flash-calculator-result")
                        } else {
                            Text(recordMessage(record)).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Calculator")
        .task { await session.load() }
        .alert("Approve this calculation?", isPresented: $reviewing, presenting: proposed) { approved in
            Button("Run calculation") {
                proposed = nil
                Task { await session.run(approved) }
            }
            Button("Cancel", role: .cancel) { proposed = nil }
        } message: { approved in
            Text("Run " + expression(approved) + " on this device and save the result in local history?")
        }
    }

    private func review() {
        guard let op = FlashCore.Operation(rawValue: operation), let a = operand(lhs), let b = operand(rhs) else {
            issue = "Enter two whole numbers within the supported range."
            return
        }
        do {
            proposed = try session.proposal(op, a, b)
            issue = nil
            focusedOperand = nil
            reviewing = true
        } catch {
            issue = "Calculator history could not be opened. Nothing was run."
        }
    }

    private func expression(_ request: ToolRequest) -> String {
        "\(request.lhs) \(symbol(request.operation)) \(request.rhs)"
    }

    private func symbol(_ op: FlashCore.Operation) -> String {
        switch op {
        case .add: "+"
        case .subtract: "−"
        case .multiply: "×"
        case .divide: "÷"
        }
    }

    private func recordMessage(_ record: ToolRecord) -> String {
        switch record.failure {
        case .divisionByZero: return "Cannot divide by zero."
        case .overflow: return "The result is outside the supported range."
        case .interrupted: return "Interrupted. It was not restarted."
        case nil:
            switch record.status {
            case .queued: return "Queued"
            case .running: return "Running"
            case .cancelled: return "Cancelled"
            case .completed, .failed: return "No result was recorded."
            }
        }
    }
}
