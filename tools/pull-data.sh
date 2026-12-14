#!/bin/zsh
# Copia los datos de TrackApp del iPhone al Mac: copia de seguridad diaria y
# fuente para consultar el histórico real (sqlite3) mientras se desarrolla.
#   tools/pull-data.sh
# Resultado: $TRACKAPP_DATA/snapshots/AAAA-MM-DD/ y el enlace $TRACKAPP_DATA/latest.
# Los datos de salud NUNCA van al repo: viven en ~/TrackAppData por defecto.
# Solo cubre lo que guarda la app (SwiftData + ajustes); lo de Salud no está aquí.
set -euo pipefail
export PATH="/usr/bin:/bin:/usr/sbin:/sbin:/usr/local/bin"   # launchd arranca con un PATH mínimo

DEVICE="${TRACKAPP_DEVICE:?Set TRACKAPP_DEVICE to your iPhone UDID}"
BUNDLE="${TRACKAPP_BUNDLE:-dev.cristiandavila.track.TrackApp-IOS}"
ROOT="${TRACKAPP_DATA:-$HOME/TrackAppData}"
KEEP_DAYS=90   # copias diarias más antiguas se borran; la del día 1 de cada mes se conserva

STAMP=$(date +%Y-%m-%d)
SNAP="$ROOT/snapshots/$STAMP"
mkdir -p "$ROOT/snapshots"
TMP=$(mktemp -d "$ROOT/.pull.XXXXXX")
trap 'rm -rf "$TMP"' EXIT

echo "▸ $(date '+%Y-%m-%d %H:%M:%S') copiando datos de TrackApp…"

copy_from_phone() {
  xcrun devicectl device copy from --quiet --timeout 120 --device "$DEVICE" \
    --domain-type appDataContainer --domain-identifier "$BUNDLE" \
    --source "$1" --destination "$2" >/dev/null
}

if ! copy_from_phone "Library/Application Support" "$TMP/raw"; then
  echo "✗ No se pudo leer el iPhone (¿apagado, sin Wi-Fi o sin emparejar?)"
  exit 1
fi
copy_from_phone "Library/Preferences/$BUNDLE.plist" "$TMP/preferences.plist" \
  || echo "  · aviso: no se copiaron los ajustes"
# JSON legible que escribe la propia app (incluye Salud y el cálculo del objetivo).
copy_from_phone "Documents/Export/trackapp-export.json" "$TMP/export.json" 2>/dev/null \
  || echo "  · aviso: la app aún no ha exportado (Ajustes › Copia de datos)"

# Base autocontenida: .backup integra el WAL, donde viven los últimos días.
# El archivo resultante también sirve para restaurar (renombrado a default.store).
sqlite3 "$TMP/raw/default.store" ".backup '$TMP/trackapp.sqlite'"
# Modo rollback: consultar la copia no crea -wal/-shm al lado (Core Data vuelve a WAL al abrirla).
sqlite3 "$TMP/trackapp.sqlite" "pragma journal_mode=delete" >/dev/null
rm -f "$TMP/trackapp.sqlite-shm" "$TMP/trackapp.sqlite-wal"   # restos del modo WAL, ya sin uso
CHECK=$(sqlite3 "$TMP/trackapp.sqlite" "pragma integrity_check")
if [[ "$CHECK" != "ok" ]]; then
  echo "✗ La copia no pasa integrity_check: $CHECK"
  exit 1
fi
# Almacenes apartados por una migración fallida (ver TrackApp_IOSApp.swift).
[[ -d "$TMP/raw/StoreBackups" ]] && mv "$TMP/raw/StoreBackups" "$TMP/StoreBackups"
# Fotos de la piel: una sola carpeta acumulada (no una copia por día). Sin --delete:
# lo borrado en el iPhone se conserva en el Mac.
[[ -d "$TMP/raw/SkinPhotos" ]] && rsync -a "$TMP/raw/SkinPhotos/" "$ROOT/SkinPhotos/"
[[ -d "$TMP/raw/BodyPhotos" ]] && rsync -a "$TMP/raw/BodyPhotos/" "$ROOT/BodyPhotos/"
rm -rf "$TMP/raw"

DAY="date(ZLOGGEDAT+978307200,'unixepoch','localtime')"
{
  echo "copiado: $(date '+%Y-%m-%d %H:%M:%S')"
  echo "comidas: $(sqlite3 "$TMP/trackapp.sqlite" "select count(*) || ' registros, ' || count(distinct $DAY) || ' días, ' || min($DAY) || ' a ' || max($DAY) from ZFOODLOG")"
  if [[ -f "$TMP/export.json" ]]; then
    echo "export.json: $(plutil -extract exportedAt raw -o - "$TMP/export.json" 2>/dev/null || echo '?')"
  fi
  echo "filas por tabla:"
  for t in $(sqlite3 "$TMP/trackapp.sqlite" "select name from sqlite_master where type='table' and name glob 'Z[A-Z]*' order by name"); do
    echo "  $t $(sqlite3 "$TMP/trackapp.sqlite" "select count(*) from $t")"
  done
} > "$TMP/manifest.txt"

rm -rf "$SNAP"
mv "$TMP" "$SNAP"
chmod 755 "$SNAP"   # mktemp lo crea con 700
ln -sfn "snapshots/$STAMP" "$ROOT/latest"

CUTOFF=$(date -v-${KEEP_DAYS}d +%Y-%m-%d)
for d in "$ROOT"/snapshots/*(N/); do
  name=${d:t}
  if [[ "$name" < "$CUTOFF" && "$name" != *-01 ]]; then rm -rf "$d"; fi
done

sed -n 2p "$SNAP/manifest.txt"
echo "✓ $SNAP"
