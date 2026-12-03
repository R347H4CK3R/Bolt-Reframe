import SwiftUI
import UIKit
import UniformTypeIdentifiers
import ImageIO
import PDFKit
import QuickLook

private enum BoltSpaceType: String, CaseIterable, Identifiable, Hashable {
    case all = "All", notes = "Notes", imported = "Text files", recent = "Recent imports"
    case documents = "PDFs", images = "Images", sheets = "CSV/TSV", sites = "Web links"
    case officeDocuments = "Documents", officeSheets = "Spreadsheets", officeSlides = "Slides"

    var id: Self { self }
    var icon: String {
        switch self {
        case .all: "tray.full"
        case .notes: "note.text"
        case .imported: "doc.text"
        case .recent: "clock"
        case .documents: "doc.richtext"
        case .images: "photo"
        case .sheets: "tablecells"
        case .sites: "link"
        case .officeDocuments: "doc.text"
        case .officeSheets: "tablecells"
        case .officeSlides: "rectangle.on.rectangle"
        }
    }

    init(_ kind: BoltSpaceFileKind) {
        switch kind {
        case .text: self = .imported
        case .pdf: self = .documents
        case .images: self = .images
        case .sheets: self = .sheets
        case .sites: self = .sites
        case .officeDocument: self = .officeDocuments
        case .officeSpreadsheet: self = .officeSheets
        case .officePresentation: self = .officeSlides
        }
    }
}

private struct BoltSpaceEntry: Identifiable, Hashable {
    let kind: BoltSpaceType
    let name: String
    var file: BoltSpaceImportedFile? = nil
    var id: String { file.map { kind.rawValue + ":" + $0.id.uuidString } ?? kind.rawValue + ":" + name }

    func text() throws -> String {
        switch kind {
        case .notes: return try Storage.desk().read(name)
        case .imported: return try ToolCore(folder: Storage.workspace()).text(name)
        default: throw BoltSpaceFileError.unsupported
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
    @State private var picker = false
    @State private var importing = false
    @State private var importStatus: String?
    @State private var pendingRemoval: BoltSpaceImportedFile?

    private static let importTypes: [UTType] = ["txt","md","pdf","png","jpg","jpeg","heic","heif","gif","csv","tsv","webloc","docx","xlsx","pptx","pages","numbers","key"]
        .compactMap { UTType(filenameExtension: $0) }

    private var visibleEntries: [BoltSpaceEntry] {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let found = entries.filter {
            (selectedType == .all || (selectedType == .recent ? $0.file != nil : $0.kind == selectedType))
                && (search.isEmpty || $0.name.localizedStandardContains(search))
        }
        if selectedType == .recent {
            return Array(found.sorted { ($0.file?.date ?? .distantPast) > ($1.file?.date ?? .distantPast) }.prefix(20))
        }
        return found
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                ScrollView(.horizontal) {
                    HStack(spacing: 12) {
                        ForEach(BoltSpaceType.allCases) { type in
                            Button(type.rawValue) { selectedType = type }
                                .buttonStyle(.borderless)
                                .fontWeight(selectedType == type ? .bold : .regular)
                                .accessibilityAddTraits(selectedType == type ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 3)
                }
                .scrollIndicators(.hidden)
                .accessibilityIdentifier("bolt-space-filter")
                Button("Import local file", systemImage: "plus", action: { picker = true })
                    .disabled(importing)
                    .accessibilityIdentifier("bolt-space-import")
                NavigationLink {
                    DeskScreen()
                } label: {
                    Label("Create a note in Desk", systemImage: "square.and.pencil")
                }
                if importing {
                    ProgressView("Copying into Bolt…")
                } else if let importStatus {
                    Text(importStatus).accessibilityIdentifier("bolt-space-import-status")
                }
                Text("Space keeps private copies up to 16 MiB each. It previews notes, text, PDFs, images, CSV/TSV, saved link text and supported Office/iWork files. If a format isn’t previewable on this iPhone, export it as PDF. These previews don’t edit documents or open their links.")
                    .font(.footnote).foregroundStyle(.secondary)
                Divider()
                Text("On this iPhone").font(.headline).accessibilityAddTraits(.isHeader)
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
                        }
                    }
                } else {
                    ForEach(visibleEntries) { entry in previewLink(entry) }
                }
            }
            .padding()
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
        .fileImporter(isPresented: $picker, allowedContentTypes: Self.importTypes, allowsMultipleSelection: false) { result in
            do { if let picked = try result.get().first { importFile(picked) } }
            catch { importStatus = "No file was added." }
        }
        .alert("Remove private copy?", isPresented: Binding(get: { pendingRemoval != nil },
            set: { if !$0 { pendingRemoval = nil } })) {
            Button("Cancel", role: .cancel) {}
            Button("Remove", role: .destructive) {
                guard let file = pendingRemoval else { return }
                do { try BoltSpaceFileStore.device().remove(file); importStatus = "Private copy removed."; load() }
                catch { importStatus = "Couldn’t remove that copy." }
            }
        } message: {
            Text("Space removes only Bolt’s copy. Your original file is unchanged.")
        }
    }

    private func previewLink(_ entry: BoltSpaceEntry) -> some View {
        Button { selectedPreview = entry } label: {
            Label {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: entry.name)
                    Text(entry.kind == .notes ? "Desk note" : entry.kind.rawValue)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: entry.kind.icon)
            }
            .padding(10)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .background(.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityIdentifier("bolt-space-item-\(entry.id)")
        .contextMenu {
            if let file = entry.file {
                Button(role: .destructive) {
                    pendingRemoval = file
                } label: {
                    Label("Remove private copy", systemImage: "trash")
                }
            }
        }
    }

    private func load() {
        var next: [BoltSpaceEntry] = []
        var failed = false
        do { next += try Storage.desk().notes().map { BoltSpaceEntry(kind: .notes, name: $0) } }
        catch { failed = true }
        do {
            next += try ToolCore(folder: Storage.workspace()).files().map {
                BoltSpaceEntry(kind: .imported, name: $0.lastPathComponent)
            }
        } catch { failed = true }
        do {
            next += try BoltSpaceFileStore.device().records().map {
                BoltSpaceEntry(kind: BoltSpaceType($0.kind), name: $0.name, file: $0)
            }
        } catch { failed = true }
        entries = next.sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
        loadIssue = failed
    }

    private func importFile(_ source: URL) {
        guard !importing else { return }
        importing = true
        importStatus = nil
        Task { @MainActor in
            defer { importing = false }
            do {
                _ = try await Task.detached(priority: .userInitiated) {
                    let scoped = source.startAccessingSecurityScopedResource()
                    defer { if scoped { source.stopAccessingSecurityScopedResource() } }
                    return try BoltSpaceFileStore.device().importFile(source)
                }.value
                selectedType = .all
                query = ""
                importStatus = "Private copy saved in Space."
                load()
            } catch let error as BoltSpaceFileError { importStatus = error.localizedDescription }
            catch { importStatus = "Space couldn’t read this file from Files." }
        }
    }
}

private struct BoltSpacePreview: View {
    let entry: BoltSpaceEntry
    @State private var content: String?
    @State private var image: UIImage?
    @State private var officeURL: URL?
    @State private var readFailed = false
    @State private var page = 0
    @State private var pageCount = 0

    var body: some View {
        Group {
            if let officeURL {
                VStack(spacing: 4) {
                    Text("Read-only preview. Document links won’t open.")
                        .font(.footnote)
                        .accessibilityIdentifier("bolt-space-office-ready")
                    BoltReadOnlyOfficePreview(url: officeURL)
                }
            } else {
                standardPreview
            }
        }
        .navigationTitle(entry.name)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: page) { load() }
    }

    private var standardPreview: some View {
        ScrollView {
            if let bodyText = content {
                Text(verbatim: bodyText)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            } else if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .accessibilityLabel(entry.kind == .documents ? "PDF page \(page + 1)" : entry.name)
                    .padding()
                if pageCount > 1 {
                    HStack {
                        Button("Previous page") { page -= 1 }.disabled(page <= 0)
                        Text("\(page + 1) of \(pageCount)")
                        Button("Next page") { page += 1 }.disabled(page + 1 >= pageCount)
                    }.padding()
                }
            } else if readFailed {
                Text("This local item is no longer available or can’t be previewed.")
                    .foregroundStyle(.secondary).padding()
            } else {
                ProgressView().padding()
            }
        }
    }

    private func load() {
        do {
            if let file = entry.file {
                let url = try BoltSpaceFileStore.device().localURL(file)
                switch file.kind {
                case .text, .sheets:
                    let handle = try FileHandle(forReadingFrom: url)
                    defer { try? handle.close() }
                    let bytes = try handle.read(upToCount: 128 * 1024 + 1) ?? Data()
                    let preview = String(decoding: bytes.prefix(128 * 1024), as: UTF8.self)
                    content = bytes.count > 128 * 1024 ? preview + "\n\n[Preview limited to 128 KB]" : preview
                case .sites: content = try BoltSpaceFileStore.bookmarkText(at: url)
                case .images:
                    guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
                          let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                            kCGImageSourceCreateThumbnailFromImageAlways: true,
                            kCGImageSourceCreateThumbnailWithTransform: true,
                            kCGImageSourceThumbnailMaxPixelSize: 1600
                          ] as CFDictionary) else { throw BoltSpaceFileError.unsafe }
                    image = UIImage(cgImage: thumb)
                case .officeDocument, .officeSpreadsheet, .officePresentation:
                    guard QLPreviewController.canPreview(url as NSURL) else { throw BoltSpaceFileError.invalidOffice }
                    officeURL = url
                case .pdf:
                    guard let doc = PDFDocument(url: url), !doc.isLocked,
                          let pdfPage = doc.page(at: page) else { throw BoltSpaceFileError.invalidPDF }
                    pageCount = min(doc.pageCount, 40)
                    image = pdfPage.thumbnail(of: CGSize(width: 1100, height: 1400), for: .mediaBox)
                }
            } else {
                content = try entry.text()
            }
            readFailed = false
        } catch { image = nil; officeURL = nil; readFailed = true }
    }
}
