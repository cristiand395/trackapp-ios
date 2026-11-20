#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"

CHECK_DIR="$(mktemp -d)"
trap 'rm -rf "$CHECK_DIR"' EXIT

xcrun swiftc \
  TrackApp-IOS/Domain/SkinSchedule.swift \
  Tests/SkinScheduleRegression.swift \
  -o "$CHECK_DIR/skin-schedule-regression"

"$CHECK_DIR/skin-schedule-regression"
