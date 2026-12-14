---
name: auditoria
description: Procedimiento de la auditoría completa de TrackApp - qué revisar, en qué orden, qué scripts pasar y el formato del informe. Lo sigue el subagente auditor. Úsalo cuando el usuario pida "auditoría", "revisión completa del código" o "/auditoria".
---

# Auditoría de TrackApp

Quién audita: el subagente `auditor` (`.claude/agents/auditor.md`), sin el contexto de la sesión que escribió el código. Este skill dice cómo. Si lo invoca la sesión principal, que lance el subagente `auditor` con este procedimiento en vez de auditar ella misma.

La auditoría no toca código ni datos: solo lee, ejecuta los scripts de verificación y devuelve el informe.

## 1. Contexto

1. Lee `CLAUDE.md` y `TrackApp-IOS/SPEC.md`.
2. Busca la fecha de la última auditoría en `AUDIT.md` («Última auditoría: AAAA-MM-DD»). Si no hay, audita todo el repo.
3. Lista lo cambiado desde entonces: `git log --since=<fecha> --stat --format='%h %ad %s' --date=short`. Lo cambiado se revisa línea a línea; el resto, por muestreo de las zonas de riesgo.

## 2. Verificación objetiva

1. `.claude/skills/verificar/check.sh` (build, los `verify-*.sh` y lint).
2. Si cambió algo de `TrackApp-IOS/Models/` y existe `~/TrackAppData/latest/trackapp.sqlite`: `tools/verify-migration.sh`.
3. Si cambió algo del motor de objetivo en `Domain/`: `tools/replay-goal.sh` y compara con lo que dice el último `export.json` (`jq '.engine'`). Solo lectura: no copies números de salud al informe más allá de lo necesario para explicar un fallo.

## 3. Revisión, en este orden (de más a menos riesgo)

1. **Datos de salud en el repo** (el repo es público en GitHub): `git ls-files` no debe incluir `export.json`, `*.sqlite`, `*.store`, fotos, `LabSeed.json` ni `Supabase.json`; tests y fixtures sin datos reales; sin claves ni tokens en el código (`git grep -nIiE 'api[_-]?key|secret|token|eyJ'`).
2. **Pérdida de datos**: cambios en `Models/` sin valor por defecto o con renombres que la migración ligera no soporte; el freno de borrado de `Domain/SyncPlan.swift` y su uso en `Services/CloudSync.swift`; escrituras en HealthKit que dupliquen o borren muestras; `StoreRecovery`.
3. **Motor de objetivo**: regresiones en mantenimiento, objetivo de kcal y proteína, tendencias de peso y cintura. Que `AdaptiveGoal.current` siga siendo el único cálculo completo.
4. **Bugs**: lógica de fechas y zonas horarias (días locales, `DayKey`), unidades, divisiones por cero, opcionales forzados (`!`), concurrencia (`@MainActor`, tareas sin cancelar), errores tragados (`try?`) donde se pierden datos.
5. **App del reloj y `Shared/`**: que el formato de rutinas sea compatible en los dos lados.
6. **Tests que faltan**: lógica nueva de `Domain/` sin su comprobación en `Tests/`.
7. **Lo que sobra**: código muerto, duplicado (por ejemplo, almacenes de fotos copiados) y abstracciones sin uso.

## 4. Informe

Devuelve solo esto, en español:

```
Auditoría TrackApp AAAA-MM-DD (desde <fecha anterior o "inicio">, <N> commits)

Verificación: build OK|FALLA · tests OK|FALLA (<cuáles>) · lint OK|FALLA · migración OK|FALLA|no aplica

Crítico
1. ruta/archivo.swift:línea. Problema. Cuándo falla (escenario concreto). Arreglo propuesto.
Alto
...
Medio
...
Bajo
...

No revisado: <zonas o comprobaciones que no se cubrieron y por qué>
```

- Crítico: pérdida o filtración de datos, app que no arranca. Alto: cálculo incorrecto que ve el usuario, regresión. Medio: bug en caso raro, test que falta en lógica con riesgo. Bajo: limpieza.
- Cada hallazgo con ruta y línea y un escenario real. Sin elogios ni estilo. Si no hay hallazgos en un nivel, omítelo.

## 5. Después

La sesión principal enseña el informe al usuario y apunta en `AUDIT.md` la línea «Última auditoría: AAAA-MM-DD» (sustituye la anterior), en un commit propio. Los arreglos se deciden con el usuario; la auditoría no los aplica.
