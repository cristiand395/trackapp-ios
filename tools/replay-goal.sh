#!/bin/zsh
# Reproduce el motor de objetivo sobre el histórico real: qué mantenimiento y qué
# objetivo habría dado la app cada lunes con los datos que tenía ese día.
#   tools/replay-goal.sh                      (últimas 12 semanas de ~/TrackAppData/latest/export.json)
#   tools/replay-goal.sh ruta/export.json 20  (otro archivo, 20 semanas)
# Compila el código real de Domain/: sirve para ver el efecto de un cambio en el
# motor con tus números antes de instalarlo.
set -euo pipefail
cd "$(dirname "$0")/.."

EXPORT="${1:-$HOME/TrackAppData/latest/export.json}"
WEEKS="${2:-12}"
[[ -f "$EXPORT" ]] || { echo "✗ No existe $EXPORT (ejecuta tools/pull-data.sh)"; exit 1; }

BUILD_DIR="$(mktemp -d)"
trap 'rm -rf "$BUILD_DIR"' EXIT

xcrun swiftc -O \
  TrackApp-IOS/Models/DomainTypes.swift \
  TrackApp-IOS/Domain/Recommendations.swift \
  TrackApp-IOS/Domain/NutritionTargets.swift \
  TrackApp-IOS/Domain/AdaptiveGoal.swift \
  TrackApp-IOS/Domain/TrendFilter.swift \
  TrackApp-IOS/Domain/WeightTrend.swift \
  TrackApp-IOS/Domain/WaistTrend.swift \
  TrackApp-IOS/Domain/BodyFat.swift \
  TrackApp-IOS/Domain/AdaptiveMaintenance.swift \
  TrackApp-IOS/Domain/MaintenanceResolver.swift \
  TrackApp-IOS/Domain/ActivityBurn.swift \
  TrackApp-IOS/Domain/StepShift.swift \
  tools/replay/GoalReplay.swift \
  -o "$BUILD_DIR/goal-replay"

"$BUILD_DIR/goal-replay" "$EXPORT" "$WEEKS" | column -t -s $'\t'
