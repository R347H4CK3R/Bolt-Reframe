import SwiftUI

@main
struct FlashApp: App {
    @StateObject private var calculator = FlashCalculatorSession()
    var body: some Scene {
        WindowGroup { FlashWorkspaceScreen(runtime: FlashWorkspaceOnlyRuntime(), calculator: calculator) }
    }
}

struct FlashWorkspaceScreen: View {
    let runtime: any FlashRuntimeCapability
    let calculator: FlashCalculatorSession
    @State private var store: FlashWorkspaceStore?
    @State private var tasks: [FlashWorkspaceItem] = []
    @State private var draft = ""
    @State private var editing: UUID?
    @State private var problem: String?
    @FocusState private var inputFocused: Bool
    private let red = Color(red: 1, green: 0.30, blue: 0.33)
    private let surface = Color(red: 0.11, green: 0.07, blue: 0.08)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 19) {
                    HStack(spacing: 12) {
                        Image(systemName: "bolt.fill")
                            .font(.title.bold()).foregroundStyle(red)
                            .accessibilityHidden(true)
                        Text("Workspace")
                            .font(.largeTitle.bold())
                            .accessibilityAddTraits(.isHeader)
                    }
                    Text("A private place to plan your next move.").foregroundStyle(.secondary)
                    Text(runtime.status)
                        .font(.footnote).foregroundStyle(.secondary)
                        .accessibilityIdentifier("flash-runtime-status")
                    NavigationLink {
                        FlashCalculatorView(session: calculator)
                    } label: {
                        Label("Calculator", systemImage: "plus.forwardslash.minus")
                            .frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("flash-open-calculator")
                    if let problem {
                        Label(problem, systemImage: "exclamationmark.circle")
                            .foregroundStyle(red)
                            .accessibilityIdentifier("flash-workspace-error")
                    }
                    if store != nil {
                        VStack(alignment: .leading, spacing: 8) {
                            TextField(editing == nil ? "New task" : "Edit task", text: $draft)
                                .textFieldStyle(.roundedBorder)
                                .focused($inputFocused)
                                .accessibilityIdentifier("flash-task-title")
                                .submitLabel(.done)
                                .onSubmit { submit() }
                            Button(editing == nil ? "Add task" : "Save changes", action: submit)
                                .buttonStyle(.borderedProminent)
                                .tint(red)
                                .foregroundStyle(.black)
                                .frame(minHeight: 44)
                                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                .accessibilityIdentifier("flash-task-save")
                            if editing != nil {
                                Button("Cancel edit") { editing = nil; draft = ""; inputFocused = false }
                                    .frame(minHeight: 44)
                            }
                        }
                        if tasks.isEmpty { Text("No tasks yet.").foregroundStyle(.secondary) }
                        ForEach(tasks) { item in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(item.title).font(.headline)
                                Text(item.isComplete ? "Completed" : "Open")
                                    .font(.caption).foregroundStyle(.secondary)
                                ViewThatFits(in: .horizontal) {
                                    HStack { taskActions(item) }
                                    VStack(alignment: .leading) { taskActions(item) }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                            .background(surface, in: RoundedRectangle(cornerRadius: 14))
                        }
                    } else {
                        Button("Try opening workspace again", action: load).frame(minHeight: 44)
                    }
                }
                .frame(maxWidth: 600, alignment: .leading)
                .padding(20)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color(red: 0.055, green: 0.035, blue: 0.040).ignoresSafeArea())
            .navigationTitle("FLASH")
            .navigationBarTitleDisplayMode(.inline)
        }
        .preferredColorScheme(.dark)
        .tint(red)
        .task { if store == nil { load() } }
    }

    @ViewBuilder private func taskActions(_ item: FlashWorkspaceItem) -> some View {
        Button(item.isComplete ? "Reopen" : "Complete") {
            var proposed = tasks
            guard let index = proposed.firstIndex(where: { $0.id == item.id }) else { return }
            proposed[index].isComplete.toggle()
            _ = commit(proposed)
        }
        .buttonStyle(.bordered)
        .frame(minHeight: 44)
        Button("Edit") { editing = item.id; draft = item.title; inputFocused = true }
            .buttonStyle(.bordered)
            .frame(minHeight: 44)
    }

    private func load() {
        do {
            let local = try FlashWorkspaceStore.appPrivate()
            tasks = try local.load()
            store = local
            problem = nil
        } catch { problem = error.localizedDescription }
    }

    private func submit() {
        do {
            var proposed = tasks
            if let editing, let index = proposed.firstIndex(where: { $0.id == editing }) {
                proposed[index].title = try FlashWorkspaceItem.validatedTitle(draft)
            } else {
                proposed.append(try FlashWorkspaceItem.create(draft))
            }
            if commit(proposed) { editing = nil; draft = ""; inputFocused = false }
        } catch { problem = error.localizedDescription }
    }

    private func commit(_ proposed: [FlashWorkspaceItem]) -> Bool {
        guard let store else { return false }
        do {
            try store.save(proposed)
            tasks = proposed
            problem = nil
            return true
        } catch {
            problem = error.localizedDescription
            return false
        }
    }
}
