import Foundation

/// Reads an optional leading time from quick-add text: `7:30 Lift`, `7:30pm Read`.
public enum QuickEntry {
    public static func parse(_ text: String) -> (minute: Int?, name: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let match = text.wholeMatch(of: #/(\d{1,2})[:.](\d{2})\s*([AaPp][Mm])?\s+(.+)/#),
              let h = Int(match.1), let m = Int(match.2), m < 60 else { return (nil, text) }
        var hour = h
        if let half = match.3?.lowercased() {
            guard (1...12).contains(h) else { return (nil, text) }
            hour = h % 12 + (half == "pm" ? 12 : 0)
        }
        guard hour < 24 else { return (nil, text) }
        return (hour * 60 + m, String(match.4))
    }
}
