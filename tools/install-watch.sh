#!/bin/bash
# Compila e instala la app del Apple Watch (TrackAppWatch) en el reloj emparejado.
#   tools/install-watch.sh            (busca el reloj solo)
#   tools/install-watch.sh <UDID>     (un reloj concreto)
#
# La app del reloj también va dentro de la del iPhone (sin eso el iPhone no la
# reconoce y no le manda las rutinas); esto la instala directamente en el reloj.
# Requisitos la primera vez: modo desarrollador activado en el reloj (Ajustes ›
# Privacidad y seguridad) y el reloj vinculado con el Mac desde el propio reloj.
# Caduca a los 7 días, como la del iPhone: reinstall.sh la reinstala al final.
set -e
set -o pipefail
cd "$(dirname "$0")/.."

WATCH="$1"
if [ -z "$WATCH" ]; then
  J="$(mktemp)"
  trap 'rm -f "$J"' EXIT
  xcrun devicectl list devices --json-output "$J" >/dev/null 2>&1 || true
  WATCH="$(python3 -c '
import json, sys
try:
    devices = json.load(open(sys.argv[1]))["result"]["devices"]
except Exception:
    devices = []
for d in devices:
    h = d.get("hardwareProperties", {})
    if h.get("platform") == "watchOS" and h.get("reality") == "physical":
        print(h.get("udid") or d["identifier"]); break
' "$J")"
fi
if [ -z "$WATCH" ]; then
  echo "· reloj: no aparece en devicectl (modo desarrollador y Xcode › Devices); no se instala"
  exit 0
fi

echo "▸ Compilando la app del reloj (Release)…"
OUT="$(xcodebuild -project TrackApp-IOS.xcodeproj -scheme TrackAppWatch \
  -destination "platform=watchOS,id=$WATCH" -configuration Release \
  -allowProvisioningUpdates ${TRACKAPP_TEAM:+DEVELOPMENT_TEAM=$TRACKAPP_TEAM} \
  CURRENT_PROJECT_VERSION="$(tools/watch-stamp.sh)" build 2>&1 || true)"
echo "$OUT" | grep -E "BUILD SUCCEEDED|BUILD FAILED|error:" | tail -3
echo "$OUT" | grep -q "BUILD SUCCEEDED" || { echo "✗ No compiló la app del reloj"; exit 1; }

APP="$(xcodebuild -project TrackApp-IOS.xcodeproj -scheme TrackAppWatch -configuration Release \
  -sdk watchos -showBuildSettings 2>/dev/null \
  | awk -F' = ' '$1 ~ /^ *BUILT_PRODUCTS_DIR$/ {print $2; exit}')/TrackAppWatch.app"
[ -d "$APP" ] || { echo "✗ No se encontró $APP"; exit 1; }

echo "▸ Instalando en el reloj…"
INSTALL="$(xcrun devicectl device install app --device "$WATCH" "$APP" 2>&1 || true)"
echo "$INSTALL" | grep -E "App installed|ERROR|Error" | head -2
echo "$INSTALL" | grep -q "App installed" || { echo "✗ No se instaló en el reloj (¿dormido o lejos del Mac? despiértalo y repite)"; exit 1; }
echo "✓ Reloj listo."
