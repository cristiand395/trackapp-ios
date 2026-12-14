#!/bin/zsh
# Hook PreToolUse (Edit, Write, NotebookEdit, Bash). Sale con 2 para bloquear;
# lo que imprime en stderr le llega a Claude como motivo.
#   - Bloquea escribir en el repo archivos de datos de salud reales.
#   - Bloquea copiar datos de ~/TrackAppData o de iCloud a cualquier sitio salvo /tmp.
#   - Antes de un git push, pasa check.sh y bloquea el push si algo falla.
set -uo pipefail
INPUT="$(cat)"
REPO="${CLAUDE_PROJECT_DIR:-$(cd "$(dirname "$0")/../.." && pwd)}"
HOOKS="$REPO/.claude/hooks"
TOOL="$(jq -r '.tool_name' <<<"$INPUT")"

block() { echo "$1" >&2; exit 2; }

case "$TOOL" in
  Edit|Write|NotebookEdit)
    FILE="$(jq -r '.tool_input.file_path // .tool_input.notebook_path // empty' <<<"$INPUT")"
    [[ "$FILE" == "$REPO"/* || "$FILE" != /* ]] || exit 0
    [[ -n "$(print -r -- "$FILE" | "$HOOKS/health-data-paths.sh")" ]] &&
      block "Bloqueado: $FILE es un archivo de datos de salud reales y el repo es público. Esos datos se consultan en ~/TrackAppData en solo lectura y nunca entran en el repo."
    ;;
  Bash)
    CMD="$(jq -r '.tool_input.command' <<<"$INPUT")"
    if grep -qE '(^|[;&|[:space:]])(cp|mv|rsync|ditto|install)[[:space:]]' <<<"$CMD" &&
       grep -qE 'TrackAppData|CloudDocs/TrackApp|trackapp-export\.json' <<<"$CMD" &&
       ! grep -qE '(/private)?/tmp/' <<<"$CMD"; then
      block "Bloqueado: copia datos de salud reales fuera de ~/TrackAppData. Consúltalos en su sitio (jq, sqlite3 -readonly) o cópialos a /tmp o al scratchpad, nunca al repo."
    fi
    if grep -qE '(^|[;&|[:space:]])git[[:space:]]+([^;&|]*[[:space:]])?push([[:space:]]|$)' <<<"$CMD"; then
      OUT="$("$REPO/.claude/skills/verificar/check.sh" 2>&1)" ||
        block "Push bloqueado: check.sh falla. Arréglalo antes de subir.
$(print -r -- "$OUT" | grep -vE '^▸' | tail -30)"
    fi
    ;;
esac
exit 0
