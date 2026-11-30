import Foundation
import SwiftUI
import UIKit

// A single scene description drives both raster and vector output.
struct BoltStudioScene {
    enum Preset: String, CaseIterable, Identifiable {
        case automatic = "Auto"
        case horizon = "Landscape"
        case orbit = "Space"
        case geometry = "Abstract"
        case robot = "Robot"
        var id: Self { self }
    }

    enum Palette: String, CaseIterable, Identifiable {
        case automatic = "Auto"
        case dusk = "Dusk"
        case lagoon = "Lagoon"
        case ember = "Ember"
        case orchid = "Orchid"
        var id: Self { self }

        var colors: [UInt32] {
            switch self {
            case .automatic, .dusk: [0x211C39, 0x80618B, 0xFFCC9A, 0x654375, 0x3C315B, 0x21223F, 0xF9E4FE]
            case .lagoon: [0x0D293C, 0x378F91, 0xFFE2A8, 0x377C81, 0x185063, 0x132F40, 0xBFEFE6]
            case .ember: [0x301B32, 0xAD5D59, 0xFFD891, 0x9E585A, 0x633547, 0x352241, 0xFFF0CA]
            case .orchid: [0x241F48, 0x7759CF, 0xF6C1FC, 0x785ACA, 0x503784, 0x31234F, 0xF4E9FF]
            }
        }
    }

    enum Shape {
        case rect(Int, Int, Int, Int, radius: Int, ink: UInt32)
        case circle(Int, Int, Int, ink: UInt32)
        case polygon([CGPoint], ink: UInt32)

        var svg: String {
            func hex(_ color: UInt32) -> String { String(format: "#%06X", color) }
            switch self {
            case let .rect(x, y, w, h, r, ink):
                return "<rect x=\"\(x)\" y=\"\(y)\" width=\"\(w)\" height=\"\(h)\" rx=\"\(r)\" fill=\"\(hex(ink))\"/>"
            case let .circle(x, y, r, ink):
                return "<circle cx=\"\(x)\" cy=\"\(y)\" r=\"\(r)\" fill=\"\(hex(ink))\"/>"
            case let .polygon(points, ink):
                let coordinates = points.map { "\(Int($0.x)),\(Int($0.y))" }.joined(separator: " ")
                return "<polygon points=\"\(coordinates)\" fill=\"\(hex(ink))\"/>"
            }
        }

        @MainActor func draw() {
            func color(_ ink: UInt32) -> UIColor {
                UIColor(red: CGFloat((ink >> 16) & 255) / 255,
                        green: CGFloat((ink >> 8) & 255) / 255,
                        blue: CGFloat(ink & 255) / 255, alpha: 1)
            }
            switch self {
            case let .rect(x, y, w, h, r, ink):
                color(ink).setFill()
                UIBezierPath(roundedRect: CGRect(x: CGFloat(x), y: CGFloat(y), width: CGFloat(w), height: CGFloat(h)),
                             cornerRadius: CGFloat(r)).fill()
            case let .circle(x, y, r, ink):
                color(ink).setFill()
                UIBezierPath(ovalIn: CGRect(x: CGFloat(x - r), y: CGFloat(y - r),
                                            width: CGFloat(r * 2), height: CGFloat(r * 2))).fill()
            case let .polygon(points, ink):
                guard let first = points.first else { return }
                color(ink).setFill()
                let path = UIBezierPath()
                path.move(to: first)
                for p in points.dropFirst() { path.addLine(to: p) }
                path.close()
                path.fill()
            }
        }
    }

    static let side = 768
    let preset: Preset
    let palette: Palette
    let variation: Int
    let shapes: [Shape]

    var svg: String {
        (["<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(Self.side)\" height=\"\(Self.side)\" viewBox=\"0 0 \(Self.side) \(Self.side)\">",
          "<title>Bolt \(preset.rawValue) artwork</title>"] + shapes.map(\.svg) + ["</svg>", ""]).joined(separator: "\n")
    }

    @MainActor func png() -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let side = CGFloat(Self.side)
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            for shape in shapes { shape.draw() }
        }
    }

    static func make(prompt: String, preset requested: Preset, palette chosen: Palette, variation: Int) -> Self {
        let prompt = String(prompt.prefix(240)).lowercased()
        let words = Set(prompt.split { !$0.isLetter && !$0.isNumber })
        func matches(_ terms: [String]) -> Bool { terms.contains(where: { words.contains(Substring($0)) }) }
        let preset: Preset
        if requested != .automatic { preset = requested }
        else if matches(["robot", "robots", "bolt", "android", "companion"]) { preset = .robot }
        else if matches(["space", "planet", "planets", "orbit", "galaxy", "stars", "astronaut", "nebula"]) { preset = .orbit }
        else if matches(["abstract", "geometric", "geometry", "shapes", "pattern"]) { preset = .geometry }
        else { preset = .horizon }
        let palette: Palette
        if chosen != .automatic { palette = chosen }
        else if matches(["blue", "teal", "ocean", "aqua", "turquoise", "sea", "cyan"]) { palette = .lagoon }
        else if matches(["orange", "red", "warm", "fire", "golden", "sunset"]) { palette = .ember }
        else if matches(["purple", "pink", "violet", "lavender", "orchid"]) { palette = .orchid }
        else { palette = .dusk }
        let ink = palette.colors
        var random = Generator(prompt: prompt, variation: variation)
        var art: [Shape] = []
        let max = side
        let skyBottom = preset == .orbit ? ink[5] : ink[1]
        for row in 0..<48 {
            art.append(.rect(0, row * 16, max, 16, radius: 0, ink: mix(ink[0], skyBottom, row, 47)))
        }
        art.append(.rect(30, 30, 708, 708, radius: 42, ink: mix(ink[0], ink[1], 2, 10)))
        art.append(.rect(32, 32, 704, 704, radius: 40, ink: ink[0]))
        // This backing rectangle keeps both renderers' corners and compositing identical.
        for row in 0..<45 {
            art.append(.rect(49, 47 + row * 15, 670, 15, radius: 0, ink: mix(ink[0], skyBottom, row, 44)))
        }

        switch preset {
        case .automatic, .horizon:
            let sx = random.next(205...568), sy = random.next(178...292)
            art.append(.circle(sx, sy, 89, ink: mix(ink[2], skyBottom, 5, 8)))
            art.append(.circle(sx, sy, 65, ink: ink[2]))
            for _ in 0..<18 {
                art.append(.circle(random.next(64...701), random.next(58...337), random.next(1...3), ink: ink[6]))
            }
            for (level, color) in [(0, ink[3]), (1, ink[4]), (2, ink[5])] {
                let base = 340 + level * 83
                var range: [CGPoint] = [point(49, 722), point(49, base)]
                for peak in 1...9 {
                    range.append(point(49 + peak * 67, base - random.next(18...117) + (peak % 2) * 35))
                }
                range += [point(719, base + 16), point(719, 722)]
                art.append(.polygon(range, ink: color))
            }
            for _ in 0..<16 {
                let x = random.next(65...625), y = random.next(610...709)
                art.append(.rect(x, y, random.next(9...70), 2, radius: 1, ink: mix(ink[3], ink[5], 1, 2)))
            }
        case .orbit:
            for _ in 0..<75 {
                let x = random.next(63...700), y = random.next(58...700), r = random.next(1...4)
                art.append(.circle(x, y, r, ink: r > 2 ? ink[6] : ink[1]))
            }
            let x = random.next(293...469), y = random.next(268...442)
            art.append(.polygon([point(110, y + 129), point(x + 66, y - 60), point(666, y - 140),
                                 point(x + 123, y - 39)], ink: ink[3]))
            art.append(.circle(x + 2, y + 1, 128, ink: ink[4]))
            art.append(.circle(x - 10, y - 10, 109, ink: ink[3]))
            art.append(.circle(x - 29, y - 30, 77, ink: ink[1]))
            art.append(.circle(x - 57, y - 66, 31, ink: mix(ink[2], ink[1], 1, 3)))
            art.append(.polygon([point(110, y + 129), point(x - 32, y + 32),
                                 point(666, y - 140), point(x + 113, y + 53)], ink: ink[2]))
            art.append(.polygon([point(113, y + 135), point(x - 9, y + 57),
                                 point(657, y - 125), point(x + 118, y + 73)], ink: ink[3]))
            art.append(.circle(585, 156, 33, ink: ink[3]))
            art.append(.circle(580, 149, 27, ink: ink[6]))
        case .geometry:
            for row in 0..<5 {
                for column in 0..<5 {
                    let x = 55 + column * 132, y = 52 + row * 133
                    let a = ink[random.next(1...6)], b = ink[random.next(1...6)]
                    art.append(.rect(x + 3, y + 3, 126, 126, radius: 5, ink: a))
                    let alternate = random.next(0...2)
                    if alternate == 0 { art.append(.circle(x + 66, y + 66, 42, ink: b)) }
                    else if alternate == 1 {
                        art.append(.polygon([point(x + 8, y + 8), point(x + 125, y + 124), point(x + 8, y + 124)], ink: b))
                    } else {
                        art.append(.rect(x + 22, y + 43, 88, 42, radius: 20, ink: b))
                    }
                }
            }
        case .robot:
            let drift = random.next(-32...32)
            for _ in 0..<24 {
                art.append(.circle(random.next(66...702), random.next(71...610), random.next(2...5), ink: ink[6]))
            }
            art.append(.circle(384, 376, 257, ink: mix(ink[1], ink[0], 1, 3)))
            art.append(.rect(227, 503, 314, 150, radius: 54, ink: ink[4]))
            art.append(.rect(343, 478, 82, 66, radius: 21, ink: ink[3]))
            art.append(.rect(163, 283, 442, 242, radius: 91, ink: ink[3]))
            art.append(.rect(198, 306, 372, 183, radius: 69, ink: ink[5]))
            art.append(.rect(374 + drift, 224, 20, 62, radius: 10, ink: ink[3]))
            art.append(.circle(384 + drift, 214, 24, ink: ink[2]))
            for eye in [319, 449] {
                art.append(.circle(eye, 387, 29, ink: ink[2]))
                art.append(.circle(eye + drift / 5, 385, 13, ink: ink[4]))
                art.append(.circle(eye - 5 + drift / 5, 379, 5, ink: ink[6]))
            }
            art.append(.rect(358, 433, 52, 11, radius: 6, ink: ink[6]))
            art.append(.rect(334, 562, 100, 34, radius: 17, ink: ink[2]))
        }
        return Self(preset: preset, palette: palette, variation: variation, shapes: art)
    }

    private static func point(_ x: Int, _ y: Int) -> CGPoint { CGPoint(x: CGFloat(x), y: CGFloat(y)) }

    private static func mix(_ a: UInt32, _ b: UInt32, _ step: Int, _ count: Int) -> UInt32 {
        func channel(_ shift: Int) -> UInt32 {
            let x = Int((a >> shift) & 255), y = Int((b >> shift) & 255)
            return UInt32((x * (count - step) + y * step) / count)
        }
        return (channel(16) << 16) | (channel(8) << 8) | channel(0)
    }

    private struct Generator {
        private var state: UInt64
        init(prompt: String, variation: Int) {
            self.state = UInt64(bitPattern: Int64(variation)) ^ 1_469_598_103_934_665_603
            for byte in prompt.utf8 { state = (state ^ UInt64(byte)) &* 1_099_511_628_211 }
        }
        mutating func next(_ range: ClosedRange<Int>) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return range.lowerBound + Int((state >> 29) % UInt64(range.upperBound - range.lowerBound + 1))
        }
    }
}

@MainActor
struct BoltImageStudioView: View {
    @State private var prompt: String
    @State private var preset = BoltStudioScene.Preset.automatic
    @State private var palette = BoltStudioScene.Palette.automatic
    @State private var variation = 0
    @State private var preview: UIImage?
    @State private var generated: BoltStudioScene?
    @State private var sharePNG: URL?
    @State private var shareSVG: URL?
    @State private var error: String?
    @State private var workspace = UUID()
    @AppStorage("bolt.imageStudio.storyboard.v1") private var boardData = Data()
    @State private var board = BoltStoryboard()
    @State private var showStoryboard = false
    @State private var renderedPrompt = ""
    @State private var boardStatus = ""
    @Environment(\.dismiss) private var dismiss

    init(prompt: String = "", opensBoard: Bool = false) {
        _prompt = State(initialValue: String(prompt.prefix(240)))
        _showStoryboard = State(initialValue: opensBoard)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 7) {
                        Label("CREATE ON THIS IPHONE", systemImage: "sparkles")
                            .font(.caption.weight(.semibold)).foregroundStyle(.mint)
                        Text("Image Studio").font(.largeTitle.weight(.heavy)).accessibilityAddTraits(.isHeader)
                        Text("Describe a scene, create a still, then remix it or build a storyboard.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(18)
                    .background(.linearGradient(colors: [Color.indigo.opacity(0.38), Color.cyan.opacity(0.11)],
                                                startPoint: .topLeading, endPoint: .bottomTrailing),
                                in: .rect(cornerRadius: 20))
                    Text("Stylized presets, not a diffusion or video model.")
                        .font(.footnote).foregroundStyle(.secondary)
                    TextField("Try “purple galaxy” or “warm robot”", text: $prompt, axis: .vertical)
                        .textFieldStyle(.roundedBorder).lineLimit(2...4)
                        .accessibilityLabel("Artwork prompt")
                    ScrollView(.horizontal) {
                        HStack {
                            ForEach(["Purple galaxy", "Foggy horizon", "Warm robot", "Neon shapes"], id: \.self) { starter in
                                Button(starter) { prompt = starter; render() }
                                    .buttonStyle(.bordered)
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                    ViewThatFits(in: .horizontal) {
                        HStack { presetPicker; palettePicker }
                        VStack(alignment: .leading) { presetPicker; palettePicker }
                    }
                    HStack {
                        Button("Generate", systemImage: "sparkles", action: render)
                            .buttonStyle(.borderedProminent)
                        if preview != nil {
                            Button("Remix", systemImage: "shuffle") {
                                variation = (variation + 1) % 10_000
                                render()
                            }.buttonStyle(.bordered)
                        }
                    }
                    if let preview, let generated {
                        Image(uiImage: preview).resizable().scaledToFit()
                            .clipShape(.rect(cornerRadius: 16))
                            .accessibilityLabel("\(generated.palette.rawValue) \(generated.preset.rawValue) artwork")
                        Text("\(generated.preset.rawValue) · \(generated.palette.rawValue) · 768 × 768")
                            .font(.caption).foregroundStyle(.secondary)
                        HStack {
                            if let sharePNG { ShareLink(item: sharePNG) { Label("Share PNG", systemImage: "square.and.arrow.up") } }
                            if let shareSVG { ShareLink(item: shareSVG) { Label("Share SVG", systemImage: "square.and.arrow.up") } }
                        }.buttonStyle(.bordered)
                        Button("Add to storyboard", systemImage: "plus.rectangle.on.rectangle") {
                            do {
                                try board.add(prompt: renderedPrompt, preset: generated.preset.rawValue,
                                              palette: generated.palette.rawValue, variation: generated.variation)
                                boardStatus = "Added shot \(board.shots.count)."
                            } catch {
                                boardStatus = "The storyboard holds six shots. Remove one to add another."
                            }
                        }.buttonStyle(.bordered)
                    }
                    Button("Storyboard (\(board.shots.count))", systemImage: "rectangle.split.3x1") {
                        showStoryboard = true
                    }.buttonStyle(.borderedProminent).tint(.indigo)
                    .accessibilityIdentifier("bolt-open-storyboard")
                    if !boardStatus.isEmpty { Text(boardStatus).font(.footnote).foregroundStyle(.secondary) }
                    if let error { Text(error).font(.footnote).foregroundStyle(.secondary) }
                }.frame(maxWidth: 640).padding(16).frame(maxWidth: .infinity)
            }
            .navigationBarTitleDisplayMode(.inline)
            .task {
                if let saved = try? JSONDecoder().decode(BoltStoryboard.self, from: boardData) { board = saved }
                if preview == nil, !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    render()
                }
            }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .sheet(isPresented: $showStoryboard) { BoltStoryboardView(board: $board) }
            .onChange(of: board) { _, changed in
                if let encoded = try? JSONEncoder().encode(changed) { boardData = encoded }
            }
        }
    }

    private var presetPicker: some View {
        Picker("Theme", selection: $preset) {
            ForEach(BoltStudioScene.Preset.allCases) { item in Text(item.rawValue).tag(item) }
        }.pickerStyle(.menu)
    }

    private var palettePicker: some View {
        Picker("Colors", selection: $palette) {
            ForEach(BoltStudioScene.Palette.allCases) { item in Text(item.rawValue).tag(item) }
        }.pickerStyle(.menu)
    }

    private func pruneOldExports(in root: URL, keeping current: String) {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .isDirectoryKey, .isSymbolicLinkKey]
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: root, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]
        ) else { return }
        let prior = entries.compactMap { url -> (URL, Date)? in
            guard url.lastPathComponent != current, UUID(uuidString: url.lastPathComponent) != nil,
                  let info = try? url.resourceValues(forKeys: keys),
                  info.isDirectory == true, info.isSymbolicLink != true,
                  let date = info.contentModificationDate else { return nil }
            return (url, date)
        }.sorted { $0.1 > $1.1 }
        let oldest = Date.now.addingTimeInterval(-7 * 24 * 60 * 60)
        for (index, item) in prior.enumerated() where index >= 7 || item.1 < oldest {
            try? FileManager.default.removeItem(at: item.0)
        }
    }

    private func render() {
        let scene = BoltStudioScene.make(prompt: prompt, preset: preset, palette: palette, variation: variation)
        let image = scene.png()
        renderedPrompt = String(prompt.prefix(240))
        generated = scene
        preview = image
        error = nil
        sharePNG = nil
        shareSVG = nil
        do {
            var root = URL.cachesDirectory.appendingPathComponent("BoltImageStudio", isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            var properties = URLResourceValues()
            properties.isExcludedFromBackup = true
            try root.setResourceValues(properties)
            let directory = root.appendingPathComponent(workspace.uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            pruneOldExports(in: root, keeping: directory.lastPathComponent)
            let png = directory.appendingPathComponent("Bolt-Artwork.png")
            let svg = directory.appendingPathComponent("Bolt-Artwork.svg")
            guard let bytes = image.pngData() else { throw CocoaError(.fileWriteUnknown) }
            try bytes.write(to: png, options: [.atomic, .completeFileProtection])
            try Data(scene.svg.utf8).write(to: svg, options: [.atomic, .completeFileProtection])
            sharePNG = png
            shareSVG = svg
        } catch {
            self.error = "The preview works, but export files couldn’t be saved."
        }
    }
}
