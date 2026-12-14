#!/bin/bash
# Hook SessionStart: trae lo que se subió desde otro equipo antes de empezar.
# Solo actualiza si no hay cambios sin commit; nunca descarta ni guarda en stash.
# Lo que imprime entra en el contexto de la sesión.
set -uo pipefail
cd "${CLAUDE_PROJECT_DIR:-$(cd "$(dirname "$0")/../.." && pwd)}" || exit 0

UP="$(git rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null)" || {
  echo "Sync: la rama $(git branch --show-current) no sigue ninguna rama remota; no se sincroniza."; exit 0; }

# timeout no existe en todos los sistemas; sin él, el fetch va sin límite.
T=(); command -v timeout >/dev/null && T=(timeout 15)
if ! "${T[@]}" git fetch --quiet 2>/dev/null; then
  echo "Sync: no se pudo hacer git fetch (¿sin red?). El repo puede estar desactualizado respecto a $UP."
  exit 0
fi

BEHIND="$(git rev-list --count HEAD.."$UP")"
AHEAD="$(git rev-list --count "$UP"..HEAD)"
(( BEHIND == 0 )) && { (( AHEAD > 0 )) && echo "Sync: al día con $UP, pero hay $AHEAD commit(s) sin subir."; exit 0; }

DIRTY="$(git status --porcelain --untracked-files=no)"
if [[ -n "$DIRTY" ]]; then
  echo "Sync: $UP tiene $BEHIND commit(s) nuevos, pero hay cambios sin commit; no se ha actualizado nada. Avisa al usuario antes de tocar el repo:"
  echo "$DIRTY" | head -15
  exit 0
fi

NEW="$(git log --format='  %h %s' HEAD.."$UP")"
if git pull --rebase --quiet >/dev/null 2>&1; then
  echo "Sync: traídos $BEHIND commit(s) de $UP:"
  echo "$NEW"
  (( AHEAD > 0 )) && echo "Sync: $AHEAD commit(s) locales reaplicados encima, aún sin subir."
else
  git rebase --abort 2>/dev/null
  echo "Sync: git pull --rebase falló (conflicto o archivos sin seguimiento que se sobrescribirían). El repo queda como estaba: $BEHIND commit(s) por detrás y $AHEAD por delante de $UP. Avisa al usuario."
fi
exit 0
