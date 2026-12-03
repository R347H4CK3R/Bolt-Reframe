import Foundation

/// The caller supplies only locally bundled, human-reviewed metadata. The
/// decoder validates its shape and pinned identities, not its provenance.
struct BoltV4CatalogPresentation {
    typealias Entry = BoltModelCatalogPolicy.Entry
    let entries: [Entry]
    let freeStorageBytes: Int64?
    let availableMemoryBudgetBytes: Int64?

    init(bundledData: Data, freeStorageBytes: Int64? = nil,
         availableMemoryBudgetBytes: Int64? = nil) throws {
        entries = try BoltModelCatalogPolicy.loadReviewedCatalog(bundledData)
        self.freeStorageBytes = freeStorageBytes.flatMap { $0 >= 0 ? $0 : nil }
        self.availableMemoryBudgetBytes = availableMemoryBudgetBytes.flatMap { $0 >= 0 ? $0 : nil }
    }

    enum BudgetStatus: Equatable {
        case unknown, belowBudget, meetsEstimate
    }

    func matching(_ query: String) -> [Entry] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard term.utf8.count <= 256 else { return [] }
        return entries.filter { $0.matches(term) }
    }

    func requiredImportStorage(for entry: Entry) -> Int64 {
        2 * entry.byteCount + BoltModelCatalogPolicy.importReserveBytes
    }

    func storageStatus(for entry: Entry) -> BudgetStatus {
        guard let freeStorageBytes else { return .unknown }
        return freeStorageBytes < requiredImportStorage(for: entry) ? .belowBudget : .meetsEstimate
    }

    func memoryStatus(for entry: Entry) -> BudgetStatus {
        guard let availableMemoryBudgetBytes else { return .unknown }
        return availableMemoryBudgetBytes < entry.estimatedMemoryBytes ? .belowBudget : .meetsEstimate
    }

    static func size(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .decimal
        return formatter.string(fromByteCount: bytes)
    }
}

#if canImport(SwiftUI)
import SwiftUI

/// Uses only the build's local, reviewed JSON. Missing or invalid data is never fetched.
struct BoltV4BundledModelCatalog: View {
    private let catalog: BoltV4CatalogPresentation? = {
        guard let url = Bundle.main.url(forResource: "reviewed-models", withExtension: "json"),
              url.isFileURL,
              let data = try? Data(contentsOf: url) else { return nil }
        return try? BoltV4CatalogPresentation(bundledData: data)
    }()

    var body: some View {
        if let catalog {
            BoltV4ModelCatalogScreen(catalog: catalog)
        } else {
            ContentUnavailableView("Catalog unavailable", systemImage: "cpu",
                                   description: Text("The bundled model catalog is missing or invalid."))
                .navigationTitle("Models")
        }
    }
}

/// Read-only presentation. The host may embed this in its existing navigation.
struct BoltV4ModelCatalogScreen: View {
    let catalog: BoltV4CatalogPresentation
    @State private var query = ""

    var body: some View {
        List {
            Section {
                if catalog.entries.isEmpty {
                    Text("No reviewed entries are bundled.").foregroundStyle(.secondary)
                } else if catalog.matching(query).isEmpty {
                    Text("No matching models.").foregroundStyle(.secondary)
                } else {
                    ForEach(catalog.matching(query)) { entry in
                        NavigationLink {
                            details(entry)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(verbatim: entry.title).font(.headline)
                                Text(verbatim: "\(entry.quantization.rawValue) · \(entry.license.rawValue) · \(BoltV4CatalogPresentation.size(entry.byteCount))")
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityIdentifier("bolt-v4-model-\(entry.id)")
                    }
                }
            } header: {
                Text("Reviewed local catalog")
            } footer: {
                Text("Nothing is downloaded from this screen. Any future download requires your explicit approval for the exact file and publisher before making a network request.")
            }
        }
        .navigationTitle("Models")
        .searchable(text: $query, prompt: "Search models")
    }

    private func details(_ entry: BoltV4CatalogPresentation.Entry) -> some View {
        Form {
            Section("Model") {
                Text(verbatim: entry.summary)
                LabeledContent("Publisher", value: entry.publisher)
                LabeledContent("Quantization", value: entry.quantization.rawValue)
                LabeledContent("Catalog planning context", value: entry.contextTokens.formatted())
                LabeledContent("License", value: entry.license.rawValue)
                    .accessibilityIdentifier("bolt-v4-model-license")
                LabeledContent("File size") {
                    Text("\(entry.byteCount.formatted()) bytes")
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("bolt-v4-model-stock-size")
                Text("Nothing is downloaded from this screen. Any future download requires your explicit approval for the exact file and publisher before a network request.")
                    .font(.footnote)
                    .accessibilityIdentifier("bolt-v4-model-read-only-consent")
            }
            Section {
                LabeledContent("Temporary storage required",
                               value: BoltV4CatalogPresentation.size(catalog.requiredImportStorage(for: entry)))
                LabeledContent("Storage check", value: status(catalog.storageStatus(for: entry)))
                LabeledContent("Estimated memory",
                               value: BoltV4CatalogPresentation.size(entry.estimatedMemoryBytes))
                LabeledContent("Memory budget check", value: status(catalog.memoryStatus(for: entry)))
            } header: {
                Text("Device estimates")
            } footer: {
                Text("Device inference is not verified here. The memory and context figures are conservative planning values, not measurements on your device. Meeting the estimates does not guarantee the model will run.")
            }
            Section("Pinned notice and file identity") {
                LabeledContent("Qwen license notice") {
                    Text(verbatim: entry.licenseURL.absoluteString).textSelection(.enabled)
                }
                LabeledContent("File", value: entry.filename)
                LabeledContent("Revision") {
                    Text(verbatim: entry.revision).textSelection(.enabled)
                }
                LabeledContent("SHA-256") {
                    Text(verbatim: entry.sha256).textSelection(.enabled)
                }
            }
        }
        .navigationTitle(entry.title)
    }

    private func status(_ status: BoltV4CatalogPresentation.BudgetStatus) -> String {
        switch status {
        case .unknown: "Not checked"
        case .belowBudget: "Below estimated requirement"
        case .meetsEstimate: "Meets estimate"
        }
    }
}
#endif
