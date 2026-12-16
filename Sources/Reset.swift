import Foundation

func parseReset(_ iso: String?, description: String?) -> Date? {
    if let iso {
        let parser = ISO8601DateFormatter()
        if iso.contains(".") { parser.formatOptions.insert(.withFractionalSeconds) }
        if let date = parser.date(from: iso) { return date }
    }
    return description.flatMap { resetDate($0) }
}

// Claude supplies only a local time for 5h windows and omits the year for weekly ones.
func resetDate(_ description: String, now: Date = Date()) -> Date? {
    let parts = description.components(separatedBy: " (")
    let text = parts[0].replacingOccurrences(of: "Resets ", with: "")
    var calendar = Calendar(identifier: .gregorian)
    if parts.count > 1 {
        let identifier = parts[1].components(separatedBy: ")")[0]
        guard let zone = TimeZone(identifier: identifier) else { return nil }
        calendar.timeZone = zone
    }

    let weekly = text.contains(" at ")
    let parser = DateFormatter()
    parser.locale = Locale(identifier: "en_US_POSIX")
    parser.timeZone = calendar.timeZone
    parser.defaultDate = calendar.startOfDay(for: now)
    parser.dateFormat = (weekly ? "MMM d 'at' " : "") + (text.contains(":") ? "h:mma" : "ha")
    guard var date = parser.date(from: text) else { return nil }
    if date <= now {
        let unit: Calendar.Component = weekly ? .year : .day
        guard let next = calendar.date(byAdding: unit, value: 1, to: date) else { return nil }
        date = next
    }
    // A stale reading must not turn into a countdown to next year or tomorrow.
    let window: TimeInterval = weekly ? 7 * 86400 : 5 * 3600
    return date.timeIntervalSince(now) <= window ? date : nil
}
