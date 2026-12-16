import AppKit

if CommandLine.arguments.contains("--check") {
    for provider in Provider.allCases {
        let meters = provider.read()
        print(provider.name, provider.weeklyPercent(meters))
        for meter in meters { print(meter.title, meter.percent, meter.countdown) }
    }
    exit(0)
}

let app = NSApplication.shared
let controller = UsageBar()
app.delegate = controller
app.run()

final class UsageBar: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var ticker: Timer?
    private var reading = Set<Provider>()
    private var results: [Provider: [Meter]] = [:]
    private let logos = Provider.allCases.map { NSImage(named: $0.rawValue)! }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        status.menu = menu
        display()
        refresh()
        let timer = Timer.scheduledTimer(withTimeInterval: 180, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        timer.tolerance = 5
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(didWake(_:)), name: NSWorkspace.didWakeNotification, object: nil)
    }

    @objc private func didWake(_ notification: Notification) {
        refresh()
    }

    private func refresh() {
        for provider in Provider.allCases where reading.insert(provider).inserted {
            DispatchQueue.global(qos: .utility).async {
                let result = provider.read()
                RunLoop.main.perform(inModes: [.default, .eventTracking]) {
                    self.results[provider] = result
                    self.reading.remove(provider)
                    self.display()
                }
            }
        }
    }

    private func display() {
        let providers = Provider.allCases
        let values = providers.map { provider in
            guard let meters = results[provider] else { return "…" }
            return provider.weeklyPercent(meters)
        }
        let button = status.button!
        button.image = UsageMenu.weeklyImage(values, logos: logos)
        let summary =
            "Weekly usage · " + zip(providers, values).map { $0.name + " " + $1 }.joined(separator: " · ")
        button.toolTip = summary + "\nOpenCode Go accounts for the monthly limit."
        button.setAccessibilityLabel(summary)
        UsageMenu.populate(status.menu!, results: results, logos: logos)
    }

    func menuWillOpen(_ menu: NSMenu) {
        refresh()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak menu] _ in
            menu?.items.forEach { ($0.view as? MeterView)?.update() }
        }
        timer.fire()
        RunLoop.main.add(timer, forMode: .eventTracking)
        ticker = timer
    }

    func menuDidClose(_ menu: NSMenu) {
        ticker?.invalidate()
        ticker = nil
    }

}

extension Provider {
    private static let claudeReader = ClaudeReader()

    func read() -> [Meter] {
        switch self {
        case .codex:
            let meters = liveCodexUsage()
            return meters.isEmpty ? cachedCodexUsage() : meters
        case .claude:
            return Self.claudeReader.read()
        case .go:
            return goUsage()
        }
    }
}
