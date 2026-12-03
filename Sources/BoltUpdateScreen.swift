import SwiftUI

@MainActor
struct BoltUpdateScreen: View {
    @EnvironmentObject private var network: BoltNetwork
    @State private var request: Task<Void, Never>?
    @State private var summary = "Check when you want to see whether the public catalog lists a newer Bolt build."
    @State private var offersInstructions = false

    private var installed: BoltUpdateCatalog.Installed {
        .init(identifier: Bundle.main.bundleIdentifier ?? "",
              version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
              build: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "")
    }

    var body: some View {
        Form {
            Section("Installed") {
                Text(installed.canCheck ? "Bolt \(installed.version) (build \(installed.build))" : "This installed build could not be identified.")
            }
            Section("Public catalog") {
                Button("Check catalog", systemImage: "arrow.clockwise", action: check)
                    .accessibilityIdentifier("bolt-update-check")
                    .disabled(network.mode == .offline || request != nil || !installed.canCheck)
                if request != nil {
                    ProgressView("Checking…")
                    Button("Cancel check", role: .cancel) { cancel() }
                }
                Text(network.mode == .offline ? "Offline is on. Select Auto before checking the public catalog." : summary)
                    .accessibilityIdentifier("bolt-update-result")
                if offersInstructions && network.mode == .auto {
                    Link("Open catalog instructions", destination: BoltUpdateCatalog.instructionsURL)
                }
            }
            Section {
                Text("Checks only public version information. Bolt does not download, sign, or install an app. Catalog listings do not verify an archive’s contents or confirm that your signing setup can install it.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Bolt updates")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: network.generation) { _, _ in cancel(); offersInstructions = false }
        .onDisappear { cancel() }
    }

    private func cancel() {
        request?.cancel()
    }

    private func check() {
        let current = installed
        guard network.mode == .auto, request == nil, current.canCheck else { return }
        offersInstructions = false
        let generation = network.generation
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let iOS = "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"
        request = Task { @MainActor in
            defer { request = nil }
            do {
                let outcome = try await network.checkForBoltUpdate(current, iOS: iOS)
                try Task.checkCancellation()
                guard network.mode == .auto, network.generation == generation else { return }
                switch outcome {
                case .notListed:
                    summary = "This Bolt app isn’t listed in the catalog. A similarly named older app is not an update."
                case .notNewer:
                    summary = "The catalog does not list a newer version for this Bolt app."
                case let .available(release):
                    summary = "The catalog lists Bolt \(release.version) (build \(release.build)). Review the catalog instructions and use your normal signing method if you choose to update."
                    offersInstructions = true
                case let .requiresNewerIOS(release):
                    summary = "The catalog lists Bolt \(release.version), but it requires iOS \(release.minimumIOS) or later."
                }
            } catch {
                summary = Task.isCancelled || network.mode == .offline
                    ? "Update check canceled." : "Bolt couldn’t verify the public catalog. No update was offered."
            }
        }
    }
}
