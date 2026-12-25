import UIKit
import XCTest
@testable import Trackpad

/// Intent: the person can customise the pad's colours and look, and the
/// choice survives relaunch (task ask: "customize the same by colours and all").
final class PadThemeTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        suiteName = "PadThemeTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
    }

    func testHexParsesBothFormsAndPrintsUppercase() {
        let c = HexColor(hex: "#3d6fd9")
        XCTAssertEqual(c, HexColor(red: 0x3D, green: 0x6F, blue: 0xD9))
        XCTAssertEqual(HexColor(hex: "3D6FD9"), c)
        XCTAssertEqual(c?.hex, "#3D6FD9")
        for bad in ["", "#12345", "#1234567", "GG0000", "#12 345"] {
            XCTAssertNil(HexColor(hex: bad), bad)
        }
    }

    func testColourPickerValueComesBackAsTheSameHex() {
        let picked = UIColor(red: 0xE0 / 255.0, green: 0x70 / 255.0, blue: 0x2F / 255.0, alpha: 1)
        XCTAssertEqual(HexColor(picked).hex, "#E0702F")
        XCTAssertEqual(HexColor(.white).hex, "#FFFFFF")
        XCTAssertEqual(HexColor(.black).hex, "#000000")
    }

    func testSavedThemeLoadsInAFreshStore() {
        var theme = PadTheme.graphite
        theme.surface = HexColor(hex: "#10291D")!
        theme.border = HexColor(hex: "#2FA36B")!
        theme.cornerRadius = 12
        theme.showsInfo = false
        PadThemeStore(defaults: defaults).save(theme)
        XCTAssertEqual(PadThemeStore(defaults: defaults).load(), theme)
    }

    func testMissingOrCorruptSaveGivesTheDefault() {
        let store = PadThemeStore(defaults: defaults)
        XCTAssertEqual(store.load(), .graphite)
        defaults.set(Data("{\"surface\":\"blue\"}".utf8), forKey: PadThemeStore.key)
        XCTAssertEqual(store.load(), .graphite)
    }

    func testOutOfRangeNumbersAreClampedOnLoad() throws {
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(PadTheme.graphite)) as! [String: Any]
        json["cornerRadius"] = 200
        json["borderWidth"] = -3
        defaults.set(try JSONSerialization.data(withJSONObject: json), forKey: PadThemeStore.key)
        let loaded = PadThemeStore(defaults: defaults).load()
        XCTAssertEqual(loaded.cornerRadius, 48)
        XCTAssertEqual(loaded.borderWidth, 0)
    }

    func testLabelsAreDarkOnLightSurfacesAndLightOnDarkOnes() {
        let paper = try! XCTUnwrap(PadTheme.presets.first { $0.name == "Paper" }).theme
        XCTAssertEqual(paper.labelColor.hex, "#1C1C1E")
        XCTAssertEqual(PadTheme.graphite.labelColor.hex, "#FFFFFF")
    }

    func testModelSavesEachChangeAndResetRestoresTheDefault() {
        let model = PadThemeModel(store: PadThemeStore(defaults: defaults))
        let midnight = PadTheme.presets.first { $0.name == "Midnight" }!.theme
        model.theme = midnight
        XCTAssertEqual(PadThemeStore(defaults: defaults).load(), midnight)
        model.reset()
        XCTAssertEqual(PadThemeStore(defaults: defaults).load(), .graphite)
    }

    func testPresetChangesColoursButKeepsTheSwitches() {
        var mine = PadTheme.graphite
        mine.showsInfo = false
        let midnight = PadTheme.presets.first { $0.name == "Midnight" }!.theme
        let applied = mine.applying(preset: midnight)
        XCTAssertEqual(applied.surface.hex, "#0F1D3A")
        XCTAssertEqual(applied.border.hex, "#3D6FD9")
        XCTAssertFalse(applied.showsInfo)
        XCTAssertTrue(applied.looks(like: midnight))
        XCTAssertFalse(applied.looks(like: .graphite))
    }
}
