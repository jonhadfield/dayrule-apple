import Foundation

enum ISOStamp {
    /// Reused formatters. `ISO8601DateFormatter` is not thread-safe, so every
    /// access goes through `lock`. Creating one per timestamp showed up on
    /// every list walk and every command stamp.
    private final class Formatters: @unchecked Sendable {
        let formatFractional: ISO8601DateFormatter
        let formatPlain: ISO8601DateFormatter
        let parseFractional: ISO8601DateFormatter
        let parsePlain: ISO8601DateFormatter

        init() {
            let formatFractional = ISO8601DateFormatter()
            formatFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            formatFractional.timeZone = TimeZone(secondsFromGMT: 0)
            self.formatFractional = formatFractional

            let formatPlain = ISO8601DateFormatter()
            formatPlain.formatOptions = [.withInternetDateTime]
            formatPlain.timeZone = TimeZone(secondsFromGMT: 0)
            self.formatPlain = formatPlain

            let parseFractional = ISO8601DateFormatter()
            parseFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            self.parseFractional = parseFractional

            let parsePlain = ISO8601DateFormatter()
            parsePlain.formatOptions = [.withInternetDateTime]
            self.parsePlain = parsePlain
        }
    }

    private static let formatters = Formatters()
    private static let lock = NSLock()

    /// JavaScript `toISOString()` form with milliseconds (PLAN §5.3).
    static func format(_ date: Date) -> String {
        lock.lock()
        defer { lock.unlock() }
        let s = formatters.formatFractional.string(from: date)
        // Some Foundation builds omit fractional seconds; force `.SSS`.
        if s.contains(".") { return s }
        let base = formatters.formatPlain.string(from: date) // …Z
        let ms = Int((date.timeIntervalSince1970.truncatingRemainder(dividingBy: 1)) * 1000)
        return base.replacingOccurrences(of: "Z", with: String(format: ".%03dZ", ms))
    }

    /// Parse an ISO-8601 instant, preferring fractional seconds.
    /// Unparseable values return `nil` so callers can fall back to a date prefix.
    static func parseDate(_ ts: String) -> Date? {
        lock.lock()
        defer { lock.unlock() }
        return formatters.parseFractional.date(from: ts) ?? formatters.parsePlain.date(from: ts)
    }
}
