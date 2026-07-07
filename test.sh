#!/bin/bash
# Runs the unit tests with the Command Line Tools toolchain — no Xcode needed.
# The pomodoro state machine (PomodoroEngine) compiles together with a tiny
# assertion harness into a plain test executable.
set -euo pipefail
cd "$(dirname "$0")"

BUILD_DIR="build"
mkdir -p "$BUILD_DIR"

swiftc \
  -sdk "$(xcrun --show-sdk-path)" \
  -o "$BUILD_DIR/pomodoro-tests" \
  Sources/PomodoroEngine.swift \
  Tests/*.swift

"$BUILD_DIR/pomodoro-tests"
