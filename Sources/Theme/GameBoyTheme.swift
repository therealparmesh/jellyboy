import Observation
import SwiftUI

enum GameVersion: String, CaseIterable, Identifiable {
    case blue
    case red

    var id: String { rawValue }
    var title: String { rawValue.uppercased() }
}

struct GBCCompatibilityPalette: Equatable, Sendable {
    let lightest: UInt16
    let light: UInt16
    let dark: UInt16
    let darkest: UInt16

    static let blue = GBCCompatibilityPalette(
        lightest: 0x7FFF,
        light: 0x7E8C,
        dark: 0x7C00,
        darkest: 0x0000
    )

    static let red = GBCCompatibilityPalette(
        lightest: 0x7FFF,
        light: 0x421F,
        dark: 0x1CF2,
        darkest: 0x0000
    )
}

@MainActor
@Observable
final class GameBoyTheme {
    var gameVersion: GameVersion {
        didSet {
            guard persistsChanges else { return }
            defaults.set(gameVersion.rawValue, forKey: Self.gameVersionKey)
        }
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let persistsChanges: Bool

    init(
        gameVersion: GameVersion? = nil,
        persistsChanges: Bool = true,
        defaults: UserDefaults = .standard
    ) {
        self.defaults = defaults
        self.persistsChanges = persistsChanges
        self.gameVersion =
            gameVersion
            ?? GameVersion(rawValue: defaults.string(forKey: Self.gameVersionKey) ?? "")
            ?? .red
    }

    var compatibilityPalette: GBCCompatibilityPalette {
        switch gameVersion {
        case .blue: .blue
        case .red: .red
        }
    }

    var screen: Color {
        Color(rgb555: compatibilityPalette.light)
    }

    var panel: Color {
        Color(rgb555: compatibilityPalette.lightest)
    }

    var ink: Color {
        Color(rgb555: compatibilityPalette.darkest)
    }

    var accent: Color {
        Color(rgb555: compatibilityPalette.dark)
    }

    var disabledControlOpacity: Double { 0.65 }

    private static let gameVersionKey = "jellyboy.game-version"
}

extension Color {
    init(rgb555 value: UInt16) {
        self.init(
            .sRGB,
            red: Double(value & 0x1F) / 31,
            green: Double((value >> 5) & 0x1F) / 31,
            blue: Double((value >> 10) & 0x1F) / 31,
            opacity: 1
        )
    }
}

extension Font {
    static func pixel(_ style: TextStyle = .body) -> Font {
        .custom("jellyboy pixel", size: pixelPointSize(for: style), relativeTo: style)
    }

    private static func pixelPointSize(for style: TextStyle) -> CGFloat {
        switch style {
        case .largeTitle: 28
        case .title: 22
        case .title2: 20
        case .title3, .headline: 17
        case .body: 16
        case .callout: 15
        case .subheadline, .footnote: 13
        case .caption: 12
        case .caption2: 11
        @unknown default: 16
        }
    }
}
