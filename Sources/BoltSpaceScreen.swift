import SwiftUI

private enum BoltSpaceType: String, CaseIterable, Identifiable, Hashable {
    case all = "All"
    case notes = "Notes"
    case imported = "Text files"
    var id: Self { self }

    var icon: String {
        switch self {
        case .notes: "note.text"
        case .imported: "doc.text"
        case .all: "tray.full"
        }
    }
}

private struct BoltSpaceEntry: Identifiable, Hashable {
    let kind: BoltSpaceType
    let name: String
    var id: String { kind.rawValue + ":" + name }

    func text() throws -> String {
        switch kind {
        case .notes: return try Storage.desk().read(name)
        case .imported: return try ToolCore(folder: Storage.workspace()).text(name)
        case .all: throw OneKitError.message("Choose a file or note to preview.")
        }
    }
}

struct BoltSpaceScreen: View {
    @State private var entries: [BoltSpaceEntry] = []
    @State private var selectedType: BoltSpaceType = .all
    @State private var query = ""
    @State private var showsGrid = false
    @State private var selectedPreview: BoltSpaceEntry?
    @State private var loadIssue = false

    private var visibleEntries: [BoltSpaceEntry] {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return entries.filter {
            (selectedType == .all || $0.kind == selectedType)
                && (search.isEmpty || $0.name.localizedStandardContains(search))
        }
    }

    var body: some View {
        List {
            Section {
                Picker("Content type", selection: $selectedType) {
                    ForEach(BoltSpaceType.allCases) { type in
                        Text(type.rawValue).tag(type)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("bolt-space-filter")
                NavigationLink {
                    DeskScreen()
                } label: {
                    Label("Create a note in Desk", systemImage: "square.and.pencil")
                }
            } footer: {
                Text("Only local Desk notes and text files imported into Bolt appear here. In Bolt’s Tools and setup menu, use Import text files to add files. Slides, images and sites aren't indexed here.")
            }
            Section("On this iPhone") {
                if loadIssue {
                    Text("Some local items couldn’t be read. Pull down to try again.")
                        .foregroundStyle(.secondary)
                }
                if visibleEntries.isEmpty && !loadIssue {
                    Text(entries.isEmpty ? "No local items yet." : "No items match these filters.")
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("bolt-space-empty")
                } else if showsGrid {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 128))], spacing: 10) {
                        ForEach(visibleEntries) { entry in
                            previewLink(entry)
                                .padding(8)
                                .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                                .background(.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                } else {
                    ForEach(visibleEntries) { entry in previewLink(entry) }
                }
            }
        }
        .navigationTitle("Space")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $selectedPreview) { BoltSpacePreview(entry: $0) }
        .searchable(text: $query, prompt: "Search local items")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(showsGrid ? "List view" : "Grid view",
                       systemImage: showsGrid ? "list.bullet" : "square.grid.2x2") {
                    showsGrid.toggle()
                }
                .accessibilityLabel(showsGrid ? "List view" : "Grid view")
                .accessibilityIdentifier("bolt-space-layout")
            }
        }
        .onAppear { load() }
        .refreshable { load() }
    }

    private func previewLink(_ entry: BoltSpaceEntry) -> some View {
        Button {
            selectedPreview = entry
        } label: {
            Label {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: entry.name)
                    Text(entry.kind == .notes ? "Desk note" : "Imported file")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: entry.kind.icon)
            }
        }
        .buttonStyle(.borderless)
        .accessibilityIdentifier("bolt-space-item-\(entry.id)")
    }

    private func load() {
        var next: [BoltSpaceEntry] = []
        var failed = false
        do {
            next += try Storage.desk().notes().map { BoltSpaceEntry(kind: .notes, name: $0) }
        } catch { failed = true }
        do {
            next += try ToolCore(folder: Storage.workspace()).files().map {
                BoltSpaceEntry(kind: .imported, name: $0.lastPathComponent)
            }
        } catch { failed = true }
        entries = next.sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
        loadIssue = failed
    }
}

private struct BoltSpacePreview: View {
    let entry: BoltSpaceEntry
    @State private var content: String?
    @State private var readFailed = false

    var body: some View {
        ScrollView {
            if let bodyText = content {
                Text(verbatim: bodyText)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            } else if readFailed {
                Text("This local item is no longer available or can’t be opened.")
                    .foregroundStyle(.secondary)
                    .padding()
            } else {
                ProgressView().padding()
            }
        }
        .navigationTitle(entry.name)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: entry.id) {
            do { content = try entry.text() }
            catch { readFailed = true }
        }
    }
}
