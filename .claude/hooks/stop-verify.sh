#!/bin/zsh
# Hook Stop: si hay cambios en Swift sin commit, pasa los verify-*.sh y el lint
# (check.sh --no-build, segundos) y, si algo falla, devuelve a Claude solo el fallo
# para que lo arregle antes de terminar. El build queda para el hook del push.
set -uo pipefail
INPUT="$(cat)"
REPO="${CLAUDE_PROJECT_DIR:-$(cd "$(dirname "$0")/../.." && pwd)}"
cd "$REPO"

# Ya se bloqueó una vez en este turno: no insistir, para no entrar en bucle.
[[ "$(jq -r '.stop_hook_active // false' <<<"$INPUT")" == "true" ]] && exit 0
[[ -n "$(git status --porcelain -- '*.swift' '*.json' 'verify-*.sh')" ]] || exit 0

OUT="$(.claude/skills/verificar/check.sh --no-build 2>&1)" && exit 0
echo "La verificación falla con los cambios sin commit (check.sh --no-build):
$(print -r -- "$OUT" | grep -vE '^▸' | tail -30)" >&2
exit 2
