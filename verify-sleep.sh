#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"

CHECK_DIR="$(mktemp -d)"
trap 'rm -rf "$CHECK_DIR"' EXIT

xcrun swiftc \
  TrackApp-IOS/Models/DomainTypes.swift \
  TrackApp-IOS/Domain/RecoveryInsight.swift \
  TrackApp-IOS/Domain/SleepNight.swift \
  TrackApp-IOS/Domain/SleepScore.swift \
  TrackApp-IOS/Domain/SleepFactors.swift \
  Tests/SleepRegression.swift \
  -o "$CHECK_DIR/sleep-regression"

"$CHECK_DIR/sleep-regression"
