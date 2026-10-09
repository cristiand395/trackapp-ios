#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"

CHECK_DIR="$(mktemp -d)"
trap 'rm -rf "$CHECK_DIR"' EXIT

xcrun swiftc \
  TrackApp-IOS/Models/DomainTypes.swift \
  TrackApp-IOS/Domain/TrendFilter.swift \
  TrackApp-IOS/Domain/WeightTrend.swift \
  TrackApp-IOS/Domain/WeighInWeek.swift \
  TrackApp-IOS/Domain/CompositionHistory.swift \
  Tests/BodyTrendRegression.swift \
  -o "$CHECK_DIR/body-trend-regression"

"$CHECK_DIR/body-trend-regression"
