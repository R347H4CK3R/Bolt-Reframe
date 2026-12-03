import SwiftUI
import UniformTypeIdentifiers
import UIKit
import ImagePlayground
import ImageIO

@MainActor
struct BoltPhotoScreen: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var showSystemPhoto = false
    @State private var systemPhotoRequest: UUID?
    @State private var systemPhotoPrompt = ""
    @State private var fromImagePlayground = false
    private static let maxSystemImageBytes = 16 * 1024 * 1024
    @State private var choosing = false
    @EnvironmentObject private var network: BoltNetwork
    @State private var folder: URL?
    @State private var selectedBundle = false
    @State private var prompt = ""
    @State private var avoid = ""
    @State private var quality: BoltPhotoOptions.Quality = .balanced
    @State private var seed = "42"
    @State private var job: Task<Void, Never>?
    @State private var activeID: UUID?
    @State private var status = "Choose a local Core ML model folder to begin."
    @State private var progress = 0.0
    @State private var result: UIImage?
    @State private var output: URL?
    @State private var clipTask: Task<Void, Never>?
    @State private var clipProgress = 0.0
    @State private var clipURL: URL?
    @State private var clipFormat: BoltMoviePlan.Format = .square
    @State private var clipSeconds = 3

    private var photoOptions: BoltPhotoOptions? {
        BoltPhotoOptions(prompt:prompt, avoid:avoid, seed:seed, quality:quality)
    }

    var body: some View {
        Form {
            if #available(iOS 18.1, *) {
                BoltSystemPhotoSection(
                    mode: network.mode, busy: job != nil || clipTask != nil, prompt: systemPhotoPrompt,
                    presenting: $showSystemPhoto, open: requestSystemPhoto,
                    completed: receiveSystemPhoto, cancelled: cancelSystemPhoto
                )
            }
            Section("Local Core ML model") {
                Button("Choose model folder", systemImage: "folder") { choosing = true }
                    .disabled(job != nil)
                    .accessibilityIdentifier("bolt-photo-choose-model")
                if let folder {
                    LabeledContent("Selected model", value: selectedBundle ? "Included offline model" : folder.lastPathComponent)
                }
                if !selectedBundle, let pack = BoltPhotoPack.bundled() {
                    Button("Use included model", systemImage: "cube.box") { selectBundle(pack) }
                        .disabled(job != nil)
                }
                if network.mode == .auto,
                   let info = URL(string: "https://huggingface.co/apple/coreml-stable-diffusion-v1-5-palettized") {
                    Link("Compatible model details", destination: info)
                }
                Text(selectedBundle
                     ? "Ready offline. You can still choose a different compatible Core ML folder."
                     : "Choose an extracted compatible Core ML folder, not its ZIP. Models stay on this iPhone.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section("Generate") {
                TextField("Describe the image", text: $prompt, axis: .vertical)
                    .lineLimit(3...5).disabled(job != nil)
                TextField("What to avoid (optional)", text:$avoid, axis:.vertical)
                    .lineLimit(1...3).disabled(job != nil)
                    .accessibilityIdentifier("bolt-photo-avoid")
                Picker("Quality", selection:$quality) {
                    ForEach(BoltPhotoOptions.Quality.allCases) { Text($0.rawValue).tag($0) }
                }.disabled(job != nil)
                    .accessibilityIdentifier("bolt-photo-quality")
                Text("Bolt checks this model’s token limit before rendering, so it won’t cut off part of your prompt.")
                    .font(.footnote).foregroundStyle(.secondary)
                TextField("Seed", text: $seed).keyboardType(.numberPad).disabled(job != nil)
                Button("New random seed", systemImage:"dice") {
                    seed = String(UInt32.random(in:UInt32.min...UInt32.max))
                }.disabled(job != nil)
                if !prompt.isEmpty && photoOptions == nil {
                    Text("Use a nonblank prompt and a seed from 0 to 4,294,967,295.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if let job {
                    ProgressView("Generating", value: progress)
                    Button("Cancel generation", role: .cancel) { job.cancel() }
                } else {
                    Button("Generate photo", systemImage: "sparkles") { generate() }
                        .disabled(folder == nil || photoOptions == nil || clipTask != nil)
                        .accessibilityIdentifier("bolt-photo-generate")
                }
                Text(status).font(.footnote).foregroundStyle(.secondary)
                    .accessibilityIdentifier("bolt-photo-status")
            }
            if let result, let output {
                Section("Result") {
                    Image(uiImage: result).resizable().scaledToFit()
                        .accessibilityLabel(fromImagePlayground ? "Image from Apple Image Playground" : "Locally generated image")
                    ShareLink(item: output) { Label("Share PNG", systemImage: "square.and.arrow.up") }
                    Picker("Clip layout", selection:$clipFormat) {
                        ForEach(BoltMoviePlan.Format.allCases) { Text($0.rawValue).tag($0) }
                    }.disabled(clipTask != nil || job != nil)
                    Stepper("Clip duration: \(clipSeconds) seconds", value:$clipSeconds, in:1...6)
                        .disabled(clipTask != nil || job != nil)
                    if let clipTask {
                        ProgressView("Encoding MP4",value:clipProgress)
                        Button("Cancel clip",role:.cancel) { clipTask.cancel() }
                    } else {
                        Button("Make MP4 from this photo",systemImage:"film") { makeClip() }
                            .disabled(job != nil)
                    }
                    if let clipURL {
                        ShareLink(item:clipURL) { Label("Share MP4",systemImage:"square.and.arrow.up") }
                    }
                    Text("Adds a camera move to this AI-generated photo. Not AI-generated motion.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("AI Photo")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard folder == nil, let pack = BoltPhotoPack.bundled() else { return }
            selectBundle(pack)
        }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.folder]) { choice in
            do {
                let url = try choice.get()
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                _ = try BoltPhotoPack.inspect(url)
                folder = url
                selectedBundle = false
                status = "Model folder selected. Ready for a prompt."
            } catch {
                status = error.localizedDescription
            }
        }
        .onChange(of: network.mode) { _, mode in
            if mode == .offline { cancelSystemPhoto() }
        }
        .onChange(of: scenePhase) { _, new in if new == .background { job?.cancel(); clipTask?.cancel() } }
        .onChange(of:clipFormat) { _, _ in removeClip() }
        .onChange(of:clipSeconds) { _, _ in removeClip() }
        .onDisappear { job?.cancel(); clipTask?.cancel(); removeOutput() }
    }

    private func requestSystemPhoto() {
        guard network.mode == .auto, job == nil, clipTask == nil else { return }
        let clean = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.utf8.count <= 1000 else {
            status = "Enter a short description before opening Image Playground."
            return
        }
        systemPhotoPrompt = clean
        systemPhotoRequest = UUID()
        showSystemPhoto = true
    }

    private func cancelSystemPhoto() {
        systemPhotoRequest = nil
        systemPhotoPrompt = ""
        showSystemPhoto = false
    }

    private func receiveSystemPhoto(_ url: URL) {
        guard systemPhotoRequest != nil, network.mode == .auto else { return }
        systemPhotoRequest = nil
        systemPhotoPrompt = ""
        do {
            guard url.isFileURL,
                  let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                  size > 0, size <= Self.maxSystemImageBytes,
                  let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let pixels = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 2048
                  ] as CFDictionary) else { throw BoltNativePhoto.Failure.png }
            let picture = UIImage(cgImage: pixels)
            guard let data = picture.pngData(), data.count <= Self.maxSystemImageBytes else {
                throw BoltNativePhoto.Failure.png
            }
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("Bolt-ImagePlayground-" + UUID().uuidString + ".png")
            try data.write(to: file, options: [.atomic, .completeFileProtection])
            removeOutput()
            result = picture
            output = file
            fromImagePlayground = true
            status = "Image Playground returned an image. Use Share PNG to keep a copy."
        } catch {
            status = "The image from Image Playground could not be opened. The earlier result was kept."
        }
    }

    private func selectBundle(_ pack: BoltPhotoPack) {
        guard job == nil else { return }
        folder = pack.root
        selectedBundle = true
        status = "Included model selected. Ready offline."
    }

    private func generate() {
        guard job == nil, let folder, let options = photoOptions else { return }
        let id = UUID()
        progress = 0
        status = "Loading the photo model. Chat will wait."
        activeID = id
        job = Task { @MainActor in
            defer { activeID = nil; job = nil }
            do {
                let data = try await LocalModel.shared.studioPhoto(folder: folder, options: options) { current, total in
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
                removeOutput()
                result = picture
                output = file
                fromImagePlayground = false
                status = "Image created on this device. Use Share PNG to keep a copy."
            } catch is CancellationError {
                status = "Generation cancelled."
            } catch {
                status = error.localizedDescription
            }
        }
    }

    private func makeClip() {
        guard clipTask == nil, job == nil, let still = result?.cgImage else { return }
        let duration=clipSeconds
        let format=clipFormat
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("Bolt-AI-Photo-Clip-\(UUID().uuidString).mp4")
        removeClip()
        clipProgress = 0
        clipTask = Task { @MainActor in
            defer { clipTask = nil }
            do {
                let plan = try BoltMoviePlan(durations:[duration],format:format)
                try await BoltStoryboardMovie.write(plan,to:file,image:{ _ in still },progress:{ clipProgress = $0 })
                try Task.checkCancellation()
                clipURL = file
                status = "Clip created from the AI photo. Share MP4 to keep it."
            } catch {
                try? FileManager.default.removeItem(at: file)
                status = error is CancellationError ? "Clip export cancelled." : error.localizedDescription
            }
        }
    }

    private func removeClip() {
        if let clipURL { try? FileManager.default.removeItem(at:clipURL) }
        clipURL = nil
    }

    private func removeOutput() {
        removeClip()
        if let output { try? FileManager.default.removeItem(at: output) }
        output = nil
        result = nil
    }
}

@available(iOS 18.1, *)
@MainActor
private struct BoltSystemPhotoSection: View {
    let mode: BoltConnectionMode
    let busy: Bool
    let prompt: String
    @Binding var presenting: Bool
    let open: () -> Void
    let completed: (URL) -> Void
    let cancelled: () -> Void
    @Environment(\.supportsImagePlayground) private var supportsImagePlayground

    var body: some View {
        Section("Apple Image Playground") {
            let offerSystemPhoto = supportsImagePlayground && mode == .auto
            Button("Open Image Playground", systemImage: "sparkles.rectangle.stack", action: open)
                .disabled(!offerSystemPhoto || busy)
                .accessibilityIdentifier("bolt-photo-open-image-playground")
            if mode == .offline {
                Text("Offline keeps Image Playground off. A compatible Core ML pack can still render locally.")
            } else if !supportsImagePlayground {
                Text("Image Playground is unavailable on this device or in its current settings.")
            } else {
                Text("Opens Apple’s image creation sheet using only the description above. You choose the style and whether to keep an image. Apple’s settings and service limits apply.")
            }
        }
        .imagePlaygroundSheet(isPresented: $presenting, concept: prompt, sourceImage: nil,
            onCompletion: completed, onCancellation: cancelled)
    }
}
