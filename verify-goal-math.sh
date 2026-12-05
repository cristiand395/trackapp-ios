#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"

CHECK_DIR="$(mktemp -d)"
trap 'rm -rf "$CHECK_DIR"' EXIT

xcrun swiftc \
  TrackApp-IOS/Models/DomainTypes.swift \
  TrackApp-IOS/Domain/Recommendations.swift \
  TrackApp-IOS/Domain/NutritionTargets.swift \
  TrackApp-IOS/Domain/AdaptiveGoal.swift \
  TrackApp-IOS/Domain/BodyFat.swift \
  TrackApp-IOS/Domain/TrendFilter.swift \
  TrackApp-IOS/Domain/WeightTrend.swift \
  TrackApp-IOS/Domain/WaistTrend.swift \
  TrackApp-IOS/Domain/AdaptiveMaintenance.swift \
  TrackApp-IOS/Domain/MaintenanceResolver.swift \
  TrackApp-IOS/Domain/ActivityBurn.swift \
  TrackApp-IOS/Domain/StepShift.swift \
  TrackApp-IOS/Domain/GoalCoherence.swift \
  Tests/GoalMathRegression.swift \
  -o "$CHECK_DIR/goal-math-regression"

"$CHECK_DIR/goal-math-regression"
