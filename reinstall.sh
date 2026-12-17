#!/bin/bash
# Recompila e instala TrackApp en el iPhone por Wi-Fi/USB (firma automática con tu Apple ID).
# Úsalo cuando la app caduque (~cada 7 días con cuenta gratuita) o tras cambiar código.
#   ./reinstall.sh
set -e
set -o pipefail   # si xcodebuild falla, aborta (sin esto, el grep del pipe tapaba el fallo y se instalaba un binario viejo)
cd "$(dirname "$0")"

DEVICE="${TRACKAPP_DEVICE:?Set TRACKAPP_DEVICE to your iPhone UDID (xcrun devicectl list devices)}"
BUNDLE="${TRACKAPP_BUNDLE:-dev.cristiandavila.track.TrackApp-IOS}"

# Copia de seguridad de los datos ANTES de instalar: un cambio de esquema que no
# migre aparta el almacén en el iPhone. No bloquea la instalación si falla.
echo "▸ Copiando datos del iPhone al Mac…"
tools/pull-data.sh | tail -2 || echo "  · aviso: no se pudo copiar (se instala igualmente)"

# Tests de regresión (motor de objetivo, SyncPlan, entreno...): la re-firma semanal
# instala lo que haya en la carpeta, así que un motor roto no debe llegar al iPhone.
echo "▸ Ejecutando tests de regresión…"
for s in verify-*.sh; do
  OUT_TEST="$(./"$s" 2>&1)" || { echo "$OUT_TEST" | tail -5; echo "✗ $s falla: no se instala"; exit 1; }
done

# Abre esta versión en el simulador con la última base real antes de tocar el
# iPhone. La re-firma semanal (resign-auto.sh) compila lo que haya en la carpeta,
# con o sin commit: si un cambio en Models/ no migra, aquí se para.
echo "▸ Comprobando la migración con los datos reales…"
if [[ -f "${TRACKAPP_DATA:-$HOME/TrackAppData}/latest/trackapp.sqlite" ]]; then
  tools/verify-migration.sh | tail -3 || { echo "✗ La migración falla: no se instala"; exit 1; }
else
  echo "  · sin copia de datos todavía: se salta la comprobación"
fi

# Fuerza un perfil de firma NUEVO (reinicia de verdad los 7 días de la cuenta gratuita).
# Xcode reutiliza el perfil vigente si existe; al borrar el de esta app, -allowProvisioningUpdates
# genera uno fresco. Solo afecta al Mac: la app ya instalada en el iPhone conserva el suyo.
echo "▸ Renovando perfil de firma…"
for PROV_DIR in \
  "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles" \
  "$HOME/Library/MobileDevice/Provisioning Profiles"; do
  [ -d "$PROV_DIR" ] || continue
  for f in "$PROV_DIR"/*.mobileprovision "$PROV_DIR"/*.provisionprofile; do
    [ -e "$f" ] || continue
    if security cms -D -i "$f" 2>/dev/null | grep -q "$BUNDLE"; then rm -f "$f" && echo "  · perfil anterior borrado"; fi
  done
done

echo "▸ Compilando (Release)…"
# Build = huella del código del reloj: el iPhone la compara con la del reloj y avisa si no coincide.
STAMP="$(tools/watch-stamp.sh)"
# Reintento: tras purgar el perfil, la 1ª compilación a veces falla mientras Xcode
# regenera el perfil ("No profiles found"); el 2º intento ya lo encuentra.
build_once() {
  xcodebuild -project TrackApp-IOS.xcodeproj -scheme TrackApp-IOS \
    -destination "platform=iOS,id=$DEVICE" -configuration Release \
    -allowProvisioningUpdates ${TRACKAPP_TEAM:+DEVELOPMENT_TEAM=$TRACKAPP_TEAM} \
    CURRENT_PROJECT_VERSION="$STAMP" build 2>&1
}
OUT="$(build_once || true)"
if ! echo "$OUT" | grep -q "BUILD SUCCEEDED"; then
  echo "  · reintentando compilación (regenerando perfil)…"
  sleep 3
  OUT="$(build_once || true)"
fi
echo "$OUT" | grep -E "BUILD SUCCEEDED|BUILD FAILED|error:" | tail -3
echo "$OUT" | grep -q "BUILD SUCCEEDED" || { echo "✗ La compilación falló (revisa la sesión de Apple ID en Xcode › Settings › Accounts)"; exit 1; }

# La .app de ESTE proyecto. Antes se buscaba con find en todo DerivedData y a veces
# salía la de otra copia del repo (otra carpeta = otro DerivedData), más vieja.
APP="$(xcodebuild -project TrackApp-IOS.xcodeproj -scheme TrackApp-IOS -configuration Release \
  -sdk iphoneos -showBuildSettings 2>/dev/null \
  | awk -F' = ' '$1 ~ /^ *BUILT_PRODUCTS_DIR$/ {print $2; exit}')/TrackApp-IOS.app"
if [ ! -d "$APP" ]; then echo "✗ No se encontró la app compilada en $APP"; exit 1; fi
echo "  · $APP"

echo "▸ Instalando en el iPhone…"
xcrun devicectl device install app --device "$DEVICE" "$APP" 2>&1 | grep -E "App installed|Error" || true

echo "▸ Abriendo… (desbloquea el iPhone si falla)"
xcrun devicectl device process launch --device "$DEVICE" "$BUNDLE" 2>&1 | grep -iE "Launched|Error|Locked" || true

# App del Apple Watch, también directa al reloj (si no está disponible, no bloquea el iPhone).
tools/install-watch.sh || echo "  · aviso: no se pudo instalar la app del reloj"

echo "✓ Listo."
