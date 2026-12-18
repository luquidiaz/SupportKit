import Foundation

/// RFC 3339 dates as Go writes them (`2026-12-18T12:51:42.251809063Z`): with or without fractions, any precision.
enum SupportDates {
    static func parse(_ text: String?) -> Date? {
        guard let text, !text.isEmpty else { return nil }
        let plain = ISO8601DateFormatter()
        if let date = plain.date(from: text) { return date }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: text) { return date }
        // More than three fractional digits: keep milliseconds.
        guard let dot = text.firstIndex(of: "."), let end = text[dot...].firstIndex(where: { !$0.isNumber && $0 != "." }) else {
            return nil
        }
        let digits = text[text.index(after: dot)..<end].prefix(3)
        let trimmed = String(text[..<dot]) + "." + digits + String(text[end...])
        return fractional.date(from: trimmed)
    }
}
