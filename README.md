# ZeRwN — macOS Desktop Pet Companion

**ZeRwN** is a lightweight, privacy-first native macOS desktop pet (Swift, SwiftUI, AppKit, EventKit) that stays on your desktop across Spaces and full-screen apps to help you stay focused and on top of your schedule.

## Features

- **Floating Animated Desktop Pet**
  - Always-on-top, borderless, transparent, non-focus-stealing `NSPanel`.
  - Three built-in vector animated styles: **Cyber Cat**, **Holo Bot**, and **Spirit Fox**.
  - Expressive states: Idle, Sleeping (quiet hours / idle), Wandering, Observing, Celebrating, Reminding, and Do Not Disturb.
  - Drag anywhere with gentle edge snapping and per-display position persistence.
  - Click-through mode, right-click context menu, and reliable `MenuBarExtra` anchor.
  - Respects macOS **Reduce Motion**.

- **On-Screen Calendar & Reminders Overlay (Apple + Google Calendar)**
  - Native **EventKit** integration for both macOS Apple Calendar and Reminders.
  - Direct **Google Calendar** sync merged and deduplicated with Apple Calendar via:
    - **Private iCal (`.ics`) secret address(es)** (zero OAuth setup, stored securely in Keychain, supports multiple calendars + recurring events), OR
    - **Google Calendar REST API v3 with OAuth 2.0 + PKCE** loopback sign-in (automatic token refresh, calendar picker, and native `hangoutLink` Meet extraction).
  - Speech-bubble HUD anchored above/below ZeRwN with auto-flipping, screen-edge clamping, and `Apple`/`Google` source badges.
  - Detects **Google Meet, Zoom, Microsoft Teams, Webex, Slack Huddle, Whereby, FaceTime, and Discord** links for one-click **Join**.
  - Interactive reminder cards with **Done** (writes completion back to EventKit), **Snooze** (10m / 30m / 1h), and **Dismiss**.
  - Subtle badge counter on the pet for high-priority open reminders.

- **Privacy-First Activity Monitoring & Suggestions**
  - Tracks frontmost app (`NSWorkspace`) and idle time (`CGEventSource`).
  - Optional (opt-in) **Accessibility** window-title classification for distinguishing productive vs. distracting browser tabs — raw window titles are never saved to disk or sent to any API.
  - Configurable category rules and exclusion/blocklist (password managers, incognito windows, banking apps).
  - Local rule engine detects high context-switching, distraction drift, >90m work without a break, late-night fatigue, and deep-work streaks.
  - Anti-nagging safeguards: global cooldown (adjusted by thumbs-up/down feedback), quiet hours, meeting/full-screen suppression.
  - Built-in **Daily & Weekly Digest** with focus score, category breakdown, top apps, context switches, longest focus block, and 3 takeaways.
  - Pluggable AI advisor: **Google Gemini API (`gemini-3.1-flash-lite`, default)**, **Local Rules Only (offline)**, **OpenAI-Compatible API**, or **Local Ollama** — API keys stored securely in macOS Keychain, receiving only anonymized aggregated counts (max 18-word tip).

- **Onboarding, Settings & Focus Sprint**
  - 4-step first-launch onboarding wizard.
  - 6-tab Settings window (General, Pet, Tracking & Privacy, Calendar & Reminders, AI Advisor, About & Diagnostics).
  - Quick 25m / 45m Focus Sprint timer inside ZeRwN's click popover.
  - Launch at Login via `SMAppService`.

## Project Structure

- `Sources/ZeRwNCore/` — Pure testable Swift library (models, classifier, meeting link parser, overlay layout math, storage, suggestion engine, AI advisors, Keychain helper, alert queue, digest builder).
- `Sources/ZeRwN/` — macOS app target (AppKit floating panel, animated pet views, EventKit & ActivityMonitor services, popover, overlays, digest, onboarding, settings).
- `Tests/ZeRwNCoreTests/` — Unit tests for core logic.
- `Resources/Info.plist` — Bundle metadata & Calendar/Reminders/Accessibility usage descriptions.
- `scripts/bundle_app.sh` — Builds and ad-hoc signs `dist/ZeRwN.app`.

## Build, Test & Run

Requires macOS 14+ and Swift 5.10+ (Xcode or Command Line Tools).

```bash
# Run unit tests
swift test

# Build & bundle dist/ZeRwN.app (release)
chmod +x scripts/bundle_app.sh
./scripts/bundle_app.sh release

# Launch ZeRwN
open dist/ZeRwN.app
```

To install permanently, drag `dist/ZeRwN.app` into `/Applications`. (Launch at Login via `SMAppService` works best when launched from `/Applications`.)

## macOS Permissions & Sandbox Note

- **Calendar & Reminders:** Prompted automatically during onboarding or from Settings → Calendar & Reminders.
- **Accessibility (optional):** Required only if you enable window-title classification for browser tabs. Because macOS restricts Accessibility APIs for sandboxed apps, this build runs **non-sandboxed** by default. You can keep window-title tracking off and still get full app-level productivity insights.

## Customizing Pet Assets

Edit `Sources/ZeRwN/PetCharacterView.swift` to add new `PetStyle` cases or tweak colors, proportions, animations, and state particles. Add the new case name in `Sources/ZeRwNCore/Models.swift` under `PetStyle`.
