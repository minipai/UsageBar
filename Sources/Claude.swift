import Darwin
import Foundation

// UsageBar serializes reads per provider. Keep the last /usage result in memory
// because Claude Code may not update its own file after the command.
final class ClaudeReader {
    private var lastQuery: (account: String, date: Date, meters: [Meter])?

    func read() -> [Meter] {
        let file = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude.json")
        return read(cache: try? Data(contentsOf: file), now: Date(), query: queryClaude)
    }

    func read(cache: Data?, now: Date, query: () -> [Meter]) -> [Meter] {
        guard let cache, let config = try? JSONDecoder().decode(ClaudeConfig.self, from: cache),
            let account = config.oauthAccount?.accountUuid, !account.isEmpty
        else {
            lastQuery = nil
            return query()
        }
        if lastQuery?.account != account { lastQuery = nil }
        var date = lastQuery?.date ?? .distantPast
        var meters = lastQuery?.meters ?? []
        if let snapshot = config.cachedUsageUtilization, snapshot.accountUuid == account {
            let fetched = Date(timeIntervalSince1970: snapshot.fetchedAtMs / 1000)
            if fetched > date && fetched <= now {
                date = fetched
                meters = snapshot.utilization.meters
            }
        }

        let valid = meters.filter { ($0.reset ?? .distantPast) > now }
        if valid.count == 2 && (0..<180).contains(now.timeIntervalSince(date)) { return valid }

        let live = query()
        if !live.isEmpty {
            lastQuery = (account, now, live)
            return live
        }
        return valid.map { meter in
            var estimate = meter
            estimate.estimated = true
            return estimate
        }
    }
}

private struct ClaudeConfig: Decodable {
    let oauthAccount: Account?
    let cachedUsageUtilization: Snapshot?

    struct Account: Decodable {
        let accountUuid: String
    }

    struct Snapshot: Decodable {
        let accountUuid: String
        let fetchedAtMs: Double
        let utilization: Usage
    }

    struct Usage: Decodable {
        let five_hour, seven_day: Window?

        var meters: [Meter] {
            [(five_hour, 300), (seven_day, 10080)].compactMap { window, minutes in
                guard let window, let used = window.utilization_precise ?? window.utilization,
                    (0...100).contains(used), let reset = parseReset(window.resets_at, description: nil)
                else { return nil }
                return Meter(minutes: minutes, used: used, reset: reset)
            }
        }
    }

    struct Window: Decodable {
        let utilization, utilization_precise: Double?
        let resets_at: String?
    }
}

private func queryClaude() -> [Meter] {
    guard let output = claudeOutput() else { return [] }
    return parseClaudeUsage(output)
}

func parseClaudeUsage(_ output: String) -> [Meter] {
    claudeReadings(from: output).map { reading in
        Meter(
            minutes: reading.minutes, used: reading.used,
            reset: reading.resetDescription.flatMap { resetDate($0) })
    }
}

private struct ClaudeReading {
    let minutes: Int
    let used: Double
    let resetDescription: String?
}

private func claudeReadings(from output: String) -> [ClaudeReading] {
    let text = plainText(output)
    let patterns = [
        (300, #"Current\s+session\s+([0-9]+(?:\.[0-9]+)?)\s*%\s*used(?:\s+(Resets\s+[^()]*\([^()]*\)))?"#),
        (
            10080,
            #"Current\s+week\s+\(all\s+models\)\s+([0-9]+(?:\.[0-9]+)?)\s*%\s*used(?:\s+(Resets\s+[^()]*\([^()]*\)))?"#
        ),
    ]
    return patterns.compactMap { minutes, pattern in
        guard let match = lastMatch(pattern, in: text), let used = Double(match[1]) else { return nil }
        return ClaudeReading(
            minutes: minutes, used: used, resetDescription: match[2].isEmpty ? nil : match[2])
    }
}

// Claude draws the usage bars with box-drawing characters and cursor escapes.
private func plainText(_ output: String) -> String {
    output.replacingOccurrences(
        of: #"\x1B\][^\x07\x1B]*(?:\x07|\x1B\\)|\x1B\[[0-?]*[ -/]*[@-~]|[\x{2500}-\x{259F}]+"#,
        with: " ", options: .regularExpression
    )
    .split(whereSeparator: \.isWhitespace).joined(separator: " ")
}

private func lastMatch(_ pattern: String, in text: String) -> [String]? {
    guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
        return nil
    }
    let range = NSRange(text.startIndex..., in: text)
    guard let match = regex.matches(in: text, range: range).last else { return nil }
    return (0..<match.numberOfRanges).map { index in
        let range = match.range(at: index)
        guard range.location != NSNotFound, let swiftRange = Range(range, in: text) else { return "" }
        return String(text[swiftRange])
    }
}

private let claudeTimeout: TimeInterval = 15

private func claudeOutput() -> String? {
    let home = FileManager.default.homeDirectoryForCurrentUser
    let executable = home.appendingPathComponent(".local/bin/claude")
    guard FileManager.default.isExecutableFile(atPath: executable.path) else { return nil }

    var master: Int32 = -1
    var slave: Int32 = -1
    guard openpty(&master, &slave, nil, nil, nil) == 0 else { return nil }
    var size = winsize(ws_row: 50, ws_col: 140, ws_xpixel: 0, ws_ypixel: 0)
    _ = ioctl(slave, TIOCSWINSZ, &size)
    _ = fcntl(master, F_SETFL, fcntl(master, F_GETFL) | O_NONBLOCK)

    let task = Process()
    task.executableURL = executable
    task.arguments = ["--safe-mode", "--strict-mcp-config"]
    task.currentDirectoryURL = home.appendingPathComponent(".claude")
    var environment = ProcessInfo.processInfo.environment
    environment["TERM"] = "xterm-256color"
    environment["LANG"] = "en_US.UTF-8"
    environment["USER"] = NSUserName()
    environment["DISABLE_AUTOUPDATER"] = "1"
    environment["PATH"] =
        home.path + "/.local/bin:" + (environment["PATH"] ?? "/usr/bin:/bin")
    task.environment = environment
    task.standardInput = FileHandle(fileDescriptor: slave, closeOnDealloc: false)
    task.standardOutput = FileHandle(fileDescriptor: slave, closeOnDealloc: false)
    task.standardError = FileHandle(fileDescriptor: slave, closeOnDealloc: false)

    do {
        try task.run()
    } catch {
        close(master)
        close(slave)
        return nil
    }
    close(slave)

    defer {
        _ = writeAll(master, "\u{03}")
        stop(task)
        close(master)
    }

    let deadline = ProcessInfo.processInfo.systemUptime + claudeTimeout
    var buffer = Data()
    var promptSeen: TimeInterval?
    var commandSent: TimeInterval?
    var returnSent = false

    while true {
        let output = String(decoding: buffer, as: UTF8.self)
        if !returnSent && plainText(output).localizedCaseInsensitiveContains("trust") {
            return nil
        }
        if promptSeen == nil, output.contains("❯") {
            promptSeen = ProcessInfo.processInfo.systemUptime
        }
        if returnSent, claudeComplete(output) { return output }

        let now = ProcessInfo.processInfo.systemUptime
        if now >= deadline { break }

        if let promptSeen, commandSent == nil, now >= promptSeen + 1.5 {
            guard writeAll(master, "/usage") else { break }
            commandSent = now
        }
        if let commandSent, !returnSent, now >= commandSent + 0.35 {
            guard writeAll(master, "\r") else { break }
            returnSent = true
        }

        let next: TimeInterval
        if let promptSeen, commandSent == nil {
            next = promptSeen + 1.5
        } else if let commandSent, !returnSent {
            next = commandSent + 0.35
        } else {
            next = deadline
        }
        let wait = max(0, min(deadline, next) - ProcessInfo.processInfo.systemUptime)
        let milliseconds = Int32(max(1, min(wait * 1000, 100)))
        var descriptor = pollfd(fd: master, events: Int16(POLLIN), revents: 0)
        let ready = poll(&descriptor, 1, milliseconds)
        if ready > 0 {
            if descriptor.revents & Int16(POLLIN | POLLHUP | POLLERR) != 0 {
                if !readAvailable(master, into: &buffer) { break }
            }
        } else if ready < 0, errno != EINTR {
            break
        }
    }

    return String(decoding: buffer, as: UTF8.self)
}

private func claudeComplete(_ output: String) -> Bool {
    let readings = claudeReadings(from: output)
    return readings.count == 2 && readings.allSatisfy { $0.resetDescription != nil }
}

private func readAvailable(_ fd: Int32, into buffer: inout Data) -> Bool {
    var chunk = [UInt8](repeating: 0, count: 4096)
    while buffer.count < 1_048_576 {
        let count = chunk.withUnsafeMutableBytes { read(fd, $0.baseAddress, $0.count) }
        if count > 0 {
            buffer.append(contentsOf: chunk[0..<count])
        } else if count == 0 {
            return false
        } else if errno == EAGAIN || errno == EWOULDBLOCK {
            return true
        } else if errno == EINTR {
            continue
        } else {
            return false
        }
    }
    return false
}

private func writeAll(_ fd: Int32, _ text: String) -> Bool {
    let bytes = Array(text.utf8)
    var offset = 0
    while offset < bytes.count {
        let written = bytes.withUnsafeBytes { buffer in
            write(fd, buffer.baseAddress!.advanced(by: offset), bytes.count - offset)
        }
        if written > 0 {
            offset += written
        } else if written < 0, errno == EINTR {
            continue
        } else {
            return false
        }
    }
    return true
}

private func stop(_ task: Process) {
    if task.isRunning { task.terminate() }
    for _ in 0..<20 {
        if !task.isRunning { break }
        usleep(50_000)
    }
    if task.isRunning { kill(task.processIdentifier, SIGKILL) }
    task.waitUntilExit()
}
