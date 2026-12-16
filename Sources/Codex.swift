import Darwin
import Foundation

private let codexBinary = "/opt/homebrew/bin/codex"
private let codexLiveTimeout: TimeInterval = 15

func liveCodexUsage() -> [Meter] {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: codexBinary)
    process.arguments = ["app-server"]
    var env = ProcessInfo.processInfo.environment
    env["PATH"] = NSHomeDirectory() + "/.local/bin:/opt/homebrew/bin:" + (env["PATH"] ?? "/usr/bin:/bin")
    process.environment = env
    process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser

    let input = Pipe()
    let output = Pipe()
    process.standardInput = input
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)

    let exited = DispatchSemaphore(value: 0)
    process.terminationHandler = { _ in exited.signal() }
    do {
        try process.run()
    } catch {
        return []
    }
    defer {
        try? input.fileHandleForWriting.close()
        // EOF lets the app server finish pending work and exit normally.
        if exited.wait(timeout: .now() + 1) == .timedOut && process.isRunning {
            process.terminate()
            if exited.wait(timeout: .now() + 1) == .timedOut && process.isRunning {
                kill(process.processIdentifier, SIGKILL)
            }
        }
        process.waitUntilExit()
        try? output.fileHandleForReading.close()
    }

    let deadline = Date().addingTimeInterval(codexLiveTimeout)
    let fd = output.fileHandleForReading.fileDescriptor
    var buffer = Data()

    let initialize =
        #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"clientInfo":{"name":"UsageBar","version":"1.0"}}}"#
    guard writeCodexLine(initialize, to: input),
        let hello = readCodexReply(fd: fd, id: 1, buffer: &buffer, deadline: deadline),
        let helloObject = try? JSONSerialization.jsonObject(with: hello) as? [String: Any],
        helloObject["error"] == nil
    else { return [] }

    guard writeCodexLine(#"{"jsonrpc":"2.0","method":"initialized"}"#, to: input),
        writeCodexLine(
            #"{"jsonrpc":"2.0","id":2,"method":"account/rateLimits/read","params":{}}"#, to: input),
        let response = readCodexReply(fd: fd, id: 2, buffer: &buffer, deadline: deadline)
    else { return [] }

    return parseCodexUsage(response)
}

func parseCodexUsage(_ data: Data) -> [Meter] {
    guard let response = try? JSONDecoder().decode(CodexRPCResponse.self, from: data),
        let limits = response.result?.rateLimits
    else { return [] }
    return [limits.primary, limits.secondary].compactMap { window in
        guard let window, let minutes = window.windowDurationMins,
            let used = window.usedPercent
        else { return nil }
        return Meter(
            minutes: minutes, used: used,
            reset: window.resetsAt.map(Date.init(timeIntervalSince1970:)))
    }
}

private func writeCodexLine(_ line: String, to pipe: Pipe) -> Bool {
    guard let data = (line + "\n").data(using: .utf8) else { return false }
    return (try? pipe.fileHandleForWriting.write(contentsOf: data)) != nil
}

private func readCodexReply(fd: Int32, id: Int, buffer: inout Data, deadline: Date) -> Data? {
    while let line = readCodexLine(fd: fd, buffer: &buffer, deadline: deadline) {
        guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
            let replyID = object["id"] as? Int, replyID == id
        else { continue }
        return line
    }
    return nil
}

private func readCodexLine(fd: Int32, buffer: inout Data, deadline: Date) -> Data? {
    while true {
        if let newline = buffer.firstIndex(of: 10) {
            let line = Data(buffer[buffer.startIndex..<newline])
            buffer.removeSubrange(buffer.startIndex...newline)
            if !line.isEmpty { return line }
            continue
        }
        let remaining = deadline.timeIntervalSinceNow
        guard remaining > 0 else { return nil }
        var descriptor = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        let milliseconds = Int32(min(remaining * 1000, Double(Int32.max)))
        let ready = poll(&descriptor, 1, max(1, milliseconds))
        if ready < 0 {
            if errno == EINTR { continue }
            return nil
        }
        if ready == 0 { return nil }

        var chunk = [UInt8](repeating: 0, count: 4096)
        let count = chunk.withUnsafeMutableBytes { read(fd, $0.baseAddress, $0.count) }
        if count > 0 {
            buffer.append(contentsOf: chunk[0..<count])
        } else if count == 0 {
            return nil
        } else if errno != EINTR {
            return nil
        }
    }
}

private struct CodexRPCResponse: Decodable {
    let result: Result?
    struct Result: Decodable {
        let rateLimits: RateLimits?
    }
    struct RateLimits: Decodable {
        let primary: RateWindow?
        let secondary: RateWindow?
    }
}

private struct RateWindow: Decodable {
    let windowDurationMins: Int?
    let usedPercent: Double?
    let resetsAt: TimeInterval?
}

func cachedCodexUsage() -> [Meter] {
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
