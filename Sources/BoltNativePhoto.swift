import CoreML
import Foundation
import ImageIO
import StableDiffusion
import UniformTypeIdentifiers

enum BoltNativePhoto {
    enum Failure: LocalizedError {
        case promptTokenizer
        case promptBudget(label: String, actual: Int, maximum: Int)
        case safetyUnavailable, noImage, png
        var errorDescription: String? {
            switch self {
            case .promptTokenizer: "Bolt couldn’t read this photo model’s tokenizer or prompt capacity."
            case let .promptBudget(label, actual, maximum): "\(label) uses \(actual) model tokens. This pack supports \(maximum). Shorten that field; nothing was discarded."
            case .safetyUnavailable: "This photo pack does not provide the required image checker."
            case .noImage: "The model did not return an approved 512 × 512 image."
            case .png: "Could not encode the generated image."
            }
        }
    }

    static func makePNG(folder: URL, options: BoltPhotoOptions,
                        progress: @Sendable (Int, Int) -> Void) throws -> Data {
        try Task.checkCancellation()
        let access = folder.startAccessingSecurityScopedResource()
        defer { if access { folder.stopAccessingSecurityScopedResource() } }
        let pack = try BoltPhotoPack.inspect(folder)
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .cpuAndNeuralEngine
        try validatePromptBudget(pack: pack, options: options)
        let pipeline = try StableDiffusionPipeline(resourcesAt: pack.root, controlNet: [],
                                                   configuration: configuration, reduceMemory: true)
        defer { pipeline.unloadResources() }
        guard pipeline.canSafetyCheck else { throw Failure.safetyUnavailable }
        var settings = StableDiffusionPipeline.Configuration(prompt: options.prompt)
        settings.seed = options.seed
        settings.negativePrompt = options.avoid
        settings.stepCount = options.steps
        settings.imageCount = 1
        let results = try pipeline.generateImages(configuration: settings) { state in
            progress(state.step + 1, state.stepCount)
            return !Task.isCancelled
        }
        try Task.checkCancellation()
        guard let first = results.first, let image = first,
              image.width == 512, image.height == 512 else { throw Failure.noImage }
        let bytes = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(bytes as CFMutableData, UTType.png.identifier as CFString, 1, nil) else {
            throw Failure.png
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw Failure.png }
        return bytes as Data
    }

    private static func validatePromptBudget(pack: BoltPhotoPack, options: BoltPhotoOptions) throws {
        let root = pack.root
        let vocabulary = root.appendingPathComponent("vocab.json")
        let merges = root.appendingPathComponent("merges.txt")
        // The pinned tokenizer initializer assumes valid JSON. Validate imported data first.
        guard let data = try? Data(contentsOf: vocabulary),
              let vocab = try? JSONDecoder().decode([String: Int].self, from: data),
              !vocab.isEmpty else { throw Failure.promptTokenizer }
        let tokenizer = try BPETokenizer(mergesAt: merges, vocabularyAt: vocabulary)
        let slots = try textEncoderSlots(in: root)
        let maximum = slots - 2 // the tokenizer includes one start and one end token
        for (label, text) in [("Photo prompt", options.prompt), ("Avoid list", options.avoid)] {
            try Task.checkCancellation()
            let total = tokenizer.tokenize(input: text).tokenIDs.count
            let actual = max(0, total - 2)
            if total > slots { throw Failure.promptBudget(label: label, actual: actual, maximum: maximum) }
        }
    }

    private static func textEncoderSlots(in root: URL) throws -> Int {
        let config = MLModelConfiguration()
        config.computeUnits = .cpuOnly
        let url = root.appendingPathComponent("TextEncoder.mlmodelc", isDirectory: true)
        let model = try MLModel(contentsOf: url, configuration: config)
        let inputs = model.modelDescription.inputDescriptionsByName
        guard inputs.count == 1, let last = inputs.values.first?.multiArrayConstraint?.shape.last,
              last.intValue > 2 else { throw Failure.promptTokenizer }
        return last.intValue
    }

}
