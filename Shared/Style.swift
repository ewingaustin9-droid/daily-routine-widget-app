import DailyCore
import SwiftUI

extension Color {
    init(hex: String) {
        let c = Palette.rgb(hex) ?? (r: 0.5, g: 0.5, b: 0.5)
        self.init(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: 1)
    }
}

/// A palette resolved to colours.
struct Ink {
    var background, surface, text, secondary, accent, divider, completed: Color
    /// In tinted and clear Home Screens iOS keeps only opacity, so shapes must not rely on hue.
    var isFlattened = false

    init(_ p: Palette) {
        background = Color(hex: p.background)
        surface = Color(hex: p.surface)
        text = Color(hex: p.text)
        secondary = Color(hex: p.secondary)
        accent = Color(hex: p.accent)
        divider = Color(hex: p.divider)
        completed = Color(hex: p.completed)
    }

    static let flattened: Ink = {
        var ink = Ink(Theme.mono.palette)
        ink.text = .white
        ink.accent = .white
        ink.secondary = .white.opacity(0.7)
        ink.completed = .white.opacity(0.6)
        ink.divider = .white.opacity(0.25)
        ink.surface = .white.opacity(0.1)
        ink.isFlattened = true
        return ink
    }()
}

extension FontStyle {
    func font(_ size: Double, _ weight: Font.Weight = .regular) -> Font {
        switch self {
        case .grotesk: .system(size: size, weight: weight)
        case .mono: .system(size: size, weight: weight, design: .monospaced)
        case .condensed: .system(size: size, weight: weight).width(.condensed)
        }
    }

    func font(_ style: Font.TextStyle, _ weight: Font.Weight = .regular) -> Font {
        switch self {
        case .grotesk: .system(style, weight: weight)
        case .mono: .system(style, design: .monospaced, weight: weight)
        case .condensed: .system(style, weight: weight).width(.condensed)
        }
    }
}

struct Checkbox: View {
    var isOn: Bool
    var isHighlighted = false
    var style: CheckboxStyle
    var ink: Ink
    var size: Double = 16

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.18, style: .continuous)
        ZStack {
            if isOn {
                // Flattened rendering would hide a mark drawn on a solid fill, so the fill is faint there.
                shape.fill(style == .cross ? .clear : ink.completed.opacity(ink.isFlattened ? 0.35 : 1))
                if style == .cross { shape.strokeBorder(ink.completed, lineWidth: 1.25) }
                if style != .solid {
                    Image(systemName: style == .check ? "checkmark" : "xmark")
                        .font(.system(size: size * 0.58, weight: .bold))
                        .foregroundStyle(ink.isFlattened ? .white : style == .check ? ink.background : ink.completed)
                }
            } else {
                shape.fill(ink.surface)
                shape.strokeBorder(isHighlighted ? ink.accent : ink.secondary, lineWidth: isHighlighted ? 1.75 : 1.25)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// The segmented gauge. A cell lights only when fully earned, and the last one only at 100%.
struct ProgressGauge: View {
    var done: Int
    var total: Int
    var style: ProgressStyle
    var cells = 20
    var lit: Color
    var unlit: Color

    private var fraction: Double { total == 0 ? 0 : Double(done) / Double(total) }

    var body: some View {
        Group {
            if style == .line {
                GeometryReader { box in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(unlit)
                        Rectangle().fill(lit).frame(width: box.size.width * fraction)
                    }
                    .frame(height: 3)
                    .frame(maxHeight: .infinity)
                }
            } else {
                let count = done == 0 || total == 0 ? 0 : max(1, done * cells / total)
                HStack(spacing: 2) {
                    ForEach(0..<cells, id: \.self) { index in
                        Group {
                            if style == .dots { Circle() } else { Rectangle() }
                        }
                        .foregroundStyle(index < count ? lit : unlit)
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}
