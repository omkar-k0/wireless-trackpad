import Foundation
import SwiftUI
import UIKit

/// An sRGB colour stored as "#RRGGBB", so saved themes stay readable and
/// compare exactly after a round trip.
struct HexColor: Codable, Equatable, Hashable {
    var red: UInt8
    var green: UInt8
    var blue: UInt8

    init(red: UInt8, green: UInt8, blue: UInt8) {
        self.red = red; self.green = green; self.blue = blue
    }

    /// Accepts "#RRGGBB" or "RRGGBB", any case; nil for anything else.
    init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, s.allSatisfy(\.isHexDigit), let v = UInt32(s, radix: 16) else { return nil }
        self.init(red: UInt8(v >> 16 & 0xFF), green: UInt8(v >> 8 & 0xFF), blue: UInt8(v & 0xFF))
    }

    /// Takes the nearest sRGB value; components outside the sRGB gamut (Display P3 picks) are clipped.
    init(_ color: UIColor) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        let srgb = color.cgColor.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil)
        if let c = srgb?.components, c.count >= 3 {
            r = c[0]; g = c[1]; b = c[2]
        } else {
            color.getRed(&r, green: &g, blue: &b, alpha: &a)
        }
        func byte(_ v: CGFloat) -> UInt8 { UInt8((min(1, max(0, v)) * 255).rounded()) }
        self.init(red: byte(r), green: byte(g), blue: byte(b))
    }

    var hex: String { String(format: "#%02X%02X%02X", red, green, blue) }

    var uiColor: UIColor {
        UIColor(red: CGFloat(red) / 255, green: CGFloat(green) / 255, blue: CGFloat(blue) / 255, alpha: 1)
    }

    var color: Color { Color(uiColor: uiColor) }

    /// WCAG relative luminance, 0 (black) to 1 (white).
    var luminance: Double {
        func lin(_ c: UInt8) -> Double {
            let v = Double(c) / 255
            return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * lin(red) + 0.7152 * lin(green) + 0.0722 * lin(blue)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(hex)
    }

    init(from decoder: Decoder) throws {
        let s = try decoder.singleValueContainer().decode(String.self)
        guard let v = HexColor(hex: s) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "not #RRGGBB: \(s)"))
        }
        self = v
    }
}

/// How the pad looks. The surface is the area that takes touches; the
/// backdrop is the 20 pt margin around it, where touches are ignored.
struct PadTheme: Codable, Equatable {
    static let cornerRadiusRange: ClosedRange<Double> = 0...48
    static let borderWidthRange: ClosedRange<Double> = 0...4

    var backdrop: HexColor
    var surface: HexColor
    var border: HexColor
    /// Colour of the circles under each finger.
    var accent: HexColor
    var cornerRadius: Double
    var borderWidth: Double
    var showsInfo: Bool
    var showsTouches: Bool

    /// Out-of-range numbers from an older or hand-edited save come back inside their ranges.
    func clamped() -> PadTheme {
        var t = self
        t.cornerRadius = min(Self.cornerRadiusRange.upperBound, max(Self.cornerRadiusRange.lowerBound, cornerRadius.isFinite ? cornerRadius : 32))
        t.borderWidth = min(Self.borderWidthRange.upperBound, max(Self.borderWidthRange.lowerBound, borderWidth.isFinite ? borderWidth : 1))
        return t
    }

    /// A preset sets colours and shape only; the person's info and touch-circle switches stay as they are.
    func applying(preset: PadTheme) -> PadTheme {
        var t = preset
        t.showsInfo = showsInfo
        t.showsTouches = showsTouches
        return t
    }

    /// True when the colours and shape are the preset's, whatever the switches say.
    func looks(like preset: PadTheme) -> Bool {
        applying(preset: preset) == self
    }

    /// Text drawn on the surface: light on dark surfaces, dark on light ones.
    var labelColor: HexColor {
        surface.luminance > 0.4 ? HexColor(red: 0x1C, green: 0x1C, blue: 0x1E) : HexColor(red: 0xFF, green: 0xFF, blue: 0xFF)
    }

    static let graphite = PadTheme(backdrop: HexColor(hex: "#000000")!, surface: HexColor(hex: "#1C1C21")!,
                                   border: HexColor(hex: "#4A4A55")!, accent: HexColor(hex: "#FFFFFF")!,
                                   cornerRadius: 32, borderWidth: 1.5, showsInfo: true, showsTouches: true)

    static let presets: [(name: String, theme: PadTheme)] = [
        ("Graphite", graphite),
        ("Midnight", PadTheme(backdrop: HexColor(hex: "#02040A")!, surface: HexColor(hex: "#0F1D3A")!,
                              border: HexColor(hex: "#3D6FD9")!, accent: HexColor(hex: "#8DB8FF")!,
                              cornerRadius: 32, borderWidth: 1.5, showsInfo: true, showsTouches: true)),
        ("Forest", PadTheme(backdrop: HexColor(hex: "#020604")!, surface: HexColor(hex: "#10291D")!,
                            border: HexColor(hex: "#2FA36B")!, accent: HexColor(hex: "#86E3B5")!,
                            cornerRadius: 32, borderWidth: 1.5, showsInfo: true, showsTouches: true)),
        ("Sunset", PadTheme(backdrop: HexColor(hex: "#080302")!, surface: HexColor(hex: "#2E1A12")!,
                            border: HexColor(hex: "#E0702F")!, accent: HexColor(hex: "#FFB27A")!,
                            cornerRadius: 32, borderWidth: 1.5, showsInfo: true, showsTouches: true)),
        ("Paper", PadTheme(backdrop: HexColor(hex: "#101012")!, surface: HexColor(hex: "#E9E9EE")!,
                           border: HexColor(hex: "#B4B4BF")!, accent: HexColor(hex: "#3A3A44")!,
                           cornerRadius: 20, borderWidth: 1, showsInfo: true, showsTouches: true)),
    ]
}

/// Keeps the chosen theme in UserDefaults. A missing or unreadable save gives the default.
final class PadThemeStore {
    static let key = "padTheme"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> PadTheme {
        guard let data = defaults.data(forKey: Self.key),
              let theme = try? JSONDecoder().decode(PadTheme.self, from: data) else { return .graphite }
        return theme.clamped()
    }

    func save(_ theme: PadTheme) {
        let data = try? JSONEncoder().encode(theme.clamped())
        defaults.set(data, forKey: Self.key)
    }
}

/// The theme shared by the pad and its customise screen; every change is saved at once.
final class PadThemeModel: ObservableObject {
    @Published var theme: PadTheme {
        didSet { if theme != oldValue { store.save(theme) } }
    }
    private let store: PadThemeStore

    init(store: PadThemeStore) {
        self.store = store
        self.theme = store.load()
    }

    func reset() { theme = .graphite }
}
