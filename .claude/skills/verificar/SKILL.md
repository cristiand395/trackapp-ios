---
name: verificar
description: Comprueba TrackApp tras un cambio de código con un solo comando (build en el simulador, los verify-*.sh y lint con swift-format). Úsalo después de cada cambio en Swift, antes de un commit o un push, o cuando el usuario diga "verifica", "¿pasa todo?" o "/verificar".
---

# Verificar

Ejecuta desde la raíz del repo:

```bash
.claude/skills/verificar/check.sh
```

- Hace, en orden: build para el simulador (iPhone 18 Pro, iOS 27; otro con `TRACKAPP_SIM=<UDID>`), todos los `verify-*.sh` y lint con `swift-format` usando `.swift-format`.
- Imprime solo lo que falla y acaba con `✓ Todo pasa.` o `✗ Falla: …` (código de salida 1).
- `--no-build` se salta el build: tarda segundos. Úsalo mientras iteras en `Domain/`; el comando completo, antes de dar el trabajo por terminado.
- El lint solo aplica las reglas de `.swift-format` y descarta los avisos de formato (sangría, saltos de línea, espacios), porque el código no sigue el formateador. No reformatees archivos para callar el lint.

Si cambias algo de `Models/`, pasa además `tools/verify-migration.sh` (abre la app con la última base real en el simulador). `check.sh` no lo incluye porque necesita los datos de `~/TrackAppData`.

Si algo falla, arréglalo y vuelve a pasar el comando. No digas que el trabajo está hecho con fallos pendientes: cítalos.
