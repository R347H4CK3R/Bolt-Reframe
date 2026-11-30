import Foundation
import Security
import SwiftUI

@MainActor
private enum BoltPeerVault {
    static let identity: [String:Any] = [kSecClass as String:kSecClassGenericPassword,
                                          kSecAttrService as String:"com.nickel.boltreframe.windows-peer",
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

private struct PeerInfo: Decodable {
    let protocolVersion: Int
    let launchReady: Bool
    let actions: [BoltPeerAction]
    enum CodingKeys: String,CodingKey {
        case protocolVersion = "protocol"
        case launchReady = "launch_ready"
        case actions
    }
}

private struct PeerResult: Decodable {
    let executed: BoltPeerAction
}

struct WindowsPeerScreen: View {
    @EnvironmentObject private var network: BoltNetwork
    @State private var pair: BoltPeerIdentity?
    @State private var host = ""
    @State private var key = ""
    @State private var info: PeerInfo?
    @State private var status = ""
    @State private var selected: BoltPeerAction?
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
                if let info {
                    Section("PC actions") {
                        ForEach(info.actions) { action in
                            Button("Open "+action.title+" on Windows") {selected = action;confirm = true}
                                .disabled(network.mode == .offline || !info.launchReady || work != nil)
                        }
                        if !info.launchReady {Text("Close your game and refresh when you’re ready.")}
                    }
                }
            } else {
                Section("Pair your Windows computer") {
                    Text("Run Bolt Peer on Windows first. This app connects only to your private .ts.net hostname. Start with Calculator or Notepad.")
                        .font(.footnote)
                    TextField("desktop.example.ts.net",text:$host)
                        .autocorrectionDisabled().textInputAutocapitalization(.never)
                    SecureField("Private pairing key",text:$key)
                        .autocorrectionDisabled().textInputAutocapitalization(.never)
                    Button("Save pairing") {save()}
                        .disabled(host.isEmpty || key.isEmpty)
                }
            }
            if !status.isEmpty {Section("Status") {Text(status)}}
        }
        .navigationTitle("Windows PC")
        .onAppear {pair = BoltPeerVault.read()}
        .onDisappear {work?.cancel()}
        .onChange(of:network.generation) {_,_ in
            work?.cancel()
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

    private func save() {
        do {
            let identity = try BoltPeerIdentity(host:host,key:key)
            try BoltPeerVault.save(identity)
            pair = identity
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
            info = nil
            status = "Forgot the pairing on this iPhone."
        } catch {status = error.localizedDescription}
    }

    private func check(peer: BoltPeerIdentity) {
        guard work == nil, network.mode == .auto else {return}
        let generation = network.generation
        info = nil
        status = "Checking the paired PC…"
        work = Task {
            defer {work = nil}
            do {
                let data = try await network.peerJSON(peer)
                let reply = try JSONDecoder().decode(PeerInfo.self,from:data)
                try Task.checkCancellation()
                guard generation == network.generation else {throw CancellationError()}
                guard reply.protocolVersion == 1, reply.actions.count <= 2,
                      Set(reply.actions).count == reply.actions.count else {throw BoltPeerError.badReply}
                info = reply
                status = reply.launchReady ? "Connected. Choose an action." : "Connected, but the PC is busy or unavailable."
            } catch is CancellationError { }
            catch {status = error.localizedDescription}
        }
    }

    private func launch(_ action: BoltPeerAction,on peer: BoltPeerIdentity) {
        guard work == nil, network.mode == .auto, info?.launchReady == true else {return}
        let generation = network.generation
        status = "Sending your approved action…"
        work = Task {
            defer {work = nil}
            do {
                let data = try await network.peerJSON(peer,action:action)
                let reply = try JSONDecoder().decode(PeerResult.self,from:data)
                try Task.checkCancellation()
                guard generation == network.generation else {throw CancellationError()}
                guard reply.executed == action else {throw BoltPeerError.badReply}
                status = "Windows confirmed: opened "+action.title+"."
            } catch is CancellationError { }
            catch {status = "Couldn’t verify the action. Check Windows before retrying."}
        }
    }
}
