#!/bin/zsh
# Comprueba, ANTES de instalar en el iPhone, que la build actual abre la base de
# datos real sin apartarla (es decir, que la migración de SwiftData funciona).
#   tools/verify-migration.sh
# Compila para el simulador, mete en él la última copia del iPhone
# (~/TrackAppData/latest/trackapp.sqlite), abre la app y compara filas por tabla.
# Al terminar deja el almacén del simulador como estaba.
set -euo pipefail
cd "$(dirname "$0")/.."

SIM="${TRACKAPP_SIM:-7787D56E-7A00-4C48-893B-8EA3C7DE7182}"   # iPhone 18 Pro (iOS 27)
BUNDLE="${TRACKAPP_BUNDLE:-dev.cristiandavila.track.TrackApp-IOS}"
SRC="${TRACKAPP_DATA:-$HOME/TrackAppData}/latest/trackapp.sqlite"
[[ -f "$SRC" ]] || { echo "✗ No existe $SRC (ejecuta tools/pull-data.sh)"; exit 1; }

counts() {   # tabla filas, una por línea
  for t in $(sqlite3 "$1" "select name from sqlite_master where type='table' and name glob 'Z[A-Z]*' order by name"); do
    echo "$t $(sqlite3 "$1" "select count(*) from $t")"
  done
}

echo "▸ Compilando para el simulador…"
# Si el simulador lo enciende este script, lo apaga al salir (calienta el Mac).
BOOTED=""
xcrun simctl boot "$SIM" 2>/dev/null && BOOTED=1 || true
power_off() { if [[ -n "$BOOTED" ]]; then xcrun simctl shutdown "$SIM" 2>/dev/null || true; fi }
trap power_off EXIT
OUT="$(xcodebuild -project TrackApp-IOS.xcodeproj -scheme TrackApp-IOS \
  -destination "platform=iOS Simulator,id=$SIM" build 2>&1 || true)"
echo "$OUT" | grep -q "BUILD SUCCEEDED" || { echo "$OUT" | grep -E "error:" | head -5; echo "✗ La compilación falló"; exit 1; }
# La .app de ESTE proyecto (como en reinstall.sh): un find en todo DerivedData
# puede devolver la de otra copia del repo, más vieja, y dar por buena la migración.
APP="$(xcodebuild -project TrackApp-IOS.xcodeproj -scheme TrackApp-IOS -sdk iphonesimulator \
  -showBuildSettings 2>/dev/null | awk -F' = ' '$1 ~ /^ *BUILT_PRODUCTS_DIR$/ {print $2; exit}')/TrackApp-IOS.app"
[[ -d "$APP" ]] || { echo "✗ No se encontró la app compilada en $APP"; exit 1; }

xcrun simctl terminate "$SIM" "$BUNDLE" 2>/dev/null || true
xcrun simctl install "$SIM" "$APP"
STORE_DIR="$(xcrun simctl get_app_container "$SIM" "$BUNDLE" data)/Library/Application Support"
mkdir -p "$STORE_DIR"

# Apartar el almacén del simulador y restaurarlo pase lo que pase.
SAVED="$(mktemp -d)"
WORK="$(mktemp -d)"
find "$STORE_DIR" -mindepth 1 -maxdepth 1 -exec mv {} "$SAVED/" \;
restore() {
  xcrun simctl terminate "$SIM" "$BUNDLE" 2>/dev/null || true
  rm -rf "$STORE_DIR"/*(N) "$STORE_DIR"/.*(N)
  find "$SAVED" -mindepth 1 -maxdepth 1 -exec mv {} "$STORE_DIR/" \;
  rm -rf "$SAVED" "$WORK"
  power_off
}
trap restore EXIT

cp "$SRC" "$STORE_DIR/default.store"
counts "$SRC" > "$WORK/before.txt"

echo "▸ Abriendo la app con la base real ($(basename "$(readlink "${SRC:h}" || echo latest)"))…"
# Sin Supabase: una sesión guardada en el simulador subiría la base real y gastaría
# los borrados de Claude que tiene que recibir el iPhone.
SIMCTL_CHILD_TRACKAPP_OFFLINE=1 xcrun simctl launch "$SIM" "$BUNDLE" >/dev/null
sleep 15
ALIVE=$(xcrun simctl spawn "$SIM" launchctl list 2>/dev/null | grep -c "$BUNDLE" || true)
xcrun simctl terminate "$SIM" "$BUNDLE" 2>/dev/null || true
sleep 1

FAIL=0
if [[ -d "$STORE_DIR/StoreBackups" ]]; then
  echo "✗ La app apartó el almacén: la migración FALLA con los datos reales."
  FAIL=1
fi
if [[ "$ALIVE" == "0" ]]; then
  echo "✗ La app no seguía abierta a los 15 s (¿se cerró al arrancar?)."
  FAIL=1
fi

# El almacén queda en WAL: se copia con sus -wal/-shm para leerlo entero.
cp "$STORE_DIR"/default.store* "$WORK/"
counts "$WORK/default.store" > "$WORK/after.txt"
while read -r table before; do
  after=$(awk -v t="$table" '$1 == t { print $2 }' "$WORK/after.txt")
  if [[ -z "$after" ]]; then
    echo "✗ $table: ha desaparecido ($before filas)"; FAIL=1
  elif (( after < before )); then
    echo "✗ $table: $before → $after filas"; FAIL=1
  elif (( after > before )); then
    echo "  · $table: $before → $after (semillas o datos nuevos)"
  fi
done < "$WORK/before.txt"

if (( FAIL )); then
  echo "✗ NO instales esta build: perdería datos en el iPhone."
  exit 1
fi
echo "✓ La build abre la base real sin perder filas ($(wc -l < "$WORK/before.txt" | tr -d ' ') tablas)."
