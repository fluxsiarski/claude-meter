<p align="center">
  <img src="docs/images/icon.png" width="110" alt="Claude Meter app icon">
</p>

<h1 align="center">Claude Meter</h1>

<p align="center">
  Your Claude usage limits, living on your iPhone home screen.<br>
  <strong>Zero tokens · zero servers · zero dollars.</strong>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/iOS-17%2B-black?logo=apple" alt="iOS 17+">
  <img src="https://img.shields.io/badge/SwiftUI-WidgetKit-F05138?logo=swift&logoColor=white" alt="SwiftUI + WidgetKit">
  <img src="https://img.shields.io/badge/AI%20calls-0-5DD88E" alt="Zero AI calls">
  <img src="https://img.shields.io/badge/license-MIT-blue" alt="MIT license">
</p>

<p align="center">
  <img src="docs/images/widget-medium.png" width="620" alt="The Claude Meter medium widget on an iPhone home screen">
</p>

---

If you use **Claude Pro or Max**, you know the dance: *how much of my 5-hour window is left? Did I just burn the week?* The numbers exist — but they live inside Claude Code's status line, on your Mac, in a terminal.

**Claude Meter** puts them on your iPhone: two bars — your **session** (5-hour) and **week** (7-day) usage — with live countdowns to each reset, on the home screen *and* the lock screen. Plus a rotating pixel mascot, because why not.

<p align="center">
  <img src="docs/images/mascots.png" width="640" alt="The pixel mascots">
</p>

## The trick — how this can be free

Claude Code hands its status-line script a small JSON packet that includes your live rate-limit numbers. **Reading it costs zero tokens** — it's metadata, like glancing at a battery percentage. From there:

```mermaid
flowchart LR
    A["🖥️ Mac<br>Claude Code status line<br>reads your usage %"] -->|"pushes (throttled)"| B["☁️ Secret GitHub Gist<br>one tiny JSON file<br>(your private mailbox)"]
    B -->|fetches| C["📱 iPhone widget<br>two bars + countdowns"]
```

No API keys on the phone, no servers to run, no AI calls, nothing to pay for. The "backend" is a single secret Gist with ~120 bytes of JSON in it.

## Features

| | |
|---|---|
| 📊 **Two bars** | Session (5 h) and week (7 d) usage with color levels — green → amber → red |
| ⏱️ **Live countdowns** | "Resets in 2 hr, 10 min" — precomputed frames keep ticking even when iOS naps |
| 👆 **Tap to refresh** | An iOS 17 interactive button: instant re-fetch, guaranteed by the system, doesn't touch the widget refresh budget |
| 🔒 **Lock screen set** | Concentric dual-ring (week outside, session inside), linear gauges, and an inline one-liner |
| 🧠 **Self-correcting** | Bars drop to 0% at the reset moment even if the widget can't reach the network |
| 🕰️ **Honest freshness** | "Updated X ago" shows when your *Mac* last pushed — it never pretends stale data is fresh |
| 🤖 **Your mascots** | Drop PNGs in a folder, run one script — the widget rotates through them every ~20 min |
| 🔋 **Battery-friendly** | Throttled pushes on the Mac, budget-aware reloads on the phone |

<p align="center">
  <img src="docs/images/app.png" width="260" alt="The companion app — two bars and a refresh button">
</p>

## Setup

**What you need:** a Mac running [Claude Code](https://claude.com/claude-code) with a **Claude Pro or Max** plan · an iPhone on iOS 17+ · a recent Xcode · a GitHub account · a free Apple ID · [Homebrew](https://brew.sh) for the two CLI tools below.

### Part 1 — the Mac sensor (~5 min)

```bash
# 1. Tools (skip what you already have)
brew install gh jq
gh auth login

# 2. Get the project
git clone https://github.com/fluxsiarski/claude-meter.git
cd claude-meter

# 3. One command does the rest:
#    creates your secret Gist mailbox, writes your personal Config.swift
#    (gitignored — your URL stays on your machine), installs the pusher script
bash scripts/setup-gist.sh
```

The script also wires the status line into `~/.claude/settings.json` for you (your old file gets backed up right next to it). Prefer doing it by hand? Merge just this key into the file's existing top-level `{ }` — don't paste a second pair of braces:

```json
"statusLine": {
  "type": "command",
  "command": "/Users/YOUR-MAC-USERNAME/.claude/claudemeter-statusline.sh"
}
```

Use Claude Code once (any prompt) — you'll see the meter appear at the bottom of your terminal:

<p align="center">
  <img src="docs/images/statusline.png" width="700" alt="The Claude Meter status line in the terminal">
</p>

Then verify your mailbox got mail:

```bash
curl -s "$(grep rawURL ClaudeMeter/Config.swift | cut -d'"' -f2)" | jq
```

You should see your real `session_pct` / `week_pct`. The Mac side is done — from now on, every time you use Claude Code, your numbers are pushed automatically (throttled: only when something changed, or every 5 minutes at most).

> **How it works:** the status-line script prints a usage meter in your terminal *and* quietly pushes the four numbers to the Gist in the background. Claude Code runs it on every interaction — that's the "sensor".

### Part 2 — the iPhone widget (~15 min)

1. **Open** `ClaudeMeter.xcodeproj` in Xcode.
2. **Signing** — select the `ClaudeMeter` target → *Signing & Capabilities* → Team: **your Apple ID** (add it via Xcode → Settings → Accounts if it's not there). Repeat for the `ClaudeMeterWidgetExtension` target.
3. **Bundle IDs** — change them on **both** targets (they must be unique to you): the `ClaudeMeter` target → `com.yourname.ClaudeMeter`, and the `ClaudeMeterWidgetExtension` target → `com.yourname.ClaudeMeter.ClaudeMeterWidget`. The widget's ID must be the app's ID plus a suffix — Xcode won't fix it for you.
4. **Plug in your iPhone**, pick it as the run destination, press **▶ Run**. First time only: enable Developer Mode when iOS asks (Settings → Privacy & Security → Developer Mode), and trust yourself in Settings → General → VPN & Device Management.
5. The app opens and shows your two bars — the pipeline works end to end. 🎉
6. **Add the widgets:** long-press the home screen → **Edit** → **Add Widget** (on iOS 17 it's a **+** button, top-left) → *Claude Meter* (small or medium). For the lock screen: long-press the clock → **Customize** → add the ring or the gauges.
7. In **Settings → General → Background App Refresh**: make sure it's ON, globally and for *Claude Meter*.

> ⚠️ **The free Apple ID catch:** apps signed with a free account expire after **7 days** — the widget freezes until you press ▶ Run again (phone plugged in, ~1 minute). A paid Apple Developer account ($99/yr) extends that to a year. There is no way around this; it's Apple's rule for free signing.

## How fresh is the data?

Honest answer: **iOS decides.** Apple gives every widget a budget of roughly 40–70 refreshes per day and treats refresh requests as suggestions. So the passive lag is typically 15–60 minutes. Claude Meter is built to be graceful about it:

- **Want it fresh now?** Tap the **"Usage" title** on a home widget, or the **ring/gauges** on the lock screen — an interactive App Intent re-fetches instantly (Apple guarantees this and exempts it from the budget). Lock-screen taps work once the phone is unlocked — a Face ID glance counts. Opening the app force-refreshes every widget too.
- Between refreshes, the widget plays pre-computed frames: countdowns keep counting, bars zero themselves at reset time, and "Updated X ago" keeps aging truthfully.
- If your Mac is asleep, the numbers can't change anyway — the last push is still the truth. ✨

## Make it yours — mascots

Drop your own PNGs (transparent background works best) into `Mascots/`, then:

```bash
bash import_mascots.sh
```

Rebuild, and the widget rotates through your set, changing every ~20 minutes. Empty folder? A code-drawn pixel robot fills in.

## Troubleshooting

| Symptom | Fix |
|---|---|
| Widget is a gray skeleton | Remove the widget → **reboot the phone** (don't skip) → re-add it |
| Shows "—" everywhere | First fetch hasn't happened — check `Config.swift` has *your* raw Gist URL and the phone has network |
| Stopped updating after ~a week | Free-signing expired — plug in and press ▶ Run again |
| Numbers feel stale | Tap the widget's title to refresh, or open the app; check Low Power Mode isn't on |
| Widget missing from the gallery | Launch the app once, then look again |
| `gh: command not found` during setup | `brew install gh && gh auth login` |
| Gist creation fails during setup | `gh auth refresh -s gist`, then re-run the script |

## Built with

SwiftUI + WidgetKit. A `TimelineProvider` fetches the Gist (5 s timeout, last-good cache in `UserDefaults`) and emits ~6 hours of timeline frames including exact reset boundaries; an `AppIntent` powers tap-to-refresh; the lock-screen ring is two trimmed `Circle()` strokes in vibrant monochrome. The Mac side is one bash script wired into Claude Code's `statusLine` hook.

Made by [**fluxsiarski**](https://github.com/fluxsiarski) — a first coding project, pair-built end-to-end with [Claude Code](https://claude.com/claude-code) (including this README). Unofficial hobby project; not affiliated with Anthropic.

## License

[MIT](LICENSE) — do whatever you like with it.
