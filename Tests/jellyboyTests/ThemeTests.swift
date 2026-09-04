import CoreText
import SwiftUI
import XCTest

@testable import jellyboy

final class ThemeTests: XCTestCase {
    func testPixelFontCoversLettersNumbersAndInterfaceSymbols() {
        PixelFontRegistration.register()
        let font = CTFontCreateWithName("jellyboy pixel" as CFString, 16, nil)
        XCTAssertEqual(CTFontCopyPostScriptName(font) as String, "jellyboy-pixel-regular")

        var characters = Array(
            "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789 ()[]:;é'-+?!.,▶▼×/…•−".utf16
        )
        var glyphs = [CGGlyph](repeating: 0, count: characters.count)
        let coversEveryCharacter = CTFontGetGlyphsForCharacters(
            font,
            &characters,
            &glyphs,
            characters.count
        )

        XCTAssertTrue(coversEveryCharacter)

        let alphanumericCount = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789".count
        XCTAssertEqual(Set(glyphs.prefix(alphanumericCount)).count, alphanumericCount)
    }

    @MainActor
    func testThemesUseExactCompatibilityPaletteColors() {
        let expectations: [(GameVersion, GBCCompatibilityPalette)] = [
            (
                .blue,
                GBCCompatibilityPalette(
                    lightest: 0x7FFF,
                    light: 0x7E8C,
                    dark: 0x7C00,
                    darkest: 0x0000
                )
            ),
            (
                .red,
                GBCCompatibilityPalette(
                    lightest: 0x7FFF,
                    light: 0x421F,
                    dark: 0x1CF2,
                    darkest: 0x0000
                )
            ),
        ]

        for (version, palette) in expectations {
            let theme = GameBoyTheme(gameVersion: version, persistsChanges: false)

            XCTAssertEqual(theme.compatibilityPalette, palette)
            assertColor(theme.screen, equalsRGB555: palette.light)
            assertColor(theme.panel, equalsRGB555: palette.lightest)
            assertColor(theme.ink, equalsRGB555: palette.darkest)
            assertColor(theme.accent, equalsRGB555: palette.dark)
        }
    }

    @MainActor
    func testThemeDefaultsToRed() throws {
        let suiteName = "jellyboy-theme-defaults-tests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let theme = GameBoyTheme(persistsChanges: true, defaults: defaults)

        XCTAssertEqual(theme.gameVersion, .red)
    }

    private func assertColor(
        _ color: Color,
        equalsRGB555 value: UInt16,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let resolved = color.resolve(in: EnvironmentValues())
        XCTAssertEqual(resolved.red, Float(value & 0x1F) / 31, accuracy: 0.0001, file: file, line: line)
        XCTAssertEqual(resolved.green, Float((value >> 5) & 0x1F) / 31, accuracy: 0.0001, file: file, line: line)
        XCTAssertEqual(resolved.blue, Float((value >> 10) & 0x1F) / 31, accuracy: 0.0001, file: file, line: line)
        XCTAssertEqual(resolved.opacity, 1, accuracy: 0.0001, file: file, line: line)
    }
}
