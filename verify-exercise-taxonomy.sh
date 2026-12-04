#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"

CHECK_DIR="$(mktemp -d)"
trap 'rm -rf "$CHECK_DIR"' EXIT

xcrun swiftc -O \
  TrackApp-IOS/Models/ExerciseTaxonomy.swift \
  TrackApp-IOS/Models/ExerciseSeed.swift \
  TrackApp-IOS/Domain/ExerciseSearch.swift \
  TrackApp-IOS/Domain/WeeklyMuscleVolume.swift \
  TrackApp-IOS/Domain/GymPlaces.swift \
  TrackApp-IOS/Domain/TrainingPreferences.swift \
  Tests/ExerciseTaxonomyRegression.swift \
  -o "$CHECK_DIR/exercise-taxonomy-regression"

"$CHECK_DIR/exercise-taxonomy-regression" "${1:-TrackApp-IOS/Resources/ExerciseBank.json}"
