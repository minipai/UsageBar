import Foundation

func codexUsage() -> [Meter] {
    let files = FileManager.default
    let home = ProcessInfo.processInfo.environment["CODEX_HOME"] ?? NSHomeDirectory() + "/.codex"
    let sessions = URL(fileURLWithPath: home).appendingPathComponent("sessions")
    guard let logs = files.enumerator(at: sessions, includingPropertiesForKeys: [.contentModificationDateKey])
    else { return [] }

    let now = Date()
    let timestamps = ISO8601DateFormatter()
    timestamps.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    let decoder = JSONDecoder()
    let marker = Data(#""type":"token_count""#.utf8)
    var latest = Date.distantPast
    var windows: [CodexWindow] = []

    for case let url as URL in logs where url.pathExtension == "jsonl" {
        guard
            let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey])
                .contentModificationDate,
            modified >= latest,
            let data = try? Data(contentsOf: url, options: .mappedIfSafe)
        else { continue }
        for line in data.split(separator: 10) where line.range(of: marker) != nil {
            guard let event = try? decoder.decode(CodexEvent.self, from: line),
                event.payload.type == "token_count",
                let date = timestamps.date(from: event.timestamp)
            else { continue }
            if date > latest, let limits = event.payload.rate_limits,
                limits.limit_id == "codex"
            {
                let valid = [limits.primary, limits.secondary].compactMap { $0 }
                if !valid.isEmpty {
                    latest = date
                    windows = valid
                }
            }
        }
    }

    return windows.compactMap { window in
        let reset = Date(timeIntervalSince1970: window.resets_at)
        guard reset > now else { return nil }
        return Meter(minutes: window.window_minutes, used: window.used_percent, reset: reset, estimated: true)
    }
}

private struct CodexEvent: Decodable {
    let timestamp: String
    let payload: Payload

    struct Payload: Decodable {
        let type: String
        let rate_limits: Limits?
    }
    struct Limits: Decodable {
        let limit_id: String
        let primary: CodexWindow?
        let secondary: CodexWindow?
    }
}

private struct CodexWindow: Decodable {
    let window_minutes: Int
    let used_percent: Double
    let resets_at: TimeInterval
}
