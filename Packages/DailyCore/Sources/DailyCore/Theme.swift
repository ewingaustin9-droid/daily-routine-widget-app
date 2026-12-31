import Foundation

/// Colours as `RRGGBB` strings.
public struct Palette: Codable, Hashable, Sendable {
    public var background: String
    public var surface: String
    public var text: String
    public var secondary: String
    public var accent: String
    public var divider: String
    public var completed: String

    public init(background: String, surface: String, text: String, secondary: String,
                accent: String, divider: String, completed: String) {
        self.background = background
        self.surface = surface
        self.text = text
        self.secondary = secondary
        self.accent = accent
        self.divider = divider
        self.completed = completed
    }

    public var isDark: Bool { Self.luminance(background) < 0.18 }

    public static func rgb(_ hex: String) -> (r: Double, g: Double, b: Double)? {
        guard hex.count == 6, hex.allSatisfy(\.isHexDigit), let value = UInt32(hex, radix: 16) else { return nil }
        return (Double(value >> 16) / 255, Double(value >> 8 & 0xFF) / 255, Double(value & 0xFF) / 255)
    }

    static func luminance(_ hex: String) -> Double {
        guard let c = rgb(hex) else { return 0 }
        func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(c.r) + 0.7152 * linear(c.g) + 0.0722 * linear(c.b)
    }

    /// WCAG contrast ratio, 1…21.
    public static func contrast(_ a: String, _ b: String) -> Double {
        let (x, y) = (luminance(a), luminance(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }
}

public struct Theme: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let palette: Palette

    public static let customID = "custom"

    public init(id: String, name: String, palette: Palette) {
        self.id = id
        self.name = name
        self.palette = palette
    }

    public static let graphite = Theme(id: "graphite", name: "Graphite", palette: Palette(
        background: "171815", surface: "22231F", text: "E8E3D5", secondary: "A3A398",
        accent: "F46A32", divider: "393A34", completed: "858C78"))
    public static let lcd = Theme(id: "lcd", name: "Vintage LCD", palette: Palette(
        background: "B4BDA0", surface: "A7B192", text: "20271A", secondary: "3B452F",
        accent: "26331A", divider: "8F997B", completed: "414B34"))
    public static let amber = Theme(id: "amber", name: "Amber Terminal", palette: Palette(
        background: "0F0C07", surface: "1B160D", text: "F2B04A", secondary: "B5843A",
        accent: "FFD27A", divider: "35290F", completed: "9C7639"))
    public static let bone = Theme(id: "bone", name: "Bone", palette: Palette(
        background: "EBE6D9", surface: "DFD9CA", text: "262521", secondary: "5C5A51",
        accent: "B53A19", divider: "C8C2B2", completed: "66665A"))
    public static let midnight = Theme(id: "midnight", name: "Midnight", palette: Palette(
        background: "10151F", surface: "19202D", text: "D3D8DF", secondary: "929BA8",
        accent: "93B7CC", divider: "2A3342", completed: "7A8594"))
    public static let mono = Theme(id: "mono", name: "Monochrome", palette: Palette(
        background: "000000", surface: "141414", text: "FFFFFF", secondary: "A6A6A6",
        accent: "FFFFFF", divider: "303030", completed: "828282"))

    public static let all = [graphite, lcd, amber, bone, midnight, mono]
}
