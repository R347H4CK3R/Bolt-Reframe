import SwiftUI
import UniformTypeIdentifiers

struct BoltChatFile: FileDocument {
    static let readableContentTypes: [UTType] = [.plainText]
    let text: String

    init(text: String) { self.text = text }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents,
              let text = String(data: data, encoding: .utf8) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.text = text
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

struct ChatExportDraft: Identifiable {
    let id = UUID()
    let document: BoltChatFile
}

struct BoltChatExportView: View {
    let document: BoltChatFile
    @Environment(\.dismiss) private var dismiss
    @State private var showFiles = false
    @State private var status: String?

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("Plain text (.txt). Keep a copy or share it from Files.")
                    .font(.subheadline).foregroundStyle(.secondary)
                ScrollView {
                    Text(String(document.text.prefix(4_000)))
                        .font(.body)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("bolt-export-preview")
                }
                if document.text.count > 4_000 {
                    Text("Preview shortened. Your export includes the full chat.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Button("Save to Files", systemImage: "folder") { showFiles = true }
                    .buttonStyle(.borderedProminent)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("bolt-export-save-files")
                if let status { Text(status).font(.footnote) }
            }
            .padding()
            .navigationTitle("Export chat")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } }
            .fileExporter(isPresented: $showFiles, document: document,
                          contentType: .plainText, defaultFilename: "Bolt Chat") { result in
                switch result {
                case .success: status = "Chat saved to Files."
                case .failure(let error): status = "Could not save: \(error.localizedDescription)"
                }
            }
        }
    }
}
