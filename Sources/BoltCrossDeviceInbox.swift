import SwiftUI
import Security

private enum BoltInboxKeychain {
    static let service = "com.nickel.bolt-v4-physical-qa.cross-device-inbox"
    static func key(_ host: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service, kSecAttrAccount as String: host]
    }
    static func token(for host: String) -> String? {
        var request = key(host)
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    static func save(_ token: String, host: String) -> Bool {
        let query = key(host)
        let data = Data(token.utf8)
        let values = [kSecValueData as String:data] as CFDictionary
        let changed = SecItemUpdate(query as CFDictionary, values)
        if changed == errSecSuccess { return true }
        guard changed == errSecItemNotFound else { return false }
        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }
    static func remove(host: String) -> Bool {
        let result = SecItemDelete(key(host) as CFDictionary)
        return result == errSecSuccess || result == errSecItemNotFound
    }
}

struct BoltCrossDeviceInbox: View {
    @EnvironmentObject private var network: BoltNetwork
    @AppStorage("boltCrossDeviceRelayOrigin") private var savedOrigin = ""
    @State private var origin = ""
    @State private var token = ""
    @State private var message = ""
    @State private var messages = [BoltSyncMessage]()
    @State private var lastSync = "Not connected"
    @State private var request: Task<Void, Never>?
    @State private var pendingID = UUID()
    @State private var pendingText: String?

    var body: some View {
        List {
            Section("Private relay") {
                TextField("https://computer.example.ts.net", text: $origin)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("boltSyncOrigin")
                SecureField("iPhone pairing token", text: $token)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("boltSyncToken")
                Button("Connect", action: connect)
                    .disabled(request != nil || network.mode == .offline)
                if !savedOrigin.isEmpty {
                    Button("Disconnect this iPhone", role: .destructive, action: disconnect)
                        .disabled(request != nil)
                }
                Text(network.mode == .offline ? "Offline. No inbox requests are sent." : lastSync)
                    .font(.footnote)
                    .accessibilityIdentifier("boltSyncStatus")
            }
            if !savedOrigin.isEmpty {
                Section("Messages") {
                    Button("Refresh messages") { run(sending: false) }
                        .disabled(request != nil || network.mode == .offline)
                    ForEach(messages) { item in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.sender == "iphone" ? "iPhone" : "Android")
                                .font(.caption).foregroundStyle(.secondary)
                            Text(verbatim: item.text)
                                .textSelection(.enabled)
                        }
                    }
                    TextField("Message to both devices", text: $message, axis: .vertical)
                        .lineLimit(1...4)
                        .accessibilityIdentifier("boltSyncDraft")
                    Button("Send message") { run(sending: true) }
                        .disabled(request != nil || network.mode == .offline || message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("boltSyncSend")
                }
            }
            Section {
                Text("Only messages sent here are shared. Existing chats, notes, device permissions and pairing keys are not uploaded.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Cross-device inbox")
        .onAppear { if origin.isEmpty { origin = savedOrigin } }
        .onDisappear { request?.cancel() }
        .onChange(of: network.generation) { _, _ in
            request?.cancel()
            lastSync = network.mode == .offline ? "Inbox requests stopped." : "Connect or refresh when ready."
        }
    }

    private func ensureNetwork(_ generation: UUID) throws {
        try Task.checkCancellation()
        guard network.mode == .auto, network.generation == generation else {
            throw CancellationError()
        }
    }

    private func connect() {
        guard request == nil, network.mode == .auto else { return }
        let generation = network.generation
        let clean = origin.trimmingCharacters(in: .whitespacesAndNewlines)
        let suppliedToken = token
        do {
            let client = try BoltCrossDeviceClient(origin: clean, credential: suppliedToken)
            request = Task { @MainActor in
                defer { request = nil }
                do {
                    try ensureNetwork(generation)
                    let page = try await client.poll(after: 0)
                    try ensureNetwork(generation)
                    guard BoltInboxKeychain.save(suppliedToken, host: clean) else {
                        lastSync = "Couldn’t save the pairing token on this iPhone."
                        return
                    }
                    savedOrigin = clean
                    messages = page
                    pendingID = UUID()
                    pendingText = nil
                    if token == suppliedToken { token = "" }
                    lastSync = "Connected"
                } catch {
                    if !Task.isCancelled, network.mode == .auto, generation == network.generation {
                        lastSync = error.localizedDescription
                    }
                }
            }
        } catch { lastSync = error.localizedDescription }
    }

    private func disconnect() {
        guard BoltInboxKeychain.remove(host: savedOrigin) else {
            lastSync = "Couldn’t remove the pairing token."
            return
        }
        savedOrigin = ""
        messages = []
        pendingText = nil
        pendingID = UUID()
        lastSync = "Disconnected on this iPhone. Relay messages are unchanged."
    }

    private func run(sending: Bool) {
        guard request == nil, network.mode == .auto else { return }
        let generation = network.generation
        guard let key = BoltInboxKeychain.token(for: savedOrigin) else {
            lastSync = "Reconnect to your private relay."
            return
        }
        do {
            let client = try BoltCrossDeviceClient(origin: savedOrigin, credential: key)
            let text = message
            if sending && pendingText != text {
                pendingText = text
                pendingID = UUID()
            }
            let event = pendingID
            request = Task { @MainActor in
                defer { request = nil }
                do {
                    try ensureNetwork(generation)
                    if sending {
                        _ = try await client.send(text: text, id: event)
                        try ensureNetwork(generation)
                        if message == text { message = "" }
                        pendingText = nil
                        pendingID = UUID()
                        lastSync = "Message sent"
                    }
                    // Advance only through the page; an acknowledged own message may be
                    // ahead of other peers' unseen entries.
                    let page = try await client.poll(after: messages.last?.seq ?? 0)
                    try ensureNetwork(generation)
                    messages.append(contentsOf: page)
                    if messages.count > 500 { messages.removeFirst(messages.count - 500) }
                    if !sending { lastSync = page.isEmpty ? "Up to date" : "Messages refreshed" }
                } catch {
                    if !Task.isCancelled, network.mode == .auto, generation == network.generation {
                        lastSync = error.localizedDescription
                    }
                }
            }
        } catch { lastSync = error.localizedDescription }
    }
}
