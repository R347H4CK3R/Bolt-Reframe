import SwiftUI
import UIKit
import UniformTypeIdentifiers

@MainActor
struct BoltStoryboardView: View {
    @Binding var board: BoltStoryboard
    @Environment(\.dismiss) private var dismiss
    @State private var player: Task<Void, Never>?
    @State private var preview: UIImage?
    @State private var nowPlaying: UUID?
    @State private var exportFile: BoardSheetFile?
    @State private var showExport = false
    @State private var error: String?
    @State private var movieFormat: BoltMoviePlan.Format = .wide
    @State private var movieTask: Task<Void, Never>?
    @State private var movieProgress = 0.0
    @State private var movieReceipt: MovieReceipt?

    private struct MovieReceipt {
        let file: URL
        let source: BoltStoryboard
        let format: BoltMoviePlan.Format
    }

    private var currentMovieURL: URL? {
        guard let movieReceipt, movieReceipt.source == board, movieReceipt.format == movieFormat else { return nil }
        return movieReceipt.file
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Storyboard").font(.largeTitle.weight(.heavy))
                        .accessibilityAddTraits(.isHeader)
                    Text("\(board.shots.count) of 6 shots • \(board.seconds)s still-image sequence")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .accessibilityIdentifier("bolt-storyboard-summary")
                    Text("Preview your scene order or export a contact sheet. This is not generated video.")
                        .font(.footnote).foregroundStyle(.secondary)
                    HStack {
                        Button(player == nil ? "Play preview" : "Stop", systemImage: player == nil ? "play.fill" : "stop.fill") {
                            if player == nil { play() } else { stop() }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(board.shots.isEmpty)
                        Button("Export sheet", systemImage: "square.and.arrow.up") { export() }
                            .buttonStyle(.bordered)
                            .disabled(board.shots.isEmpty || player != nil)
                    }
                    if let preview {
                        Image(uiImage: preview).resizable().scaledToFit()
                            .clipShape(.rect(cornerRadius: 14)).accessibilityLabel("Storyboard shot preview")
                    }
                    if let error { Text(error).foregroundStyle(.orange).font(.footnote) }
                }
                Section("Make a clip") {
                    Picker("Layout", selection: $movieFormat) {
                        ForEach(BoltMoviePlan.Format.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .disabled(movieTask != nil)
                    .accessibilityIdentifier("bolt-mp4-layout")
                    if let movieTask {
                        ProgressView("Encoding MP4", value: movieProgress)
                        Button("Cancel MP4 export", role: .cancel) { movieTask.cancel() }
                    } else {
                        Button("Render MP4", systemImage: "film") { renderMovie() }
                            .disabled(board.shots.isEmpty || player != nil)
                            .accessibilityIdentifier("bolt-render-mp4")
                    }
                    if let movieURL = currentMovieURL {
                        ShareLink(item: movieURL) { Label("Share MP4", systemImage: "square.and.arrow.up") }
                            .accessibilityIdentifier("bolt-share-mp4")
                    }
                    Text("A silent video made by moving the camera over your stills. Not AI-generated motion.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("Shots") {
                    if board.shots.isEmpty {
                        Text("Go back to Image Studio, create an image, and tap Add to storyboard.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(Array(board.shots.enumerated()), id: \.element.id) { number, shot in
                        shotRow(number, shot)
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onDisappear {
                stop()
                movieTask?.cancel()
                discardMovie()
            }
            .onChange(of: board) { _, _ in discardMovie() }
            .onChange(of: movieFormat) { _, _ in discardMovie() }
            .fileExporter(isPresented: $showExport, document: exportFile,
                          contentType: .png, defaultFilename: "Bolt Storyboard") { result in
                exportFile = nil
                if case .failure(let failure) = result { error = failure.localizedDescription }
            }
        }
    }

    private func shotRow(_ number: Int, _ shot: BoltStoryboard.Shot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Shot \(number + 1)").font(.headline)
                .foregroundStyle(nowPlaying == shot.id ? Color.mint : .primary)
            Text(shot.prompt).lineLimit(2)
            Stepper("\(shot.seconds) seconds", value: Binding(
                get: { board.shots.first(where: { $0.id == shot.id })?.seconds ?? shot.seconds },
                set: { board.duration(shot.id, seconds: $0) }
            ), in: 1...6)
            .disabled(player != nil || movieTask != nil)
            HStack {
                Button("Earlier", systemImage: "arrow.up") { board.move(shot.id, by: -1) }.disabled(number == 0)
                Button("Later", systemImage: "arrow.down") { board.move(shot.id, by: 1) }.disabled(number + 1 == board.shots.count)
                Spacer()
                Button(role: .destructive) { board.remove(shot.id) } label: { Image(systemName: "trash") }
                    .accessibilityLabel("Remove shot \(number + 1)")
            }
            .buttonStyle(.borderless).disabled(player != nil || movieTask != nil)
        }
    }

    private func scene(_ shot: BoltStoryboard.Shot) -> BoltStudioScene {
        BoltStudioScene.make(prompt: shot.prompt, preset: .init(rawValue: shot.preset) ?? .automatic,
                             palette: .init(rawValue: shot.palette) ?? .automatic, variation: shot.variation)
    }

    private func play() {
        let shots = board.shots
        guard !shots.isEmpty, player == nil else { return }
        player = Task { @MainActor in
            for shot in shots {
                guard !Task.isCancelled else { return }
                nowPlaying = shot.id
                preview = scene(shot).png()
                do { try await Task.sleep(for: .seconds(shot.seconds)) }
                catch { return }
            }
            player = nil
            nowPlaying = nil
        }
    }

    private func stop() {
        player?.cancel()
        player = nil
        nowPlaying = nil
    }

    private func renderMovie() {
        guard movieTask == nil else { return }
        let source = board
        let format = movieFormat
        let shots = source.shots
        do {
            let plan = try BoltMoviePlan(durations: shots.map(\.seconds), format: format)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("Bolt-Storyboard-\(UUID().uuidString).mp4")
            discardMovie()
            movieProgress = 0
            error = nil
            movieTask = Task { @MainActor in
                defer { movieTask = nil }
                do {
                    try await BoltStoryboardMovie.write(plan, to: url, image: { index in
                        scene(shots[index]).png().cgImage
                    }, progress: { movieProgress = $0 })
                    guard !Task.isCancelled, source == board, format == movieFormat else {
                        try? FileManager.default.removeItem(at: url)
                        return
                    }
                    movieReceipt = MovieReceipt(file: url, source: source, format: format)
                } catch is CancellationError {
                    error = "Video export cancelled."
                } catch let failure {
                    error = failure.localizedDescription
                }
            }
        } catch let failure {
            error = failure.localizedDescription
        }
    }

    private func discardMovie() {
        if let movieReceipt { try? FileManager.default.removeItem(at: movieReceipt.file) }
        movieReceipt = nil
    }

    private func export() {
        let shots = board.shots
        guard !shots.isEmpty else { return }
        let unit = 340
        let width = 716
        let height = 96 + ((shots.count + 1) / 2) * 374
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let bitmap = UIGraphicsImageRenderer(size: CGSize(width: CGFloat(width), height: CGFloat(height)), format: format).image { context in
            UIColor(red: 0.05, green: 0.08, blue: 0.14, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
            let white: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 25, weight: .bold), .foregroundColor: UIColor.white]
            let label: [NSAttributedString.Key: Any] = [.font: UIFont.monospacedSystemFont(ofSize: 15, weight: .medium), .foregroundColor: UIColor.white]
            ("Bolt storyboard" as NSString).draw(at: CGPoint(x: 12, y: 16), withAttributes: white)
            ("\(shots.count) frames · \(board.seconds) seconds" as NSString).draw(at: CGPoint(x: 12, y: 51), withAttributes: label)
            for (index, shot) in shots.enumerated() {
                let x = 12 + (index % 2) * (unit + 12)
                let y = 88 + (index / 2) * 374
                scene(shot).png().draw(in: CGRect(x: CGFloat(x), y: CGFloat(y), width: CGFloat(unit), height: CGFloat(unit)))
                ("Shot \(index + 1) · \(shot.seconds)s · \(shot.preset)" as NSString)
                    .draw(at: CGPoint(x: CGFloat(x), y: CGFloat(y + unit + 8)), withAttributes: label)
            }
        }
        guard let bytes = bitmap.pngData() else { error = "Could not create the contact sheet."; return }
        error = nil
        exportFile = BoardSheetFile(data: bytes)
        showExport = true
    }
}

private struct BoardSheetFile: FileDocument {
    static let readableContentTypes: [UTType] = [.png]
    let data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.data = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
