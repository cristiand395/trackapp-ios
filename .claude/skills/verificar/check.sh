#!/bin/zsh
# Verificación completa en un solo comando: build, tests de regresión y lint.
# Imprime solo lo que falla y termina con código distinto de 0 si algo falla.
#   .claude/skills/verificar/check.sh            # todo
#   .claude/skills/verificar/check.sh --no-build # tests y lint (segundos)
set -uo pipefail
cd "$(dirname "$0")/../../.."

SIM="${TRACKAPP_SIM:-7787D56E-7A00-4C48-893B-8EA3C7DE7182}"   # iPhone 18 Pro (iOS 27)
FAILED=()

if [[ "${1:-}" != "--no-build" ]]; then
  echo "▸ Build (simulador)…"
  OUT="$(xcodebuild -project TrackApp-IOS.xcodeproj -scheme TrackApp-IOS \
    -destination "platform=iOS Simulator,id=$SIM" build 2>&1)"
  if ! echo "$OUT" | grep -q "BUILD SUCCEEDED"; then
    echo "$OUT" | grep -E "error:" | sort -u | head -20
    FAILED+=(build)
  fi
fi

echo "▸ Tests (verify-*.sh)…"
for s in verify-*.sh; do
  OUT="$(./"$s" 2>&1)" || { echo "✗ $s"; echo "$OUT" | tail -10; FAILED+=("$s"); }
done

# Solo las reglas de .swift-format: los avisos de formato (sangría, saltos de línea,
# espacios, comas finales, longitud) se descartan porque el código no sigue el
# formateador y reformatear todo el repo no compensa.
echo "▸ Lint (swift-format)…"
LINT="$(xcrun swift-format lint -r -p TrackApp-IOS Shared TrackAppWatch Tests 2>&1 \
  | grep -vE '\[(Indentation|AddLines|RemoveLine|Spacing|TrailingComma|TrailingWhitespace|LineLength)\]')"
if [[ -n "$LINT" ]]; then
  echo "$LINT" | head -30
  FAILED+=(lint)
fi

if (( ${#FAILED[@]} )); then
  echo "✗ Falla: ${FAILED[*]}"
  exit 1
fi
echo "✓ Todo pasa."
