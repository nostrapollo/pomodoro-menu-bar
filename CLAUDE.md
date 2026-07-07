# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

Pomodoro is a macOS menu bar pomodoro focus timer (Swift/AppKit, zero dependencies). It runs as an accessory app (no Dock icon) showing a live countdown in the menu bar: 🍅 during focus, ☕️ during breaks. Classic cycle: focus → short break (auto-started), long break after every 4th completed session, next focus started manually.

## Build & Run

```bash
./build.sh
open build/Pomodoro.app
```

Builds with the Command Line Tools toolchain only — no Xcode, no xcodeproj, no SPM. `build.sh` compiles `Sources/*.swift` with `swiftc`, assembles the bundle by hand (`Info.plist`, `PkgInfo`), and ad-hoc signs it. Ad-hoc signing is fine for running locally but not distributable/notarizable.

## Testing

```bash
./test.sh
```

Tests run with the Command Line Tools alone — no Xcode or XCTest. `test.sh` compiles the pure logic (`Sources/PomodoroEngine.swift`) together with `Tests/` (a small assertion harness, `TestHarness.swift`, plus `main.swift` runner) into a plain executable and runs it. Time-dependent tests inject a fixed `now` — never assert against the wall clock. Add new cases to the existing `run*Tests()` functions or register a new one in `Tests/main.swift`.

## Architecture

Two layers, split by testability:

- **`Sources/PomodoroEngine.swift`** — the state machine. Pure Foundation, injectable clock (`at now: Date` parameters), no timers, no persistence, no AppKit. Deadline-based countdown (`endDate`), so it never drifts regardless of tick cadence. Phase transitions return a `PhaseCompletion` value the UI layer reacts to. `completedFocusSessions` drives the long-break cadence and is seeded from persistence at launch. All timer behavior changes belong here, with tests.
- **`Sources/main.swift`** — the AppKit shell: `AppDelegate` owning the `NSStatusItem`, a 0.5s tick timer (added to `.common` run-loop mode so it updates while the menu is open), the menu, notifications (`UNUserNotificationCenter` + Glass sound), and UserDefaults persistence (durations via `PomodoroConfig`, daily session counter keyed by date).

**Status item clicks:** the menu is NOT permanently attached to the status item. Clicks hit an action so a double-click can restart the current phase; a single left-click opens the menu after `NSEvent.doubleClickInterval`, right-click opens it immediately. The menu is re-attached in `showMenu()` and detached in `menuDidClose` — keep that invariant or clicks stop reaching the action.

## Key Patterns

- All persistence is UserDefaults. Skipped focus sessions are silent and don't count toward the long-break cycle.
- Pure Apple frameworks only: AppKit, UserNotifications, Foundation.
- Bundle ID: `com.pomodoro.menubar`. Min macOS 13.0. `LSUIElement` (no Dock icon).

## Git Conventions

- Conventional commits: `feat:`, `fix:`, `docs:`, `refactor:`, `test:`
