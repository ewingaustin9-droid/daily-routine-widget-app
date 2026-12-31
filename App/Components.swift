import DailyCore
import SwiftUI
import UIKit

private struct InkKey: EnvironmentKey { static let defaultValue = Ink(Theme.graphite.palette) }
extension EnvironmentValues {
    var ink: Ink {
        get { self[InkKey.self] }
        set { self[InkKey.self] = newValue }
    }
}

/// Small uppercase label, as printed on equipment.
struct MicroLabel: View {
    let text: String
    @Environment(\.ink) private var ink
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased()).font(.system(.caption2, weight: .semibold)).tracking(1.4).foregroundStyle(ink.secondary)
            .accessibilityLabel(text)
    }
}

struct PanelButton: View {
    let title: String
    var prominent = false
    let action: () -> Void
    @Environment(\.ink) private var ink

    init(_ title: String, prominent: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.prominent = prominent
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title).font(.system(.body, weight: .semibold))
                .foregroundStyle(prominent ? ink.background : ink.text)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(prominent ? ink.accent : ink.surface, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

struct WeekdayPicker: View {
    @Binding var days: Set<Int>
    @Environment(\.ink) private var ink

    var body: some View {
        let calendar = Calendar.current
        let order = (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 + 1 }
        HStack(spacing: 4) {
            ForEach(order, id: \.self) { day in
                let isOn = days.contains(day)
                Button { days.formSymmetricDifference([day]) } label: {
                    Text(calendar.veryShortStandaloneWeekdaySymbols[day - 1])
                        .font(.system(.footnote, design: .monospaced, weight: .semibold))
                        .foregroundStyle(isOn ? ink.background : ink.secondary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(isOn ? ink.text : ink.background, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(calendar.standaloneWeekdaySymbols[day - 1])
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }
}

extension View {
    /// One continuous surface behind a list, in place of the system's grey cards.
    func panel(_ ink: Ink) -> some View {
        scrollContentBackground(.hidden)
            .background(ink.background)
            .foregroundStyle(ink.text)
            .toolbarBackground(ink.background, for: .navigationBar, .tabBar)
    }
}

extension Binding where Value == Day {
    /// Lets a `DatePicker` edit a timezone-free day.
    var date: Binding<Date> {
        let clock = DayClock()
        return Binding<Date>(get: { clock.instant(wrappedValue, minute: 720) }, set: { wrappedValue = clock.day(at: $0) })
    }
}

extension Color {
    /// `RRGGBB` in sRGB; nil if the colour cannot be converted.
    var hex: String? {
        var (r, g, b, a) = (CGFloat.zero, CGFloat.zero, CGFloat.zero, CGFloat.zero)
        guard UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a) else { return nil }
        // Wide-gamut colours fall outside 0…1 and are clipped to the nearest storable value.
        let parts = [r, g, b].map { Int((min(max($0, 0), 1) * 255).rounded()) }
        return String(format: "%02X%02X%02X", parts[0], parts[1], parts[2])
    }
}
