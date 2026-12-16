import Foundation

func testClaudeCache() {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let iso = ISO8601DateFormatter()
    func cache(age: Int, account: String = "a", hoursLeft: Int = 1) -> Data {
        let session = iso.string(from: now.addingTimeInterval(Double(hoursLeft * 3600)))
        let week = iso.string(from: now.addingTimeInterval(86400))
        return Data(
            """
            {"oauthAccount":{"accountUuid":"a"},"cachedUsageUtilization":{
                "accountUuid":"\(account)","fetchedAtMs":\((1_800_000_000 - age) * 1000),
                "utilization":{
                    "five_hour":{"utilization":20,"utilization_precise":19.4,"resets_at":"\(session)"},
                    "seven_day":{"utilization":47,"resets_at":"\(week)"}
                }
            }}
            """.utf8)
    }

    let fresh = ClaudeReader().read(cache: cache(age: 179), now: now) { fatalError("Unexpected query") }
    precondition(fresh.map(\.minutes) == [300, 10080])
    precondition(fresh.map(\.used) == [19.4, 47])
    precondition(fresh.allSatisfy { !$0.estimated })

    let stale = cache(age: 181)
    let live = ClaudeReader().read(cache: stale, now: now) { [Meter(minutes: 300, used: 32, reset: nil)] }
    precondition(live.map(\.used) == [32])
    let fallback = ClaudeReader().read(cache: stale, now: now) { [] }
    precondition(fallback.map(\.used) == [19.4, 47])
    precondition(fallback.allSatisfy { $0.estimated })
    let expired = ClaudeReader().read(cache: cache(age: 181, hoursLeft: 0), now: now) { [] }
    precondition(expired.map(\.minutes) == [10080])

    let reader = ClaudeReader()
    let updated = fresh.map { Meter(minutes: $0.minutes, used: 35, reset: $0.reset) }
    _ = reader.read(cache: stale, now: now) { updated }
    let recent = reader.read(cache: stale, now: now.addingTimeInterval(60)) { fatalError("Repeated query") }
    precondition(recent.map(\.used) == [35, 35])
    let changed = Data(
        String(decoding: stale, as: UTF8.self).replacingOccurrences(of: #""a""#, with: #""b""#).utf8)
    let switched = reader.read(cache: changed, now: now) { [] }
    precondition(switched.map(\.used) == [19.4, 47])

    for invalid in [cache(age: 10, account: "b"), Data("invalid".utf8)] {
        var queried = false
        let result = ClaudeReader().read(cache: invalid, now: now) {
            queried = true
            return []
        }
        precondition(queried && result.isEmpty)
    }
}
