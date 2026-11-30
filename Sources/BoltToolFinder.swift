import SwiftUI

struct BoltToolFinder: View {
    @EnvironmentObject private var network: BoltNetwork
    @Environment(\.dismiss) private var dismiss
    @State private var filter = ""
    @State private var selectedTool: String?
    @State private var showRecipes = false

    private static let router = CapabilityRouter(
        builtIn: Set(ToolManifest.expected.map(\.name)),
        presetSources: [:],
        handoffs: ["shortcuts": "https://apps.apple.com/us/app/shortcuts/id1462947752"]
    )

    var body: some View {
        NavigationStack {
            List {
                Section("Use what’s already installed") {
                    let matches = ToolManifest.expected.filter {
                        filter.isEmpty || $0.name.replacingOccurrences(of: "_", with: " ").localizedCaseInsensitiveContains(filter)
                    }
                    if matches.isEmpty { Text("No built-in tool with that name.").foregroundStyle(.secondary) }
                    ForEach(matches, id: \.name) { tool in
                        if case .builtIn = Self.router.resolve(tool.name) {
                            Button(tool.name.replacingOccurrences(of: "_", with: " "), systemImage: "bolt.circle") {
                                selectedTool = tool.name
                            }
                        }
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
            .searchable(text: $filter, prompt: "Find a built-in tool")
            .navigationTitle("Tool Finder")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .alert("Use this tool in chat", isPresented: Binding(get: { selectedTool != nil }, set: { if !$0 { selectedTool = nil } })) {
                Button("OK", role: .cancel) { selectedTool = nil }
            } message: {
                Text("Ask Bolt: Use \(selectedTool ?? "this tool") to…")
            }
            .sheet(isPresented: $showRecipes) { RecipeScreen() }
        }
    }
}
