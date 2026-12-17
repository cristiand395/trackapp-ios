---
name: aprender
description: Repasa las sesiones recientes de Claude Code en TrackApp, encuentra los errores que se repiten y lo que funcionó después, y los convierte en reglas de este CLAUDE.md, en hooks o en tests. Úsalo cuando el usuario diga «aprende de las sesiones», «qué errores repites» o «/aprender», y al lanzar la auditoría periódica.
---

# Aprender de las sesiones

Empareja cada fallo con lo que lo arregló y lo deja escrito, para que la regla «Mantener este archivo» de CLAUDE.md no dependa de que Claude se acuerde. Idea de `headroom learn` (headroomlabs-ai/headroom).

1. Desde la raíz del repo, en el Mac (las sesiones viven en `~/.claude/projects/`, no en la nube):
   ```bash
   python3 .claude/skills/aprender/errores.py --dias 14
   ```
   Imprime cada llamada que falló, el error recortado, lo que funcionó después y las correcciones del usuario.
2. Quédate con lo que se repite o costó tiempo: comandos de `xcodebuild`, `simctl` o `swiftc` que fallan y su forma buena, archivos que Claude busca en la carpeta equivocada, migraciones o sincronizaciones que rompió, correcciones del usuario. Descarta los fallos de una vez y los de red.
3. Para cada uno, la forma más fuerte que encaje:
   - se puede comprobar → un test en `Tests/` con su `verify-*.sh`, o una regla en `guard.sh`;
   - no se puede comprobar → una frase en CLAUDE.md, con su porqué y sin mayúsculas tipo IMPORTANT. Si ya hay una parecida, corrígela.
4. Pasa `.claude/skills/verify/check.sh --no-build`, haz commit y sube a `main`. Al usuario, una línea con lo añadido.
