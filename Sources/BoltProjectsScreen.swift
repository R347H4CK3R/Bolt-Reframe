import QuickLook
import SwiftUI
import UniformTypeIdentifiers

private func localProjectStore() throws -> BoltProjectStore {
    var home = try Storage.home()
    #if DEBUG && targetEnvironment(simulator)
    if let value = ProcessInfo.processInfo.environment["BOLT_CHAT_TEST_NAMESPACE"], let id = UUID(uuidString: value) {
        home = home.appendingPathComponent("ProjectTest-" + id.uuidString, isDirectory: true)
    }
    #endif
    return try BoltProjectStore(root: home.appendingPathComponent("Projects", isDirectory: true))
}

struct BoltProjectsScreen: View {
    var navigationTitle = "Projects"
    @State private var records: [BoltLocalProject] = []
    @State private var showingNew = false
    @State private var newTitle = ""
    @State private var issue: String?

    var body: some View {
        List {
            Section("Saved projects") {
                if records.isEmpty && issue == nil {
                    Text("No projects yet. Start one to keep its draft, notes, files and tasks together.")
                        .foregroundStyle(.secondary)
                }
                ForEach(records) { project in
                    NavigationLink {
                        BoltProjectDetailScreen(id: project.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: project.title)
                            Text("\(project.tasks.filter(\.isDone).count) of \(project.tasks.count) tasks done")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityLabel(project.title)
                    .accessibilityValue("\(project.tasks.filter(\.isDone).count) of \(project.tasks.count) tasks done")
                    .accessibilityIdentifier("bolt-project-row")
                }
            }
            if let issue { Text(issue).foregroundStyle(.orange) }
            Section {
                Text("Projects are saved on this iPhone. Opening a project never sends its content to Chat or connects to a service.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle(navigationTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("New project", systemImage: "plus") { newTitle = ""; showingNew = true }
                    .accessibilityIdentifier("bolt-project-new")
            }
        }
        .alert("New project", isPresented: $showingNew) {
            TextField("Project title", text: $newTitle)
                .accessibilityIdentifier("bolt-project-new-title")
            Button("Create") { create() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Give this separate local workspace a name.")
        }
        .onAppear { reload() }
        .refreshable { reload() }
    }

    private func reload() {
        do {
            let projects = try localProjectStore()
            records = try projects.list()
            issue = nil
        } catch {
            issue = error.localizedDescription
        }
    }

    private func create() {
        do {
            let projects = try localProjectStore()
            _ = try projects.create(title: newTitle)
            reload()
        } catch {
            issue = error.localizedDescription
        }
    }
}

private struct BoltProjectDetailScreen: View {
    let id: UUID
    @State private var draft: BoltLocalProject?
    @State private var newTask = ""
    @State private var status = ""
    @State private var importing = false
    @State private var preview: URL?

    var body: some View {
        Form {
            if let draft {
                Section("Draft") {
                    TextField("Project title", text: field(\.title))
                        .accessibilityIdentifier("bolt-project-title")
                    TextField("Project brief", text: field(\.brief), axis: .vertical)
                        .lineLimit(3...8)
                        .accessibilityIdentifier("bolt-project-brief")
                }
                Section("Tasks") {
                    ForEach(draft.tasks) { task in
                        Button {
                            toggle(task.id)
                        } label: {
                            Label(task.title, systemImage: task.isDone ? "checkmark.circle.fill" : "circle")
                        }
                        .accessibilityValue(task.isDone ? "Done" : "Not done")
                    }
                    TextField("New task", text: $newTask)
                        .accessibilityIdentifier("bolt-project-new-task")
                    Button("Add task", systemImage: "plus", action: addTask)
                        .disabled(newTask.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                Section("Notes") {
                    TextField("Project notes", text: field(\.notes), axis: .vertical)
                        .lineLimit(3...8)
                        .accessibilityIdentifier("bolt-project-notes")
                }
                Section {
                    ForEach(draft.attachments) { file in
                        Button {
                            showFile(file)
                        } label: {
                            Label(file.displayName, systemImage: "doc")
                        }
                    }
                    Button("Import file", systemImage: "paperclip") { importing = true }
                } header: {
                    Text("Files in this project")
                } footer: {
                    Text("Import saves a copy and the current project edits. Supports common documents and images, up to 20 files of 8 MB each. Files never enter Chat automatically.")
                }
            }
            if !status.isEmpty {
                Text(status).font(.footnote).accessibilityIdentifier("bolt-project-status")
            }
        }
        .navigationTitle("Project")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Save project", action: save)
                    .accessibilityIdentifier("bolt-project-save")
                    .disabled(draft == nil)
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
            do {
                let url = try result.get()
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                if let draft {
                    let projects = try localProjectStore()
                    self.draft = try projects.attach(url, to: draft)
                    status = "File copied and project saved on this iPhone."
                }
            } catch {
                status = error.localizedDescription
            }
        }
        .quickLookPreview($preview)
        .onAppear {
            if draft == nil {
                do {
                    let projects = try localProjectStore()
                    draft = try projects.read(id)
                } catch {
                    status = error.localizedDescription
                }
            }
        }
    }

    private func field(_ key: WritableKeyPath<BoltLocalProject, String>) -> Binding<String> {
        Binding {
            draft?[keyPath: key] ?? ""
        } set: { value in
            draft?[keyPath: key] = value
            status = "Unsaved changes"
        }
    }

    private func addTask() {
        let title = newTask.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title.utf8.count <= 240, (draft?.tasks.count ?? 80) < 80 else {
            status = "Use a shorter task. Each project can have up to 80."
            return
        }
        draft?.tasks.append(.init(title: title))
        newTask = ""
        status = "Unsaved changes"
    }

    private func toggle(_ taskID: UUID) {
        guard let index = draft?.tasks.firstIndex(where: { $0.id == taskID }) else { return }
        draft?.tasks[index].isDone.toggle()
        status = "Unsaved changes"
    }

    private func save() {
        guard let draft else { return }
        do {
            let projects = try localProjectStore()
            self.draft = try projects.save(draft)
            status = "Project saved on this iPhone."
        } catch {
            status = error.localizedDescription
        }
    }

    private func showFile(_ item: BoltLocalProject.Attachment) {
        do {
            let projects = try localProjectStore()
            preview = try projects.fileURL(item, in: id)
        } catch {
            status = error.localizedDescription
        }
    }
}
