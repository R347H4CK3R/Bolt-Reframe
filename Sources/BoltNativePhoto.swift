import CoreML
import Foundation
import ImageIO
import StableDiffusion
import UniformTypeIdentifiers

enum BoltNativePhoto {
    enum Failure: LocalizedError {
        case prompt, safetyUnavailable, noImage, png
        var errorDescription: String? {
            switch self {
            case .prompt: "Enter a photo prompt between 1 and 600 UTF-8 bytes."
            case .safetyUnavailable: "This photo pack does not provide the required image checker."
            case .noImage: "The model did not return an approved 512 × 512 image."
            case .png: "Could not encode the generated image."
            }
        }
    }

    static func makePNG(folder: URL, text: String, seed: UInt32,
                        progress: @Sendable (Int, Int) -> Void) throws -> Data {
        let prompt = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...600).contains(prompt.utf8.count) else { throw Failure.prompt }
        try Task.checkCancellation()
        let access = folder.startAccessingSecurityScopedResource()
        defer { if access { folder.stopAccessingSecurityScopedResource() } }
        let pack = try BoltPhotoPack.inspect(folder)
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .cpuAndNeuralEngine
        let pipeline = try StableDiffusionPipeline(resourcesAt: pack.root, controlNet: [],
                                                   configuration: configuration, reduceMemory: true)
        defer { pipeline.unloadResources() }
        guard pipeline.canSafetyCheck else { throw Failure.safetyUnavailable }
        var settings = StableDiffusionPipeline.Configuration(prompt: prompt)
        settings.seed = seed
        settings.stepCount = 20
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
}
