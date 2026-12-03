import SwiftUI
import UIKit

enum BoltV4Palette {
    static let background = adaptive(dark: 0x10141C, light: 0xF4F7FC)
    static let surface = adaptive(dark: 0x1B2330, light: 0xFFFFFF)
    static let accent = adaptive(dark: 0x69B9FF, light: 0x075A9A)
    static let primary = adaptive(dark: 0xFFFFFF, light: 0x10141C)
    static let secondary = adaptive(dark: 0xA0ADBF, light: 0x45566D)
    static let border = adaptive(dark: 0x29313E, light: 0xC6D2E1)
    static let success = adaptive(dark: 0x16A34A, light: 0x12743A)
    static let heroBolt = adaptive(dark: 0xFF555A, light: 0xAF2435)

    private static func adaptive(dark: UInt32, light: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                           blue: CGFloat(hex & 255) / 255, alpha: 1)
        })
    }
}

enum BoltV4Suggestion: String, CaseIterable, Identifiable {
    case develop, explore, create, research
    var id: String { rawValue }

    var title: String {
        switch self {
        case .develop: "Develop"
        case .explore: "Explore"
        case .create: "Create"
        case .research: "Research"
        }
    }

    var detail: String {
        switch self {
        case .develop: "Write and debug code"
        case .explore: "Learn something new"
        case .create: "Write and analyze"
        case .research: "Discover information"
        }
    }

    var symbol: String {
        switch self {
        case .develop: "chevron.left.forwardslash.chevron.right"
        case .explore: "brain"
        case .create: "doc.text"
        case .research: "globe"
        }
    }

    var draft: String {
        switch self {
        case .develop: "Help me write or debug code. Start by asking what I want to build or what error I see."
        case .explore: "Help me learn something new. Start by asking what topic I want to explore."
        case .create: "Help me write or analyze a document. Start by asking about my goal and audience."
        case .research: "Help me plan research. Ask what I want to find, and distinguish verified sources from suggestions."
        }
    }
}

struct BoltV4Welcome: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .largeTitle) private var boltSize = 54.0
    let choose: (BoltV4Suggestion) -> Void

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "bolt.fill")
                .font(.system(size: boltSize, weight: .bold))
                .foregroundStyle(BoltV4Palette.heroBolt)
                .accessibilityHidden(true)
            Text("Intelligence without limits.")
                .font(.largeTitle.bold())
                .foregroundStyle(BoltV4Palette.primary)
                .accessibilityAddTraits(.isHeader)
            Text("Your assistant. Your device. Your data.")
                .font(.subheadline)
                .foregroundStyle(BoltV4Palette.secondary)
            Group {
                if typeSize.isAccessibilitySize {
                    VStack(spacing: 10) {
                        ForEach(BoltV4Suggestion.allCases) { card($0) }
                    }
                } else {
                    Grid(alignment: .topLeading, horizontalSpacing: 10, verticalSpacing: 10) {
                        GridRow { card(.develop); card(.explore) }
                        GridRow { card(.create); card(.research) }
                    }
                }
            }
            .padding(.top, 8)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
    }

    private func card(_ suggestion: BoltV4Suggestion) -> some View {
        Button { choose(suggestion) } label: {
            VStack(alignment: .leading, spacing: 5) {
                Image(systemName: suggestion.symbol)
                    .font(.headline)
                    .foregroundStyle(BoltV4Palette.accent)
                    .accessibilityHidden(true)
                Text(suggestion.title).font(.headline).foregroundStyle(BoltV4Palette.primary)
                Text(suggestion.detail).font(.caption).foregroundStyle(BoltV4Palette.secondary)
            }
            .multilineTextAlignment(.leading)
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 86, alignment: .topLeading)
            .background(BoltV4Palette.surface, in: RoundedRectangle(cornerRadius: 16))
            .overlay {
                RoundedRectangle(cornerRadius: 16).strokeBorder(BoltV4Palette.border)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(BoltV4CardPressStyle())
        .accessibilityLabel(Text(suggestion.title + ", " + suggestion.detail))
        .accessibilityHint("Fills a draft for you to review. Does not send it.")
        .accessibilityIdentifier("bolt-v4-suggestion-" + suggestion.id)
    }
}

private struct BoltV4CardPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.82 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: configuration.isPressed)
    }
}
