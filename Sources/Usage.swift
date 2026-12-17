import Foundation

enum Provider: String, CaseIterable {
    case codex = "Codex"
    case claude = "Claude"
    case go = "OpenCode"

    var name: String { self == .go ? "OpenCode Go" : rawValue }

    var usageURL: URL {
        switch self {
        case .codex: URL(string: "https://chatgpt.com/settings/usage")!
        case .claude: URL(string: "https://claude.ai/settings/usage")!
        case .go: URL(string: "https://opencode.ai/console/workspace")!
        }
    }

    func weeklyPercent(_ meters: [Meter]) -> String {
        guard let week = meters.first(where: { $0.minutes == 10080 }) else { return "—" }
        guard self == .go else { return week.percent }
        guard let month = meters.first(where: { $0.minutes == 43200 }) else { return "—" }

        // Go's weekly quota is half its monthly quota. Use the tighter limit.
        let remaining = min(100 - week.used, 2 * (100 - month.used))
        return Meter.percent(100 - max(0, remaining), estimated: week.estimated || month.estimated)
    }
}

struct Meter {
    let minutes: Int
    let used: Double
    let reset: Date?
    var estimated = false
    var percent: String { Self.percent(used, estimated: estimated) }

    static func percent(_ value: Double, estimated: Bool) -> String {
        (estimated ? "≈" : "") + value.rounded().formatted(.number.grouping(.never)) + "%"
    }
    var title: String { [300: "5h", 10080: "7d", 43200: "30d"][minutes] ?? "Usage" }

    func elapsedFraction(at now: Date) -> Double? {
        guard minutes > 0, let reset, reset > now else { return nil }
        return max(0, 1 - reset.timeIntervalSince(now) / (Double(minutes) * 60))
    }

    var countdown: String {
        guard let reset else { return "Reset unknown" }
        let m = Int(ceil(reset.timeIntervalSinceNow / 60))
        if m <= 0 { return "Awaiting update" }
        if m >= 1440 { return "Resets in \(m / 1440)d \(m / 60 % 24)h" }
        if m >= 60 { return "Resets in \(m / 60)h \(m % 60)m" }
        return "Resets in \(m)m"
    }
}
