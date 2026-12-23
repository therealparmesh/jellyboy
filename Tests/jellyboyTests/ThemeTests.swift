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

    func testRGB555ColorDecodesRedGreenBlueChannels() {
        assertColor(Color(rgb555: 0x001F), red: 1, green: 0, blue: 0)
        assertColor(Color(rgb555: 0x03E0), red: 0, green: 1, blue: 0)
        assertColor(Color(rgb555: 0x7C00), red: 0, green: 0, blue: 1)
        assertColor(Color(rgb555: 0x7FFF), red: 1, green: 1, blue: 1)
        assertColor(Color(rgb555: 0x0000), red: 0, green: 0, blue: 0)
    }

    @MainActor
    func testThemesUseExactCompatibilityPaletteColors() {
        let bluePalette = GBCCompatibilityPalette(
            lightest: 0x7FFF,
            light: 0x7E8C,
            dark: 0x7C00,
            darkest: 0x0000
        )
        let blueTheme = GameBoyTheme(gameVersion: .blue, persistsChanges: false)
        XCTAssertEqual(blueTheme.compatibilityPalette, bluePalette)
        assertColor(blueTheme.panel, red: 1, green: 1, blue: 1)
        assertColor(blueTheme.screen, red: 12.0 / 31.0, green: 20.0 / 31.0, blue: 1)
        assertColor(blueTheme.accent, red: 0, green: 0, blue: 1)
        assertColor(blueTheme.ink, red: 0, green: 0, blue: 0)

        let redPalette = GBCCompatibilityPalette(
            lightest: 0x7FFF,
            light: 0x421F,
            dark: 0x1CF2,
            darkest: 0x0000
        )
        let redTheme = GameBoyTheme(gameVersion: .red, persistsChanges: false)
        XCTAssertEqual(redTheme.compatibilityPalette, redPalette)
        assertColor(redTheme.panel, red: 1, green: 1, blue: 1)
        assertColor(redTheme.screen, red: 1, green: 16.0 / 31.0, blue: 16.0 / 31.0)
        assertColor(redTheme.accent, red: 18.0 / 31.0, green: 7.0 / 31.0, blue: 7.0 / 31.0)
        assertColor(redTheme.ink, red: 0, green: 0, blue: 0)
    }

    @MainActor
    func testThemeDefaultsToRedAndPersistsChanges() throws {
        let suiteName = "jellyboy-theme-defaults-tests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let persisted = GameBoyTheme(persistsChanges: true, defaults: defaults)
        XCTAssertEqual(persisted.gameVersion, .red)

        persisted.gameVersion = .blue
        let reloaded = GameBoyTheme(persistsChanges: true, defaults: defaults)
        XCTAssertEqual(reloaded.gameVersion, .blue)

        let ephemeral = GameBoyTheme(persistsChanges: false, defaults: defaults)
        XCTAssertEqual(ephemeral.gameVersion, .blue)
        ephemeral.gameVersion = .red
        let afterEphemeral = GameBoyTheme(persistsChanges: true, defaults: defaults)
        XCTAssertEqual(afterEphemeral.gameVersion, .blue)

        defaults.set("yellow", forKey: "jellyboy.game-version")
        let fallback = GameBoyTheme(persistsChanges: true, defaults: defaults)
        XCTAssertEqual(fallback.gameVersion, .red)
    }

    private func assertColor(
        _ color: Color,
        red: Float,
        green: Float,
        blue: Float,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let resolved = color.resolve(in: EnvironmentValues())
        XCTAssertEqual(resolved.red, red, accuracy: 0.0001, file: file, line: line)
        XCTAssertEqual(resolved.green, green, accuracy: 0.0001, file: file, line: line)
        XCTAssertEqual(resolved.blue, blue, accuracy: 0.0001, file: file, line: line)
        XCTAssertEqual(resolved.opacity, 1, accuracy: 0.0001, file: file, line: line)
    }
}
