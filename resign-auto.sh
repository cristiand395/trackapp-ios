#!/bin/zsh
# Wrapper para launchd: re-firma TrackApp (renueva los 7 días) y notifica el resultado.
# Lo llama el LaunchAgent com.cristiandavila.trackapp.resign los miércoles a las 22:30,
# y también puedes lanzarlo a mano:  ./resign-auto.sh
export PATH="/usr/bin:/bin:/usr/sbin:/sbin:/usr/local/bin"
PROJECT="$HOME/Development/TrackApp-IOS"
LOG="$PROJECT/resign.log"
cd "$PROJECT" || exit 1

notify() { osascript -e "display notification \"$2\" with title \"TrackApp · re-firma\" subtitle \"$1\"" >/dev/null 2>&1; }

echo "===== $(date '+%Y-%m-%d %H:%M:%S') — re-firma automática =====" >> "$LOG"
OUTPUT="$(./reinstall.sh 2>&1)"
echo "$OUTPUT" >> "$LOG"

if echo "$OUTPUT" | grep -q "App installed"; then
  notify "Renovada ✅" "7 días nuevos. Abre la app para confirmar."
  exit 0
else
  notify "Falló ⚠️" "Conecta y desbloquea el iPhone, luego ejecuta ./reinstall.sh"
  exit 1
fi
