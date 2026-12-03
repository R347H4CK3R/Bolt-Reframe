import SwiftUI

struct BoltWorkScreen: View {
    @Binding var draft: BoltTaskDraft
    @Binding var didLoad: Bool
    let openChat: () -> Void
    @State private var status = "Changes stay in this Work draft."
    @FocusState private var field: Field?
    private enum Field: Hashable { case title, outcome, details, nextStep }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("What are you working on?", text: $draft.title)
                        .accessibilityIdentifier("bolt-work-mode-title")
                        .focused($field, equals: .title)
                    TextField("What should be different when you’re done?", text: $draft.outcome, axis: .vertical)
                        .lineLimit(2...4)
                        .accessibilityIdentifier("bolt-work-mode-outcome")
                        .focused($field, equals: .outcome)
                    TextField("Details and constraints", text: $draft.details, axis: .vertical)
                        .lineLimit(3...8)
                        .accessibilityIdentifier("bolt-work-mode-details")
                        .focused($field, equals: .details)
                    TextField("Next step", text: $draft.nextStep, axis: .vertical)
                        .lineLimit(2...4)
                        .accessibilityIdentifier("bolt-work-mode-next-step")
                        .focused($field, equals: .nextStep)
                } header: {
                    Text("Plan a task")
                } footer: {
                    Text("Work is separate from Chat and Temporary Chat. Nothing here is sent or added to Chat automatically.")
                }
                .disabled(!didLoad)

                Section("Local workspaces") {
                    NavigationLink {
                        BoltProjectsScreen()
                    } label: { Label("Projects", systemImage: "folder") }
                    .accessibilityIdentifier("bolt-work-mode-projects")
                    NavigationLink {
                        DeskScreen()
                    } label: { Label("Files", systemImage: "doc.on.doc") }
                    .accessibilityIdentifier("bolt-work-mode-files")
                    NavigationLink {
                        BoltSkillsScreen()
                    } label: { Label("Plugins", systemImage: "puzzlepiece.extension") }
                    .accessibilityIdentifier("bolt-work-mode-plugins")
                }
                Section {
                    Text(status).font(.footnote).accessibilityIdentifier("bolt-work-mode-status")
                    if !didLoad {
                        Button("Retry opening local draft", action: load)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Work")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Chat", systemImage: "bubble.left") { field = nil; openChat() }
                        .accessibilityIdentifier("bolt-work-open-chat")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save work draft", action: save)
                        .accessibilityIdentifier("bolt-work-mode-save")
                        .disabled(!didLoad || !draft.hasContent)
                }
            }
            .onAppear(perform: load)
            .onDisappear { field = nil }
            .onChange(of: draft) { _, _ in
                if didLoad { status = "Work draft changed. Save it to keep it after reopening Bolt." }
            }
        }
    }

    private func store() throws -> BoltWorkDraftStore {
        var home = try Storage.home()
        #if DEBUG && targetEnvironment(simulator)
        if let value = ProcessInfo.processInfo.environment["BOLT_CHAT_TEST_NAMESPACE"], let id = UUID(uuidString: value) {
            home = home.appendingPathComponent("WorkModeTest-" + id.uuidString, isDirectory: true)
        }
        #endif
        return try BoltWorkDraftStore(directory: home.appendingPathComponent("WorkDraft", isDirectory: true))
    }

    private func load() {
        guard !didLoad else { return }
        do {
            draft = try store().load()
            didLoad = true
            status = draft.hasContent ? "Opened the saved Work draft." : "Changes stay in this Work draft."
        } catch {
            status = error.localizedDescription
        }
    }

    private func save() {
        guard didLoad else { return }
        do {
            try store().save(draft)
            field = nil
            status = "Work draft saved on this iPhone."
        } catch {
            status = error.localizedDescription
        }
    }
}
