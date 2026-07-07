# Pomodoro

A minimal macOS menu bar pomodoro focus timer. Pure AppKit, zero dependencies, no Dock icon.

🍅 `25:00` counts down in the menu bar during focus; ☕️ during breaks.

## Features

- Classic pomodoro cycle: focus → short break, with a long break every 4th session
- Start / pause / resume / skip / reset from the menu
- Configurable focus (15–50 min), short break, and long break durations (persisted)
- Notification + sound when a phase ends; breaks auto-start after focus
- Daily session counter (resets at midnight)

## Build

Requires only the Xcode Command Line Tools (no full Xcode):

```sh
./build.sh
open build/Pomodoro.app
```

To install: `cp -R build/Pomodoro.app /Applications/`

The app is ad-hoc signed, fine for running locally but not distributable/notarized.

## Testing

```sh
./test.sh
```

Tests build with the Command Line Tools alone (no Xcode required): the pomodoro state machine (`PomodoroEngine`) compiles into a small test executable with its own assertion harness. Time-dependent tests inject a fixed clock, so they're deterministic.

## Usage

Click the 🍅 in the menu bar:

- **Start Focus** (⌘S when menu open) begins a focus session
- **Pause / Resume**, **Skip**, **Restart**, **Reset** control the current phase

**Double-click** the menu bar item to restart the current phase from its full
duration (or start a fresh focus session when idle). Right-click opens the
menu instantly; a left click opens it after the double-click interval.

## License

MIT — see [LICENSE](LICENSE).
- Duration submenus set focus / break / long-break lengths
