import SwiftUI
import UniformTypeIdentifiers

struct BoltToolFinder: View {
    var fetchSuggestedPack = false
    @State private var showPackImport = false
    @State private var pack: ToolPresetPack?
    @State private var packMessage = "Five presets for the tools already in Bolt."
    @State private var packTask: Task<Void, Never>?
    @State private var packAttempt: UUID?
    private static let packID = "quick_text_tools"
    private static let packSource = ToolDataSource(
        url: URL(string: "https://raw.githubusercontent.com/R347H4CK3R/Bolt-Reframe/def73371ac01e9e05c16068635496586f2275929/ModelPack/quick-text-tools.json")!,
        sha256: "9414436da3d96e4730e74fb1d9b6edfc4fc842ab86e28aec8f2cd74fdea229c6"
    )!
    @EnvironmentObject private var network: BoltNetwork
    @Environment(\.dismiss) private var dismiss
    @State private var filter = ""
    @State private var selectedTool: String?
    @State private var showRecipes = false

    private static let router = CapabilityRouter(
        builtIn: Set(ToolManifest.expected.map(\.name)),
        presetSources: [packID: packSource],
        handoffs: ["shortcuts": "https://apps.apple.com/us/app/shortcuts/id1462947752"]
    )

    private var localMatches: [String] {
        let q = filter.trimmingCharacters(in: .whitespacesAndNewlines)
        return ToolManifest.expected.map(\.name).filter {
            q.isEmpty || $0.replacingOccurrences(of: "_", with: " ").localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Use what’s already installed") {
                    if localMatches.isEmpty { Text("No exact built-in tool match.").foregroundStyle(.secondary) }
                    ForEach(localMatches, id: \.self) { name in
                        if case .builtIn = Self.router.resolve(name) {
                            Button(name.replacingOccurrences(of: "_", with: " "), systemImage: "bolt.circle") {
                                selectedTool = name
                            }
                        }
                    }
                }
                if localMatches.isEmpty {
                    Section("Best catalog match") {
                        switch BoltCatalogSearch.best(for: filter) {
                        case .quickText:
                            Label("Quick Text Tools", systemImage: "checkmark.seal")
                            Text("Bolt’s reviewed catalog · Adds only presets for existing text tools. No new permissions.")
                                .font(.footnote).foregroundStyle(.secondary)
                        case .shortcuts:
                            Label("Apple Shortcuts", systemImage: "arrow.up.right.square")
                            Text("Separate App Store app. Bolt never installs it for you.")
                                .font(.footnote).foregroundStyle(.secondary)
                        case nil:
                            Text("No reviewed match. Bolt won’t offer an unverified download.")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Section("Quick Text Tools") {
                    Text(packMessage).font(.footnote).foregroundStyle(.secondary)
                    if let pack {
                        ForEach(Array(pack.entries.enumerated()), id: \.offset) { item in
                            Button(item.element.title, systemImage: "checkmark.seal") { selectedTool = item.element.tool }
                        }
                    } else {
                        Button("Get verified presets", systemImage: "arrow.down.circle") { getPack() }
                            .disabled(network.mode == .offline || packTask != nil)
                        Button("Import verified pack from Files", systemImage: "folder") { showPackImport = true }
                            .disabled(packTask != nil)
                    }
                }
                Section("Add a recipe, not executable code") {
                    Button("Open Tool Recipes", systemImage: "shippingbox") { showRecipes = true }
                    Text("Recipes use existing tools. Bolt cannot silently install new iOS apps or run downloaded scripts.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("Separate apps") {
                    if case let .manualAppStore(url) = Self.router.resolve("shortcuts") {
                        Link(destination: url) { Label("Apple Shortcuts", systemImage: "arrow.up.right.square") }
                            .disabled(network.mode == .offline)
                    }
                    Text(network.mode == .offline ? "Go online to open App Store links." : "App Store links open only when you tap them.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .searchable(text: $filter, prompt: "Search tools and reviewed plugins")
            .navigationTitle("Tool Finder")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .alert("Use this tool in chat", isPresented: Binding(get: { selectedTool != nil }, set: { if !$0 { selectedTool = nil } })) {
                Button("OK", role: .cancel) { selectedTool = nil }
            } message: {
                Text(selectedTool.flatMap(BoltQuickTool.usage(for:)) ?? "Ask Bolt: Use \(selectedTool ?? "this tool") to…")
            }
            .sheet(isPresented: $showRecipes) { RecipeScreen() }
            .fileImporter(isPresented:$showPackImport, allowedContentTypes:[.json]) { result in
                do { try importPack(result.get()) }
                catch { packMessage = "This is not the reviewed Quick Text Tools pack. Nothing was installed." }
            }
            .onAppear {
                loadPack()
                if fetchSuggestedPack && filter.isEmpty { filter = "quick text tools" }
            }
            .onChange(of: network.generation) { _, _ in stopPack() }
            .onDisappear { stopPack() }
        }
    }
    private func localPack() throws -> URL {
        try Storage.home().appendingPathComponent("QuickTextTools.json")
    }

    private func loadPack() {
        guard let url = try? localPack(),
              let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              info.isRegularFile == true, info.isSymbolicLink != true,
              let size = info.fileSize, size <= CapabilityRouter.maximumPackBytes,
              let data = try? Data(contentsOf: url),
              let loaded = try? Self.router.verifyPack(data, source: Self.packSource) else { return }
        pack = loaded
        packMessage = "Verified and saved on this iPhone. These presets work offline."
    }

    private func importPack(_ url: URL) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let info = try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true,
              let size=info.fileSize, (1...CapabilityRouter.maximumPackBytes).contains(size)
        else { throw CapabilityRouter.PackError.denied }
        let file = try FileHandle(forReadingFrom:url)
        defer { try? file.close() }
        let bytes = try file.read(upToCount:CapabilityRouter.maximumPackBytes + 1) ?? Data()
        try installVerifiedPack(bytes)
    }

    private func installVerifiedPack(_ bytes: Data) throws {
        let loaded = try Self.router.verifyPack(bytes, source: Self.packSource)
        try bytes.write(to:localPack(), options:[.atomic,.completeFileProtection])
        pack = loaded
        packMessage = "Verified and saved on this iPhone. These presets work offline."
    }

    private func getPack() {
        guard network.mode == .auto, packTask == nil else { return }
        packMessage = "Checking the approved preset pack…"
        let id = network.generation
        let attempt = UUID()
        packAttempt = attempt
        packTask = Task { @MainActor in
            defer { if packAttempt == attempt { packTask = nil; packAttempt = nil } }
            do {
                let bytes = try await CapabilityDataDownloader(router: Self.router)
                    .fetchApprovedPack(Self.packID, allowsNetwork: true)
                try Task.checkCancellation()
                guard packAttempt == attempt, network.mode == .auto, network.generation == id else { return }
                try installVerifiedPack(bytes)
            } catch is CancellationError {
                if packAttempt == attempt, network.generation == id { packMessage = "Download stopped." }
            } catch {
                if packAttempt == attempt, network.generation == id { packMessage = "Could not verify the download. No preset was installed." }
            }
        }
    }

    private func stopPack() {
        guard packTask != nil else { return }
        packAttempt = nil
        packTask?.cancel()
        packTask = nil
        packMessage = "Download stopped."
    }

}
