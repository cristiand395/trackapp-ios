#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"

CHECK_DIR="$(mktemp -d)"
trap 'rm -rf "$CHECK_DIR"' EXIT

xcrun swiftc \
  TrackApp-IOS/Models/ExerciseTaxonomy.swift \
  TrackApp-IOS/Domain/GymPlaces.swift \
  TrackApp-IOS/Domain/TrainingPreferences.swift \
  TrackApp-IOS/Domain/SetMethods.swift \
  TrackApp-IOS/Domain/ExerciseProgression.swift \
  TrackApp-IOS/Domain/ExerciseRecords.swift \
  TrackApp-IOS/Domain/ExerciseSubstitutes.swift \
  TrackApp-IOS/Domain/DeloadAdvisor.swift \
  TrackApp-IOS/Domain/StrengthStandards.swift \
  TrackApp-IOS/Domain/WeeklyMuscleVolume.swift \
  TrackApp-IOS/Domain/SkillLadder.swift \
  TrackApp-IOS/Domain/ClassResult.swift \
  TrackApp-IOS/Domain/RoutineBackup.swift \
  TrackApp-IOS/Domain/GuidedRoutine.swift \
  Shared/SavedRoutine.swift \
  Shared/RepMax.swift \
  TrackAppWatch/RunModel.swift \
  Tests/TrainingEngineRegression.swift \
  -o "$CHECK_DIR/training-engine-regression"

"$CHECK_DIR/training-engine-regression"
