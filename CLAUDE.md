# TrackApp-IOS

## Compilar e instalar

- Compilar para el simulador (iPhone 18 Pro, iOS 27): `xcodebuild -project TrackApp-IOS.xcodeproj -scheme TrackApp-IOS -destination 'platform=iOS Simulator,id=7787D56E-7A00-4C48-893B-8EA3C7DE7182' build`. Sirve para comprobar que compila tras cualquier cambio.
- El proyecto usa grupos sincronizados con el sistema de archivos (Xcode 16+): cualquier `.swift` nuevo dentro de `TrackApp-IOS/` entra solo en el target. No edites `project.pbxproj` a mano para añadir archivos.
- `./reinstall.sh`: instala en el iPhone. En orden: copia los datos del iPhone (`tools/pull-data.sh`), pasa todos los `verify-*.sh`, comprueba la migración (`tools/verify-migration.sh`), borra el perfil de firma para renovar los 7 días de la cuenta gratuita, compila en Release, instala y abre la app, e instala la app del reloj. Si un test o la migración falla, no instala. Úsalo tras cambiar código o cuando la app caduque.
- `./resign-auto.sh`: envoltorio de `reinstall.sh` para el LaunchAgent `com.cristiandavila.trackapp.resign` (miércoles a las 22:30). Escribe en `resign.log` y avisa con una notificación. No hace falta lanzarlo a mano: para instalar, usa `reinstall.sh`.
- Ojo: la re-firma semanal instala lo que haya en la carpeta, con o sin commit. No dejes cambios a medias que compilen pero rompan la app.

## Tests de regresión

Cada `verify-*.sh` compila con `swiftc` solo los archivos de `Domain/` (y `Models/` o `Shared/` que necesite) junto a su test de `Tests/`, y lo ejecuta. Datos sintéticos, sin simulador, segundos cada uno. Si añades un archivo del que depende el código probado, añádelo también a la lista de `swiftc` del script.

- `verify-goal-math.sh`: motor de objetivo (mantenimiento adaptativo, objetivo de kcal y proteína, grasa corporal, quema por actividad, coherencia del objetivo).
- `verify-body-trends.sh`: tendencia de peso y cintura, pesaje semanal e histórico de composición.
- `verify-training-engine.sh`: progresión de ejercicios, récords, sustitutos, descargas, estándares de fuerza, volumen por músculo, escaleras de habilidad, rutinas guardadas, 1RM y el modelo de carrera del reloj.
- `verify-exercise-taxonomy.sh`: banco de ejercicios (`Resources/ExerciseBank.json`), búsqueda por alias y taxonomía de músculos. Acepta otra ruta de banco como argumento.
- `verify-nutrition-match.sh`: comparación de candidatos de USDA con los valores típicos por 100 g.
- `verify-dairy-check.sh`: detección de leche en la lista de ingredientes (sin contar trazas ni bebidas vegetales).
- `verify-lab-math.sh`: marcadores e índices de las analíticas.
- `verify-skin-schedule.sh`: calendario de la rutina de piel.
- `verify-sync-plan.sh`: qué subir y qué borrar en Supabase en cada sincronización, incluido el freno de borrado que impide vaciar Supabase si el almacén del iPhone queda vacío.
- `verify-page-meta.sh`: lectura de los metadatos Open Graph (título, foto, descripción, tienda) de una página de producto.
- `verify-recipes.sh`: franjas de las recetas (cuál va primero según la hora, «Sin horario» al final) y lectura de los pasos numerados.
- `verify-sleep.sh`: noches desde las fases de Salud (fuente elegida, despertares, siestas), puntuación de sueño, preparación para entrenar, factores antes de dormir (cena, lácteos, café, suplementos, entreno) y patrones entre noches.

Pásalos todos (el mismo bucle que usa `reinstall.sh`):

```bash
for s in verify-*.sh; do ./$s || { echo "FALLA: $s"; break; }; done
```

Cuándo: el del área que toques, siempre; todos antes de un commit que toque `Domain/`, `Models/` o `Shared/`. Además, `tools/verify-migration.sh` ante cualquier cambio en `Models/` (ver abajo).

## Verificar, subagentes y auditorías

- `.claude/skills/verify/check.sh`: build en el simulador, todos los `verify-*.sh` y lint con `swift-format` (config en `.swift-format`), en un solo comando. Imprime solo lo que falla. `--no-build` tarda segundos. Pásalo tras cada cambio de código y antes de cada commit (skill `verify`). El lint solo aplica reglas, no el formato: no reformatees archivos para callarlo.
- Subagentes en `.claude/agents/`:
  - `auditor`: auditoría completa sin el contexto de quien escribió el código. Sigue el skill `auditoria` y devuelve una lista priorizada sin tocar nada.
  - `verificador`: pasa `check.sh` (y la migración si cambió `Models/`) y resume solo lo que falla.
- Hooks de Claude Code en `.claude/settings.json` (scripts en `.claude/hooks/`):
  - `guard.sh` (PreToolUse): bloquea escribir en el repo archivos de datos de salud (`export.json`, `*.sqlite`, `*.store`, `LabSeed.json`, `Supabase.json`, carpetas `TrackAppData/`, `SkinPhotos/`, `BodyPhotos/`…; lista en `health-data-paths.sh`) y copiar datos de `~/TrackAppData` o iCloud a cualquier sitio salvo `/tmp`. Antes de cada `git push` pasa `check.sh` completo y bloquea el push si algo falla.
  - `stop-verify.sh` (Stop): si hay cambios sin commit en Swift o JSON, pasa `check.sh --no-build` al terminar cada turno y devuelve a Claude solo lo que falla. Solo bloquea una vez por turno.
  - `sync-start.sh` (SessionStart): El usuario trabaja desde varios equipos. Al empezar hace `git fetch` y, si la rama va por detrás y no hay cambios sin commit, `git pull --rebase`. Con cambios sin commit, conflicto o sin red no toca nada y lo avisa en el contexto: díselo al usuario antes de trabajar. Nunca descartes ni guardes en stash sus cambios sin preguntar.
  - `sync-stop.sh` (Stop): si hay commits sin subir, se lo recuerda al usuario al terminar el turno. No hace push solo. Al terminar una feature, súbela (el push pasa por `check.sh`).
  - `close-simulator.sh` (UserPromptSubmit): cuando el usuario da por buena una tarea con un mensaje corto ("está bien", "perfecto", "instalado"…, sin "pero", "fase", "sigue"…), apaga el simulador y cierra Simulator.app en segundo plano. No lo apaga si hay un `xcodebuild` o `simctl` en marcha, ni si otra sesión de Claude Code (de cualquier proyecto) lo ha usado en la última hora según su transcripción. Avisa con una línea en los dos casos; si lo apagó y el panel del simulador sigue abierto, ciérralo con `detach`.
  - Pre-commit de git en `.githooks/pre-commit`: rechaza commits con esos mismos archivos. Se activa una vez en cada equipo con `git config core.hooksPath .githooks`.
- Previsualización de UI (skill `previsualizacion`): antes de programar una pantalla nueva o un cambio visual, se hace un mockup en HTML fiel a la app desde `.claude/skills/previsualizacion/base.html`. Muestra el antes y el después, en claro y oscuro, en tamaño iPhone. Se guarda en `previews/AAAA-MM-DD-<feature>.html`. El usuario lo pule y lo aprueba; el mockup aprobado es la especificación y entra en el commit de la feature. Si cambia `DesignSystem/`, actualiza `base.html` en el mismo cambio.
- Auditoría periódica: la fecha de la última está en `AUDIT.md` («Última auditoría: AAAA-MM-DD»). Al empezar una sesión de desarrollo, si han pasado 14 días o más, o 20 commits o más (`git rev-list --count --since=<fecha> HEAD`), recuérdale al usuario que lance la auditoría en una sesión aparte. Él la lanza a mano. Al terminar, se apunta la fecha nueva en `AUDIT.md`.

## Carpetas que piden cuidado

- `Models/`: cambiarlos exige migración (`tools/verify-migration.sh`).
- `Domain/`: lógica pura, sin SwiftUI ni SwiftData, porque los `verify-*.sh` la compilan sola con `swiftc`.
- `Shared/`: código común al iPhone y al reloj.
- `previews/`: mockups aprobados, solo con datos inventados.

## Convenciones

- Swift: tipos en `UpperCamelCase`, funciones y propiedades en `lowerCamelCase`. La lógica de `Domain/` va en `enum` o `struct` sin estado y sin dependencias de UI, para poder compilarla sola en los tests.
- Comentarios y textos de la interfaz en español; identificadores en inglés. Cabecera de archivo al estilo Xcode con una línea que explique para qué sirve. Los comentarios explican el porqué, no el qué.
- Commits en inglés. Título en imperativo o como lista de cambios, describiendo lo que nota el usuario ("Find any exercise by any name, keep unsaved sets…"), sin prefijos tipo `feat:`. Cuerpo opcional con viñetas por área (`- Food: …`, `- Sync: …`). Terminan con la línea `Co-Authored-By`.

## Red de seguridad

- Reglas deny en `.claude/settings.json`: comandos de git que tiran trabajo sin commit o reescriben el remoto. Están ahí porque no se pueden deshacer.
- CI (`.github/workflows/check.yml`, macOS): pasa `check.sh --no-build` en cada push a `main`. El build del simulador sigue siendo local.
- Revisión de Codex (GitHub App «ChatGPT Codex Connector»): revisa cada PR al pasar de borrador a «listo para revisar» (o con un comentario `@codex review`). Antes de dar un PR por terminado o hacer merge, márcalo listo, espera su revisión y aplica lo que sirva tras comprobarlo; si algo no aplica, explícalo. El usuario lo quiere así en todos los PR.
- `REVIEW.md`: qué mira `/code-review` aquí. Antes de subir un cambio con lógica nueva, pasa `/code-review` (contexto limpio) y `/security-review` si toca sincronización o datos.
- En una sesión en la nube (Linux) no hay Xcode: no se puede compilar ni pasar `check.sh`. Sirve para cambios de documentación o para preparar código que luego valida la CI.

## Mantener este archivo

Cuando en una sesión salga una mejora del flujo de trabajo (un comando, una convención o un error que conviene evitar), actualiza este `CLAUDE.md` en la misma sesión, para que sirva de base en los siguientes desarrollos.

Cada dos semanas, con la auditoría, pasa el skill `aprender`: saca de las sesiones los fallos que se repiten y los convierte en tests, reglas de `guard.sh` o líneas de este archivo.

Salidas para Claude (hooks, `check.sh`, scripts): solo lo que falla, recortado (las últimas líneas o los `error:`), nunca la salida entera. Así el contexto no se llena de ruido.

## Supabase

Proyecto propio: URL y clave publicable en `TrackApp-IOS/Resources/Supabase.json` (fuera del repo; copia `Supabase.example.json`). La app sincroniza con él en los dos sentidos (`Services/CloudSync.swift`, con el plan en `Domain/SyncPlan.swift`).

- Comidas desde Claude: `select public.log_meal(descripción, items, logged_at, source, lácteo)`. No hagas un `insert` a mano en `food_logs`.
- Resúmenes: vistas `daily_summary` (con `sleep_min` y `sleep_score`), `daily_energy_goal`, `skin_weekly`, `workout_overview`, `exercise_best_sets`, `supplement_adherence`, `lab_latest` y `sleep_with_context` (cada noche con la cena, lácteos, café, suplementos y entreno de antes).
- Sueño: `sleep_nights`, una fila por día de despertar con fases, puntuación, constantes nocturnas y los tramos en `stages` (jsonb). Solo de subida, desde `pushDailyTotals` (al abrir la app y con el aviso de Salud de sueño nuevo).
- Recetas: `saved_foods` con `steps` no vacío. Horario sugerido en `slot` (`desayuno`, `media_manana`, `comida`, `merienda`, `cena` o vacío), `suggested_time` (`HH:mm`) y `prep_night`. En `breakdown`, cada ingrediente puede llevar `savedFoodID` (UUID en mayúsculas) con el guardado del que sale: la ficha lo abre al tocarlo. La foto del plato la genera la app con Gemini y la sube al bucket privado de Storage `recipe-photos` (`photo_path` = `<id>.jpg`).
- Un borrado de Claude se propaga al iPhone (`deleted_rows`). Cada fila borrada queda 30 días en `trash` y se recupera con `select public.restore_deleted(id)`.
- Un cambio de esquema son tres pasos, en este orden: modelo en `Models/` (con `tools/verify-migration.sh`), `alter table` en Supabase y el campo en `CloudSync.swift`. Si la app manda una columna que no existe, esa tabla falla con `PGRST204`.
- Una tabla nueva con datos necesita sus triggers `stamp_origin`, `log_delete` y `keep_deleted` (papelera), como las demás.

## Datos reales del usuario

Antes de cambiar el motor de objetivos, una pantalla o el esquema de SwiftData, mira los datos reales en vez de suponerlos.

Dos fuentes, las dos fuera del repo:

- `export.json`: lo escribe la propia app (`Services/DataExporter.swift`). Es la fuente principal para entender el contexto: comidas, entrenos, suplementos, analíticas, piel, perfil, **series de Salud de 365 días** (pasos, energía activa y en reposo, sueño, FC en reposo, HRV, pesajes, cintura, tensión) y el **estado del motor de objetivo** en el momento de exportar (`engine`: cobertura, pesajes en ventana, fuente y kcal de mantenimiento, objetivo y motivo). Formato en `Services/ExportSnapshot.swift`.
- `trackapp.sqlite`: copia exacta del almacén SwiftData. Sirve para consultas finas y como copia de seguridad restaurable.

Dónde están:

- `~/TrackAppData/latest/` (`export.json`, `trackapp.sqlite`, `preferences.plist` con AppSettings, `manifest.txt`). Lo copia `tools/pull-data.sh` desde el iPhone por Wi-Fi: cada día a las 23:45 (LaunchAgent `com.cristiandavila.trackapp.pull`, log en `~/TrackAppData/pull.log`), al principio de cada `reinstall.sh` y a mano (unos 10 s).
- Fotos de la piel: `~/TrackAppData/SkinPhotos/AAAA-MM-DD/<ángulo>.jpg` (cinco ángulos por sesión, guardadas en espejo, como se ven en la cámara frontal). Las escribe `Services/SkinPhotoStore.swift` y `pull-data.sh` las acumula sin borrar.
- Histórico: `~/TrackAppData/snapshots/AAAA-MM-DD/`. Se guardan los últimos 90 días y la copia del día 1 de cada mes.
- iCloud Drive: `~/Library/Mobile Documents/com~apple~CloudDocs/TrackApp/trackapp-export.json`, si el usuario eligió esa carpeta en Ajustes › Copia de datos. Llega aunque el iPhone no esté en casa. Usa el `export.json` con el `exportedAt` más reciente de los dos.

La app exporta al pasar a segundo plano si hubo cambios en SwiftData o ha pasado más de una hora, al arrancar si ha pasado más de una hora, y desde el botón "Exportar ahora".

Herramientas:

- `tools/replay-goal.sh [export.json] [semanas]`: reproduce el motor de objetivo cada lunes con el histórico real, compilando el código de `Domain/` tal cual. Úsalo antes y después de tocar el motor para ver el efecto con sus números.
- `./verify-goal-math.sh` y `./verify-body-trends.sh`: tests de regresión del motor de objetivo y de la composición/pesaje semanal (datos sintéticos, sin datos reales).
- `tools/install-watch.sh`: compila e instala la app del Apple Watch (`TrackAppWatch/`, rutinas guardadas con superseries; el código común está en `Shared/`). Va dentro de la app del iPhone (si no, el iPhone no la reconoce y no le manda las rutinas); `reinstall.sh` la llama al final para instalarla también directamente en el reloj, sin fallar si no está disponible.
- `tools/watch-stamp.sh`: número de build de las dos apps, sacado de la huella del código del reloj (`Shared/` y `TrackAppWatch/`). `reinstall.sh` e `install-watch.sh` lo pasan como `CURRENT_PROJECT_VERSION`; el reloj lo manda al iPhone al abrirse y Entreno muestra «El reloj no está al día» si no coincide con el de la app del reloj que va dentro del iPhone. Compilar desde Xcode deja el build en `1` (sin huella): con el iPhone así, no se avisa.
- Probar en el simulador sin tocar Supabase: `SIMCTL_CHILD_TRACKAPP_OFFLINE=1 xcrun simctl launch booted dev.cristiandavila.track.TrackApp-IOS` (sin cliente no sube ni baja nada).
- `tools/verify-migration.sh`: compila para el simulador, abre la app con la última base real y comprueba que no aparta el almacén ni pierde filas. **Ejecútalo antes de instalar en el iPhone cualquier cambio en `Models/`** (un fallo de migración aparta el almacén en el iPhone). Deja el almacén del simulador como estaba.

Reglas:

- Los datos de salud no entran nunca en el repo (se publica en GitHub): nada de copiarlos a fixtures, tests ni commits.
- Consulta en solo lectura. No escribas nunca en el contenedor de la app en el iPhone sin que el usuario lo pida explícitamente.
- Si una migración falla en el iPhone, la app mueve el almacén a `Application Support/StoreBackups/<epoch>/` y `pull-data.sh` se lo trae al snapshot. `trackapp.sqlite` también sirve para restaurar (renombrado a `default.store`), pero el procedimiento en el iPhone todavía no se ha probado.

### Consultar export.json

```bash
jq '.engine' ~/TrackAppData/latest/export.json
jq '[.health.daily[-14:][] | {date, steps, sleepMinutes, restingHR, hrvMs}]' ~/TrackAppData/latest/export.json
jq '.health.weighIns[-10:]' ~/TrackAppData/latest/export.json
```

Fechas en ISO 8601 con la zona local; los campos `date`/`day` de texto ya son días locales. En `health.daily`, null significa sin dato.

### Consultar trackapp.sqlite

- Tablas `Z<MODELO>` (`ZFOODLOG`, `ZWORKOUT`, `ZWORKOUTSETENTRY`, `ZSUPPLEMENT`, `ZSUPPLEMENTINTAKE`, `ZLABPANEL`, ...); columnas `Z<ATRIBUTO>` en mayúsculas (`loggedAt` es `ZLOGGEDAT`).
- Fechas en epoch de Core Data: `date(ZLOGGEDAT+978307200,'unixepoch','localtime')`.
- Relaciones por `Z_PK` (`ZWORKOUTSETENTRY.ZWORKOUT = ZWORKOUT.Z_PK`); los enlaces por UUID comparan blobs (`ZSUPPLEMENTINTAKE.ZSUPPLEMENTID = ZSUPPLEMENT.ZID`).
- Los structs Codable son JSON en columnas BLOB: `cast(ZBREAKDOWN as text)`, `ZLABPANEL.ZRESULTSDATA`.

```sql
-- Comidas por día
select date(ZLOGGEDAT+978307200,'unixepoch','localtime') as dia, count(*) as comidas,
       round(sum(ZKCAL)) as kcal, round(sum(ZPROTEING)) as prot_g, round(sum(ZFIBERG)) as fibra_g
from ZFOODLOG group by dia order by dia desc limit 14;

-- Tomas por suplemento
select s.ZNAME, count(i.Z_PK) as tomas, max(i.ZDAYKEY) as ultima
from ZSUPPLEMENT s left join ZSUPPLEMENTINTAKE i on i.ZSUPPLEMENTID = s.ZID
group by s.Z_PK order by tomas desc;

-- Series de entreno
select date(w.ZDATE+978307200,'unixepoch','localtime') as dia, w.ZNAME, e.ZEXERCISENAME, e.ZWEIGHTKG, e.ZREPS, e.ZRIR
from ZWORKOUTSETENTRY e join ZWORKOUT w on e.ZWORKOUT = w.Z_PK
order by w.ZDATE desc, e.ZORDER;
```
