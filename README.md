# UsageBar

UsageBar shows how much of your weekly AI coding allowance you've used, right in
the Mac menu bar. Click the icons to see shorter limits, reset countdowns, and
whether you're using your allowance faster than time is passing.

<p align="center">
  <img src="docs/usagebar.png" width="300" alt="UsageBar showing Codex, Claude, and OpenCode Go usage bars, elapsed-time markers, and reset countdowns">
</p>

## Read the menu bar

From left to right, the icons represent **Codex**, **Claude**, and **OpenCode Go**.
Higher percentages mean less headroom. Hover over the icons to see the names.

Codex and Claude show the percentage of your weekly allowance used. OpenCode Go
also accounts for the monthly cap, so you can tell when it will limit you first.

**Why might Go show 38% in the menu bar but 4% in the dropdown?**
Suppose you've used 4% this week and 69% this month. A week’s allowance is half
a month’s, so the remaining 31% of your month covers 62% of a week. Until a
limit resets, only 62% of a week's allowance is available under those two caps.
The menu bar shows the other **38%**. The dropdown keeps the original readings.
The separate 5-hour limit can still pause usage sooner.

## Check your pace

Click the menu bar to see each provider's limits. A row such as
`7d  Resets in 2d 8h    45%` means you've used 45% of your weekly allowance
and it resets in two days and eight hours.

- The **filled bar** shows usage. The **thin vertical tick** shows elapsed time.
  If the fill extends past the tick, you're using your allowance faster than
  an even pace. The tick disappears when the reset time is unknown or has passed.
- `5h`, `7d`, and `30d` label the five-hour, weekly, and monthly limits.
  Each countdown uses the provider's reset time.
- UsageBar refreshes when it starts, when your Mac wakes, every three minutes,
  and whenever you open the menu. Leave it open to see new readings arrive.

## Install and launch

You'll need an Apple silicon Mac running macOS 15 or later, Apple's Command Line
Tools for building the app, and the [CodexBar CLI](https://github.com/steipete/CodexBar)
at `/opt/homebrew/bin/codexbar`. Set up the services you use in CodexBar.
UsageBar uses your existing Codex login, Claude Code CLI login, and OpenCode Go
API configuration through CodexBar.

In Terminal, open the folder containing this README and run:

```sh
./build.sh
open ~/Applications/UsageBar.app
```

Look in the menu bar for the three icons. UsageBar has no Dock icon.
To update, choose **Quit UsageBar** and run the same commands again.
To uninstall, quit and move `~/Applications/UsageBar.app` to the Trash.

## Missing readings

| Display | What to do |
| --- | --- |
| `…` or `Loading…` | Leave the menu open while the provider responds. |
| `≈` | Treat the value as an estimate. Codex can fall back to local session records. |
| `—` or `Usage unavailable` | Check that CodexBar can read the account, then reopen the menu. Go needs both weekly and monthly readings. |
| `Reset unknown` or `Awaiting update` | The reset time is missing or has passed. Reopen the menu to request a fresh reading. |

## License

UsageBar is available under the [MIT License](LICENSE).
The provider icons come from LobeHub and retain their [MIT notice](Logos/LICENSE.txt).
