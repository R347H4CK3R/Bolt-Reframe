import SwiftUI
import UniformTypeIdentifiers
import UIKit

@MainActor
struct BoltPhotoScreen: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var choosing = false
    @State private var folder: URL?
    @State private var prompt = ""
    @State private var seed = "42"
    @State private var job: Task<Void, Never>?
    @State private var activeID: UUID?
    @State private var status = "Choose a local Core ML model folder to begin."
    @State private var progress = 0.0
    @State private var result: UIImage?
    @State private var output: URL?

    var body: some View {
        Form {
            Section("On-device AI photo") {
                Button("Choose model folder", systemImage: "folder") { choosing = true }
                    .disabled(job != nil)
                    .accessibilityIdentifier("bolt-photo-choose-model")
                if let folder { LabeledContent("Selected model", value: folder.lastPathComponent) }
                Link("Compatible model details", destination: URL(string: "https://huggingface.co/apple/coreml-stable-diffusion-2-base-palettized")!)
                Text("Use the extracted 6-bit Core ML model folder, not the ZIP. Bolt does not download it for you.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section("Generate") {
                TextField("Describe the image", text: $prompt, axis: .vertical)
                    .lineLimit(3...5).disabled(job != nil)
                TextField("Seed", text: $seed).keyboardType(.numberPad).disabled(job != nil)
                if let job {
                    ProgressView("Generating", value: progress)
                    Button("Cancel generation", role: .cancel) { job.cancel() }
                } else {
                    Button("Generate photo", systemImage: "sparkles") { generate() }
                        .disabled(folder == nil || prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || UInt32(seed) == nil)
                        .accessibilityIdentifier("bolt-photo-generate")
                }
                Text(status).font(.footnote).foregroundStyle(.secondary)
                    .accessibilityIdentifier("bolt-photo-status")
            }
            if let result, let output {
                Section("Result") {
                    Image(uiImage: result).resizable().scaledToFit()
                        .accessibilityLabel("Locally generated image")
                    ShareLink(item: output) { Label("Share PNG", systemImage: "square.and.arrow.up") }
                }
            }
        }
        .navigationTitle("AI Photo")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.folder]) { choice in
            do {
                let url = try choice.get()
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                _ = try BoltPhotoPack.inspect(url)
                folder = url
                status = "Model folder selected. Ready for a prompt."
            } catch {
                status = error.localizedDescription
            }
        }
        .onChange(of: scenePhase) { _, new in if new == .background { job?.cancel() } }
        .onDisappear { job?.cancel(); removeOutput() }
    }

    private func generate() {
        guard job == nil, let folder, let value = UInt32(seed) else { return }
        let text = prompt
        let id = UUID()
        removeOutput()
        progress = 0
        status = "Loading the photo model. Chat will wait."
        activeID = id
        job = Task { @MainActor in
            defer { activeID = nil; job = nil }
            do {
                let data = try await LocalModel.shared.studioPhoto(folder: folder, prompt: text, seed: value) { current, total in
                    Task { @MainActor in
                        guard activeID == id, total > 0 else { return }
                        progress = min(1, Double(current) / Double(total))
                        status = "Generating step \(current) of \(total)."
                    }
                }
                try Task.checkCancellation()
                guard let picture = UIImage(data: data) else { throw BoltNativePhoto.Failure.png }
                let file = FileManager.default.temporaryDirectory.appendingPathComponent("Bolt-Photo-\(id.uuidString).png")
                try data.write(to: file, options: [.atomic, .completeFileProtection])
                result = picture
                output = file
                status = "Image created on this device. Use Share PNG to keep a copy."
            } catch is CancellationError {
                status = "Generation cancelled."
            } catch {
                status = error.localizedDescription
            }
        }
    }

    private func removeOutput() {
        if let output { try? FileManager.default.removeItem(at: output) }
        output = nil
        result = nil
    }
}
