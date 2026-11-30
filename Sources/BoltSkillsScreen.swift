import SwiftUI

struct BoltSkillsScreen: View {
    @State private var search = ""
    @State private var showPackFinder = false

    private enum Skill: String, CaseIterable, Identifiable {
        case computer, scripts, recipes, textPack, writing, images, memory, suggestions
        var id: String { rawValue }
        var title: String {
            switch self {
            case .computer: "Computer Use"
            case .scripts: "Desk Scripts"
            case .recipes: "Reusable Recipes"
            case .textPack: "Quick Text Tools"
            case .writing: "Write, Code & Prompts"
            case .images: "Illustration & Storyboard"
            case .memory: "Memory Library"
            case .suggestions: "Feature Suggestions"
            }
        }
        var detail: String {
            switch self {
            case .computer: "Paired Windows: check status or confirm opening Calculator or Notepad. No remote desktop."
            case .scripts: "Run bounded scripts and work with local notes and files."
            case .recipes: "Save repeatable steps using built-in tools."
            case .textPack: "Optional presets for text and JSON. Data only; no executable downloads."
            case .writing: "Draft locally with the bundled or imported model."
            case .images: "Build offline stills and storyboard clips."
            case .memory: "Review and manage what Bolt remembers."
            case .suggestions: "Draft and track a request for a future update."
            }
        }
        var icon: String {
            switch self {
            case .computer: "desktopcomputer"
            case .scripts: "terminal"
            case .recipes: "shippingbox"
            case .textPack: "shippingbox.fill"
            case .writing: "square.and.pencil"
            case .images: "photo.on.rectangle"
            case .memory: "bookmark"
            case .suggestions: "lightbulb"
            }
        }
    }

    private var filtered: [Skill] {
        let q = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return Skill.allCases.filter { q.isEmpty || ($0.title + " " + $0.detail).localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        List {
            Section("Workflows") {
                ForEach(filtered) { skill in
                    if skill == .textPack {
                        Button { showPackFinder = true } label: { row(skill) }
                            .accessibilityIdentifier("bolt-skill-\(skill.id)")
                    } else {
                        NavigationLink { destination(skill) } label: { row(skill) }
                            .accessibilityIdentifier("bolt-skill-\(skill.id)")
                    }
                }
                if filtered.isEmpty { Text("No matching skill.").foregroundStyle(.secondary) }
            }
            Section("Plugin permissions") {
                Text("Bolt only opens built-in tools and reviewed data packs. Skills cannot install programs or silently control your computer.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Skills & Plugins")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, prompt: "Find a skill")
        .sheet(isPresented: $showPackFinder) { BoltToolFinder(fetchSuggestedPack: true) }
    }

    private func row(_ skill: Skill) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 4) {
                Text(skill.title).font(.headline)
                Text(skill.detail).font(.footnote).foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: skill.icon).foregroundStyle(.mint)
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func destination(_ skill: Skill) -> some View {
        switch skill {
        case .computer: WindowsPeerScreen()
        case .scripts: DeskScreen()
        case .recipes: RecipeScreen()
        case .textPack: EmptyView()
        case .writing: BoltStudioHome()
        case .images: BoltImageStudioView()
        case .memory: BoltMemoryScreen()
        case .suggestions: SuggestionScreen()
        }
    }
}
