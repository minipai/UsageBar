import Foundation

func testResets() {
    let iso = ISO8601DateFormatter()
    let now = iso.date(from: "2026-12-31T12:30:00Z")!  // Melbourne, 23:30
    precondition(parseReset("2026-12-31T12:30:00Z", description: nil) == now)
    precondition(parseReset("2026-12-31T12:30:00.500Z", description: nil) == now.addingTimeInterval(0.5))
    precondition(
        resetDate("Resets 12:15am (Australia/Melbourne) · 1h of 5h", now: now) == now.addingTimeInterval(2700)
    )
    precondition(
        resetDate("Resets Jan 1 at 5pm (Australia/Melbourne) · day 6 of 7", now: now)
            == iso.date(from: "2027-01-01T06:00:00Z"))
    precondition(resetDate("Resets 1pm (UTC)", now: now) == now.addingTimeInterval(1800))
    precondition(resetDate("Resets Dec 31 at 12:29pm (UTC)", now: now) == nil)
    precondition(resetDate("Resets 12:29pm (UTC)", now: now) == nil)
    precondition(parseReset("invalid", description: "unknown") == nil)
}
