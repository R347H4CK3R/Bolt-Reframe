import Foundation
import Security
import SwiftUI

@MainActor
private enum BoltPeerVault {
    static let identity: [String:Any] = [kSecClass as String:kSecClassGenericPassword,
                                          kSecAttrService as String:"com.nickel.bolt-v4-physical-qa.windows-peer",
                                          kSecAttrAccount as String:"active"]
    static func read() -> BoltPeerIdentity? {
        var query = identity
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary,&result) == errSecSuccess,
              let bytes = result as? Data,
              let pair = try? JSONDecoder().decode(BoltPeerIdentity.self,from:bytes) else {return nil}
        return try? .init(host:pair.host,key:pair.key)
    }
    static func save(_ pair: BoltPeerIdentity) throws {
        let attrs: [String:Any] = [kSecValueData as String:try JSONEncoder().encode(pair),
          kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        let updated = SecItemUpdate(identity as CFDictionary,attrs as CFDictionary)
        if updated == errSecSuccess {return}
        guard updated == errSecItemNotFound,
              SecItemAdd(identity.merging(attrs){_,new in new} as CFDictionary,nil) == errSecSuccess else {
            throw BoltPeerError.keychain
        }
    }
    static func remove() throws {
        let code = SecItemDelete(identity as CFDictionary)
        guard code == errSecSuccess || code == errSecItemNotFound else {throw BoltPeerError.keychain}
    }
}

private struct PeerResult: Decodable {
    let executed: String
}

private struct BoltPairingTicket: Decodable {
    let id: String
    let number: String

    var valid: Bool {
        id.utf8.count == 32 &&
        id.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) } &&
        number.utf8.count == 6 && number.utf8.allSatisfy { (48...57).contains($0) }
    }
}

private struct BoltPairingClaim: Decodable {
    let status: String?
    let key: String?
}

private struct BoltPendingPairing {
    let target: BoltPeerIdentity
    let ticket: BoltPairingTicket
}

struct WindowsPeerScreen: View {
    @EnvironmentObject private var network: BoltNetwork
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("bolt.pc.autoStatus") private var autoStatus = false
    @State private var automaticRequest = false
    @State private var pair: BoltPeerIdentity?
    @State private var host = ""
    @State private var key = ""
    @State private var pendingPairing: BoltPendingPairing?
    @State private var info: BoltPeerStatus?
    @State private var status = ""
    @State private var selected: BoltPeerDisplayAction?
    @State private var confirm = false
    @State private var work: Task<Void,Never>?

    var body: some View {
        Form {
            if let pair {
                Section("Paired computer") {
                    LabeledContent("Private Tailscale host",value:pair.host)
                    Text(network.mode == .offline ? "Offline. No PC connection is allowed." : "The PC peer must be open on Windows and reachable on your private network.")
                        .font(.footnote)
                    Button("Check connection",systemImage:"desktopcomputer") {check(peer:pair)}
                        .disabled(network.mode == .offline || work != nil)
                    Button("Forget this PC",role:.destructive) {forget()}
                }
                Section {
                    Toggle("Check PC status automatically", isOn: $autoStatus)
                        .accessibilityIdentifier("bolt-pc-auto-check")
                } header: {
                    Text("Auto tasks")
                } footer: {
                    Text("Only while this screen is open in Auto mode. Bolt checks readiness every 30 seconds and does not open apps.")
                }
                if let info {
                    Section("PC actions") {
                        NavigationLink("Add or remove PC actions") {
                            Form {
                                Section("On your Windows computer") {
                                    Text("Use the Bolt Peer action manager to add or remove an installed app. Restart Bolt Peer, then tap Check connection here.")
                                }
                                Section("Access") {
                                    Text("Bolt opens only the apps you approve on Windows. It cannot add actions, pass command arguments, or request administrator rights from your iPhone.")
                                }
                            }
                            .navigationTitle("Manage PC actions")
                        }
                        ForEach(info.displayActions) { action in
                            Button("Open "+action.title+" on Windows") {selected = action;confirm = true}
                                .disabled(network.mode == .offline || !info.canLaunch || work != nil)
                        }
                    }
                }
            } else {
                Section("Pair your Windows computer") {
                    Text("Run Bolt Peer on Windows first. This app connects only to your private .ts.net hostname. Start with Calculator or Notepad.")
                        .font(.footnote)
                    TextField("desktop.example.ts.net",text:$host)
                        .autocorrectionDisabled().textInputAutocapitalization(.never)
                    Button("Get one-time pairing code", systemImage: "number") { beginPairing() }
                        .disabled(host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                                  network.mode == .offline || work != nil || pendingPairing != nil)
                    if let pendingPairing {
                        LabeledContent("Match this code on Windows", value: pendingPairing.ticket.number)
                        Text("In the Bolt Peer window, type approve followed by the number shown here.")
                            .font(.footnote)
                        Button("Check PC approval") { claimPairing(pendingPairing) }
                            .disabled(network.mode == .offline || work != nil)
                        Button("Cancel one-time pairing", role: .cancel) {
                            work?.cancel()
                            self.pendingPairing = nil
                        }
                    } else {
                        Text("On Windows, open the local pairing console and type begin. You can also use a private key below.")
                            .font(.footnote)
                    }
                    SecureField("Private pairing key",text:$key)
                        .autocorrectionDisabled().textInputAutocapitalization(.never)
                    Button("Save pairing") {save()}
                        .disabled(host.isEmpty || key.isEmpty || work != nil || pendingPairing != nil)
                }
            }
            if !status.isEmpty {Section("Status") {Text(status)}}
        }
        .navigationTitle("Windows PC")
        .onAppear { pair = pairedComputer() }
        .onDisappear {work?.cancel()}
        .task(id: autoCheckSession) { await watchStatus() }
        .onChange(of: autoStatus) { _, enabled in
            if !enabled && automaticRequest { work?.cancel() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active && automaticRequest { work?.cancel() }
        }
        .onChange(of:network.generation) {_,_ in
            work?.cancel()
            pendingPairing = nil
            info = nil
            confirm = false
            status = network.mode == .offline ? "Offline mode enabled. PC requests stopped." : "Auto is on. Check connection when ready."
        }
        .confirmationDialog("Run this action on Windows?",isPresented:$confirm,titleVisibility:.visible) {
            if let selected, let pair {
                Button("Open "+selected.title) {launch(selected,on:pair)}
            }
            Button("Cancel",role:.cancel) {}
        }
    }

    private func beginPairing() {
        guard work == nil, pendingPairing == nil, network.mode == .auto else { return }
        var random = [UInt8](repeating: 0, count: 32)
        let result = random.withUnsafeMutableBytes { buffer in
            SecRandomCopyBytes(kSecRandomDefault, buffer.count, buffer.baseAddress!)
        }
        guard result == errSecSuccess else {
            status = "Could not start a secure pairing."
            return
        }
        let proof = random.map { String(format: "%02x", $0) }.joined()
        guard let target = try? BoltPeerIdentity(host: host, key: proof) else {
            status = "Enter the full Tailscale hostname."
            return
        }
        let generation = network.generation
        status = "Requesting a pairing code."
        work = Task {
            defer { work = nil }
            do {
                let data = try await network.peerPairingJSON(target)
                let ticket = try JSONDecoder().decode(BoltPairingTicket.self, from: data)
                try Task.checkCancellation()
                guard ticket.valid, generation == network.generation else { throw BoltPeerError.badReply }
                pendingPairing = .init(target: target, ticket: ticket)
                status = "Approve the matching code on Windows."
            } catch is CancellationError {}
            catch { status = "No code available. Open one-time pairing on Windows, then try again." }
        }
    }

    private func claimPairing(_ pending: BoltPendingPairing) {
        guard work == nil, network.mode == .auto else { return }
        let generation = network.generation
        work = Task {
            defer { work = nil }
            do {
                let data = try await network.peerPairingJSON(pending.target, ticketID: pending.ticket.id)
                let reply = try JSONDecoder().decode(BoltPairingClaim.self, from: data)
                try Task.checkCancellation()
                guard generation == network.generation else { throw CancellationError() }
                if reply.status == "waiting_for_pc_approval", reply.key == nil {
                    status = "Still waiting for approval on Windows."
                    return
                }
                guard reply.status == nil, let newKey = reply.key else { throw BoltPeerError.badReply }
                let identity = try BoltPeerIdentity(host: pending.target.host, key: newKey)
                let connected = try await network.peerJSON(identity)
                let replyStatus = try BoltPeerStatus.decode(connected)
                try Task.checkCancellation()
                guard generation == network.generation else { throw CancellationError() }
                try BoltPeerVault.save(identity)
                pair = identity
                info = replyStatus
                pendingPairing = nil
                host = ""
                key = ""
                status = replyStatus.connectionSummary
            } catch is CancellationError {}
            catch {
                pendingPairing = nil
                status = "Could not complete pairing. Start a fresh code on Windows."
            }
        }
    }

    private func save() {
        guard pair == nil, work == nil, pendingPairing == nil else { return }
        do {
            let identity = try BoltPeerIdentity(host:host,key:key)
            try BoltPeerVault.save(identity)
            pair = identity
            pendingPairing = nil
            host = ""
            key = ""
            status = "Saved on this iPhone. Check connection when ready."
        } catch {status = error.localizedDescription}
    }

    private func forget() {
        work?.cancel()
        do {
            try BoltPeerVault.remove()
            pair = nil
            autoStatus = false
            info = nil
            status = "Forgot the pairing on this iPhone."
        } catch {status = error.localizedDescription}
    }

    private func pairedComputer() -> BoltPeerIdentity? {
        #if DEBUG
        if simulatorActivity != nil {
            return try? BoltPeerIdentity(host: "example.demo.ts.net", key: String(repeating: "a", count: 64))
        }
        #endif
        return BoltPeerVault.read()
    }

    #if DEBUG
    private var simulatorActivity: String? {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "--bolt-peer-status-fixture"), index + 1 < args.count,
              ["ready", "game_active", "activity_unavailable"].contains(args[index + 1]) else { return nil }
        return args[index + 1]
    }
    #endif

    private func checkData(_ peer: BoltPeerIdentity) async throws -> Data {
        #if DEBUG
        if let activity = simulatorActivity {
            return try JSONSerialization.data(withJSONObject: [
                "protocol": 1, "actions": ["open_calculator", "open_notepad"],
                "extra_actions": [["id": "paint", "title": "Paint"],
                                  ["id": "local_demo", "title": "Sample PC App"]],
                "launch_ready": activity == "ready", "activity": activity
            ])
        }
        #endif
        return try await network.peerJSON(peer)
    }

    private var autoCheckSession: String {
        "\(autoStatus)|\(network.generation)|\(pair?.host ?? "")|\(scenePhase == .active)"
    }

    private func watchStatus() async {
        // Fixtures never let their simulated replies enter an automatic loop.
        #if DEBUG
        if simulatorActivity != nil { return }
        #endif
        while !Task.isCancelled, BoltPeerAutoCheck.isAllowed(
            enabled: autoStatus, online: network.mode == .auto, paired: pair != nil, visible: scenePhase == .active
        ), let target = pair {
            if !confirm && work == nil { check(peer: target, automatic: true) }
            do { try await Task.sleep(for: .seconds(30)) }
            catch { return }
        }
    }

    private func check(peer: BoltPeerIdentity, automatic: Bool = false) {
        guard work == nil, network.mode == .auto else {return}
        let generation = network.generation
        info = nil
        status = "Checking the paired PC…"
        automaticRequest = automatic
        work = Task {
            defer {work = nil; automaticRequest = false}
            do {
                let data = try await checkData(peer)
                let reply = try BoltPeerStatus.decode(data)
                try Task.checkCancellation()
                guard generation == network.generation else {throw CancellationError()}
                info = reply
                status = reply.connectionSummary
            } catch is CancellationError { }
            catch {status = error.localizedDescription}
        }
    }

    private func launch(_ action: BoltPeerDisplayAction,on peer: BoltPeerIdentity) {
        #if DEBUG
        guard simulatorActivity == nil else { return }
        #endif
        guard work == nil, network.mode == .auto, info?.canLaunch == true else {return}
        let generation = network.generation
        status = "Sending your approved action…"
        work = Task {
            defer {work = nil}
            do {
                let data = try await network.peerJSON(peer,action:action.id)
                let reply = try JSONDecoder().decode(PeerResult.self,from:data)
                try Task.checkCancellation()
                guard generation == network.generation else {throw CancellationError()}
                guard reply.executed == action.id else {throw BoltPeerError.badReply}
                status = "Windows confirmed: opened "+action.title+"."
            } catch is CancellationError { }
            catch {status = "Couldn’t verify the action. Check Windows before retrying."}
        }
    }
}
