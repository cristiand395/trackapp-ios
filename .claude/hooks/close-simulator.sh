#!/bin/bash
#
#  close-simulator.sh
#  TrackApp-IOS
#
#  Hook UserPromptSubmit: cuando el usuario da por buena una tarea ("está bien",
#  "perfecto", "instalado"…), apaga el simulador de iOS si ninguna otra sesión de
#  Claude Code lo está usando, para no gastar memoria ni CPU. Nunca bloquea el
#  mensaje: el apagado va en segundo plano y solo avisa con una línea.
#

export LC_ALL=en_US.UTF-8
input=$(cat)
prompt=$(jq -r '.prompt // ""' <<<"$input")
session=$(jq -r '.session_id // ""' <<<"$input")

# Solo un mensaje corto de aprobación. "Está bien, pero cambia…" sigue la tarea
# y necesita el simulador, igual que "aprobado, fase 2".
[ ${#prompt} -le 80 ] || exit 0
grep -qiE 'est[aá] bien|todo bien|funcionan? bien|perfecto|aprobad[oa]|instalad[oa]|genial|listo' <<<"$prompt" || exit 0
grep -qiE '\bno\b|pero|aunque|falta|cambia|quita|añade|arregla|fase|sigue|contin[uú]a|prueba|ahora' <<<"$prompt" && exit 0

xcrun simctl list devices booted 2>/dev/null | grep -q '(Booted)' || exit 0

say() {
  jq -n --arg m "$1" '{systemMessage: $m, hookSpecificOutput: {hookEventName: "UserPromptSubmit", additionalContext: $m}}'
  exit 0
}

# Un build o un simctl en marcha (el vigilante del panel de Claude, notifyutil,
# no cuenta: sigue vivo mientras el panel esté abierto).
if pgrep -fl 'xcodebuild|simctl' | grep -v notifyutil | grep -qv 'simctl list'; then
  say "Simulador encendido: hay un xcodebuild o simctl en marcha."
fi

# Otra sesión (de cualquier proyecto) que haya tocado el simulador en la última
# hora: herramienta del simulador, simctl, un build para el simulador o la
# prueba de migración. Se miran solo llamadas a herramientas, no el texto, porque
# CLAUDE.md menciona simctl y saldría en cualquier sesión.
since=$(date -u -v-60M +%Y-%m-%dT%H:%M:%S)
while IFS= read -r f; do
  case "$f" in *"$session"*) continue ;; esac
  hit=$(tail -n 400 "$f" | jq -rR --arg since "$since" '
    fromjson? | select((.timestamp // "") >= $since)
    | .message.content? | arrays | .[] | select(.type? == "tool_use")
    | select((.name | startswith("mcp__Claude_Code_iOS_Simulator__"))
        or ((.input.command? // "") | test("simctl (?!list)|verify-migration|xcodebuild.*iOS Simulator")))
    | .name' 2>/dev/null | head -1)
  if [ -n "$hit" ]; then
    project=$(basename "$(dirname "$f")" | sed 's/^-Users-[^-]*-Development-//')
    say "Simulador encendido: otra sesión ($project) lo ha usado en la última hora."
  fi
done < <(find "$HOME/.claude/projects" -name '*.jsonl' -mmin -60 2>/dev/null)

(
  xcrun simctl shutdown all
  pgrep -xq Simulator && osascript -e 'quit app "Simulator"'
) </dev/null >/dev/null 2>&1 &
disown

say "Simulador apagado: tarea aprobada y ninguna otra sesión lo usa."
