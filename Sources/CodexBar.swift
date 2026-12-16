import Foundation

extension Provider {
    func read() -> [Meter] {
        guard let usage = fetch() else { return self == .codex ? codexUsage() : [] }
        return [usage.primary, usage.secondary, usage.tertiary].compactMap { window in
            guard let window else { return nil }
            let reset = parseReset(window.resetsAt, description: window.resetDescription)
            return Meter(
                minutes: window.windowMinutes ?? 0, used: window.usedPercent, reset: reset,
                estimated: usage.dataConfidence == "estimated")
        }
    }

    private func fetch() -> Usage? {
        let (id, source): (String, String)
        switch self {
        case .codex: (id, source) = ("codex", "oauth")
        case .claude: (id, source) = ("claude", "cli")
        case .go: (id, source) = ("opencodego", "api")
        }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/codexbar")
        task.arguments = ["usage", "--provider", id, "--source", source, "--format", "json"]
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = NSHomeDirectory() + "/.local/bin:/opt/homebrew/bin:" + (env["PATH"] ?? "/usr/bin:/bin")
        task.environment = env
        task.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        task.standardInput = FileHandle.nullDevice
        do {
            try task.run()
            DispatchQueue.global().asyncAfter(deadline: .now() + 50) {
                if task.isRunning { task.terminate() }
            }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            task.waitUntilExit()
            guard task.terminationStatus == 0 else { return nil }
            return try JSONDecoder().decode([Response].self, from: data).first { $0.provider == id }?.usage
        } catch { return nil }
    }
}

private struct Response: Decodable {
    let provider: String
    let usage: Usage?
}

private struct Usage: Decodable {
    let primary, secondary, tertiary: Window?
    let dataConfidence: String?
}

private struct Window: Decodable {
    let usedPercent: Double
    let windowMinutes: Int?
    let resetsAt, resetDescription: String?

}
