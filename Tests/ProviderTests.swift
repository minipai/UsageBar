import Foundation

func testProviders() {
    let codex = Data(
        """
        {"id":2,"result":{"rateLimits":{
          "primary":{"windowDurationMins":300,"usedPercent":26,"resetsAt":2000000000},
          "secondary":{"windowDurationMins":10080,"usedPercent":7,"resetsAt":2000100000}
        }}}
        """.utf8)
    let limits = parseCodexUsage(codex)
    precondition(limits.map(\.minutes) == [300, 10080])
    precondition(limits.map(\.used) == [26, 7])
    precondition(limits.first?.reset == Date(timeIntervalSince1970: 2_000_000_000))

    let claude = """
        Current session
          \u{1B}[34m████▌┃\u{1B}[0m19% used
          Resets 11:30am (Australia/Melbourne)
        Current week (all models)
          █████████▌┃47%used
          Resets Dec 19 at 5pm (Australia/Melbourne)
        Current week (Sonnet only)
          2% used
        """
    let windows = parseClaudeUsage(claude)
    precondition(windows.map(\.minutes) == [300, 10080])
    precondition(windows.map(\.used) == [19, 47])

    let go = Data(
        """
        {"usage":{
          "rolling":{"percent":0,"resetsAt":"2027-01-01T00:00:00.000Z"},
          "weekly":{"percent":4,"resetsAt":"2027-01-04T00:00:00.000Z"},
          "monthly":{"percent":69,"resetsAt":"2027-01-15T00:00:00.000Z"}
        }}
        """.utf8)
    let meters = parseGoUsage(go)
    precondition(meters.map(\.minutes) == [300, 10080, 43200])
    precondition(meters.allSatisfy { $0.reset != nil })
    precondition(Provider.go.weeklyPercent(meters) == "38%")
    precondition(parseGoUsage(Data()).isEmpty)
    precondition(parseCodexUsage(Data()).isEmpty)
    precondition(parseClaudeUsage("Please sign in").isEmpty)
}
