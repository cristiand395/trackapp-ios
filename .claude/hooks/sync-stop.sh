#!/bin/bash
# Hook Stop: si hay commits sin subir, lo recuerda al usuario al terminar el turno.
# No hace push solo: el push lo pide el usuario y pasa por check.sh (guard.sh).
cd "${CLAUDE_PROJECT_DIR:-$(cd "$(dirname "$0")/../.." && pwd)}" || exit 0
UP="$(git rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null)" || exit 0
AHEAD="$(git rev-list --count "$UP"..HEAD 2>/dev/null)" || exit 0
(( AHEAD > 0 )) || exit 0
jq -n --arg m "Hay $AHEAD commit(s) sin subir a $UP. Súbelos al terminar la feature para que los demás equipos los tengan." \
  '{systemMessage: $m}'
