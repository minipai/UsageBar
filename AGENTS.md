# UsageBar development guide

Use this file when changing or debugging UsageBar. [README.md](README.md) is
for people installing and using the app. Update it when user-visible behavior
or installation steps change. Keep implementation details and test instructions here.

Native Swift/AppKit menu bar app for Apple silicon Macs running macOS 15 or later.
The project lives in `~/Dev/UsageBar`. Run commands from this directory.
Keep all app UI, tooltips, and status messages in English.

## Build and verify

Use the macOS Swift toolchain and the supplied zsh scripts. No Xcode project or Swift package is required.

1. Run `./test.sh` for offline provider parsing, quota, elapsed-time, and reset tests.
2. Run `./build.sh` to compile all app sources, copy the logos, and ad hoc sign
   and verify the app. This overwrites the installed bundle at `~/Applications/UsageBar.app`.
3. Run `~/Applications/UsageBar.app/Contents/MacOS/UsageBar --check` to query
   live providers without opening the menu. Inspect the output for missing
   meters or unexpected values. The command can exit successfully with missing data.
4. For UI changes, quit the running copy via **Quit UsageBar**, then run
   `open ~/Applications/UsageBar.app`. Rebuilding alone leaves the old process running.
   Open the menu and verify that results update while it stays open.

## Behavior to preserve

- The menu bar shows Codex, Claude, and OpenCode Go in that order. Each logo
  is followed by a whole **used** percentage. Keep the menu bar compact.
- Codex and Claude use the raw 7-day percentage. For Go, a weekly allowance
  is half a monthly allowance. Show the tighter limit in weekly units.
  For valid percentages, use `max(weeklyUsed, 2 * monthlyUsed - 100)`.
  Regression case: 4% weekly and 69% monthly must yield **38%** in the menu
  bar. If either Go meter is missing, show `—`. Do not modify the underlying meters.
- The dropdown always shows raw values, including Go's separate 4% and 69%
  in the example. Keep the window label and countdown on the left
  (`7d Resets in 4d 2h`), percentage on the right, and progress bar below.
  Use `5h`, `7d`, and `30d`. Use provider reset dates even for the monthly window.
- Each progress bar has a neutral tick for the elapsed share of the reported window.
  Hide it for missing or expired resets. Crossing it does not change the bar color.
  Use the accent color below 90%, orange from 90% to below 100%, and red at 100% or above.
- Refresh on launch, wake, menu open, and every three minutes. Keep provider
  reads independent and skip overlapping reads for the same provider.
  The one-second menu timer updates countdowns and ticks only. Keep **Quit UsageBar**
  as the sole action. Omit token totals and manual refresh.

## Code map and troubleshooting

- `Sources/main.swift` owns the app lifecycle, refresh scheduling, and live
  check. Keep UI updates on the main run loop in both default and event
  tracking modes so an open menu receives results.
- `Sources/Menu.swift` renders the status image, menu sections, and meters.
  Logo filenames match provider raw values. Keep `Logos/LICENSE.txt` with the assets.
- `Sources/Usage.swift` holds quota math and formatting. Add regression cases
  to `Tests/main.swift` when changing weekly calculations.
- `Sources/Codex.swift` queries the local Codex app server via
  `account/rateLimits/read`. If that fails, use unexpired records under
  `$CODEX_HOME/sessions` (default `~/.codex/sessions`) and mark estimates with `≈`.
- `Sources/Claude.swift` compares the current account's `cachedUsageUtilization` in
  `~/.claude.json` with the last in-memory reading. Use both unexpired windows
  for up to 180 seconds before querying `/usage` in a temporary PTY. Never
  reuse another account's data. Mark stale fallback values with `≈`.
  Check terminal formatting and the all-models weekly section when the CLI changes.
  Never send a model prompt or accept a trust dialog on the user's behalf.
- `Sources/OpenCodeGo.swift` reads the active `opencode-go` credential from
  `~/.local/share/opencode/opencode.db` in read-only mode. Send it only to
  `https://opencode.ai/inference/go/v1/usage`. Never log credentials or commit
  live responses. Use synthetic fixtures for tests.
- `Sources/Reset.swift` parses ISO timestamps and Claude CLI descriptions.
  Resolve partial dates once when reading data, using the supplied time zone.
  Reject stale dates that would roll beyond the quota window. Cover midnight,
  New Year, and fractional seconds in `Tests/ResetTests.swift`.
