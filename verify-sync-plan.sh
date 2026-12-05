#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"

CHECK_DIR="$(mktemp -d)"
trap 'rm -rf "$CHECK_DIR"' EXIT

xcrun swiftc \
  TrackApp-IOS/Domain/SyncPlan.swift \
  Tests/SyncPlanRegression.swift \
  -o "$CHECK_DIR/sync-plan-regression"

"$CHECK_DIR/sync-plan-regression"
