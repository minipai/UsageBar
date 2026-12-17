import Foundation

testResets()
testProviders()
testClaudeCache()

func testWeekly(_ weekly: Double, _ monthly: Double, expected: String) {
    let week = Meter(minutes: 10080, used: weekly, reset: nil)
    let month = Meter(minutes: 43200, used: monthly, reset: nil)
    let meters = [week, month]
    precondition(Provider.go.weeklyPercent(meters) == expected)
    precondition(Provider.codex.weeklyPercent(meters) == week.percent)
    precondition(Provider.claude.weeklyPercent(meters) == week.percent)
    precondition(Provider.go.weeklyPercent([week]) == "—")
}

testWeekly(4, 69, expected: "38%")
testWeekly(65, 69, expected: "65%")
testWeekly(4, 0, expected: "4%")
testWeekly(0, 100, expected: "100%")
precondition(Provider.go.weeklyPercent([]) == "—")
precondition(Provider.codex.usageURL.absoluteString == "https://chatgpt.com/settings/usage")
precondition(Provider.claude.usageURL.absoluteString == "https://claude.ai/settings/usage")
precondition(Provider.go.usageURL.absoluteString == "https://opencode.ai/console/workspace")
let now = Date(timeIntervalSince1970: 1_800_000_000)
for minutes in [300, 10080, 43200] {
    let duration = TimeInterval(minutes * 60)
    let meter = Meter(minutes: minutes, used: 12, reset: now.addingTimeInterval(duration / 2))
    precondition(meter.elapsedFraction(at: now) == 0.5)
    precondition(meter.elapsedFraction(at: now.addingTimeInterval(-duration)) == 0)
    precondition(meter.elapsedFraction(at: now.addingTimeInterval(duration / 2)) == nil)
    precondition(meter.elapsedFraction(at: now.addingTimeInterval(duration)) == nil)
}
precondition(Meter(minutes: 300, used: 12, reset: nil).elapsedFraction(at: now) == nil)
for minutes in [0, -1] {
    let meter = Meter(minutes: minutes, used: 12, reset: now.addingTimeInterval(60))
    precondition(meter.elapsedFraction(at: now) == nil)
}
print("Provider, usage, reset and elapsed time tests passed")
