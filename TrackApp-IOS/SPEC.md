# SPEC — Health Tracker iOS (app nativa)

> **Para Claude Code**: este documento especifica la recreación completa de la web app "trackapp"
> (Next.js) como **app nativa de iOS** en un proyecto Xcode nuevo, desde cero. Es autocontenido:
> no necesitas acceso al código web. Contiene todas las fórmulas, constantes, textos de UI
> (verbatim, en español), colores, geometrías y flujos. Donde la migración exige una decisión
> (web → nativo), la decisión ya está tomada y marcada como **[DECISIÓN]** con su justificación.
> Implementa por fases (§17) y valida contra los criterios de aceptación de cada pantalla.

---

## 1. Producto y alcance

**Health Tracker** es una app personal (single-user, sin backend, sin login) de nutrición y
composición corporal orientada a **recomposición** (subir músculo, bajar grasa). Todo el texto de
la UI está **en español** y los números usan formato español (punto de miles, coma decimal).

Funcionalidad:

1. **Hoy** (dashboard): anillo de energía del día (kcal comidas vs objetivo ajustado por
   actividad), balance semanal de 7 días, macros del día, actividad (pasos/kcal activas/sueño)
   y lista de comidas de hoy (editar/repetir/borrar).
2. **Comidas**: registro por texto o foto (Gemini 2.5 Flash + USDA FoodData Central), comidas
   guardadas y suplementos reutilizables, preview editable con desglose por ingrediente.
3. **Coach**: chat con Gemini con contexto real del usuario (peso, objetivos, ingesta, actividad)
   y dos documentos markdown editables ("Contexto personal" y "Base científica") que el coach
   puede proponer actualizar.
4. **Ajustes**: composición actual y su tendencia (28 días), editor de objetivo
   (peso/grasa/fecha con wheel pickers), recomendaciones calculadas (BMR/TDEE/kcal/proteína)
   con modales explicativos y gráfica de gasto, preferencias de comida, API keys y apariencia.

**Cambio arquitectónico central**: la web recibía los datos de Apple Health por HTTP (app
"Health Auto Export" → `POST /api/health/sync` → Postgres). La app nativa **lee HealthKit
directamente** (§5). Desaparecen: el endpoint de sync, el secret Bearer, la conversión kJ→kcal,
las tablas `activity_logs`/`weight_logs`, el login NextAuth y el rate-limit de login.

---

## 2. Stack y requisitos técnicos

| Área | Elección |
|---|---|
| Xcode / Swift | Xcode 26+, Swift 6.x (strict concurrency) |
| Deployment target | **iOS 26.0** (app personal; usar los componentes más modernos sin compatibilidad legacy) |
| UI | **SwiftUI puro** — diseño nativo iOS 26 (Liquid Glass donde aplique), sin UIKit salvo lo imprescindible |
| Persistencia | **SwiftData** (`@Model`), solo para datos propios de la app (§4) |
| Salud | **HealthKit** (solo lectura), `HKStatisticsCollectionQuery` + `HKSampleQuery` + `HKObserverQuery` con background delivery (§5) |
| Charts | **Swift Charts** (gráfica TDEE); el anillo y las barras del balance son shapes SwiftUI propios |
| Estado | **Observation framework** (`@Observable`), nada de `ObservableObject`/Combine |
| Red | `URLSession` + `Codable` (Gemini y USDA) |
| Secretos | **Keychain** para `GEMINI_API_KEY` y `USDA_API_KEY` (introducidas por el usuario en Ajustes) |
| Seguridad local | `LocalAuthentication` (Face ID) como bloqueo **opcional** de la app |
| Localización | Textos hardcoded en español (como la web); formatos con `Locale(identifier: "es_ES")` |

**Capabilities / Info.plist**:

- Capability **HealthKit** + entitlement `com.apple.developer.healthkit.background-delivery = true`.
- `NSHealthShareUsageDescription`: "Health Tracker lee tus pasos, energía, sueño, peso y % de grasa de Apple Salud para calcular tu balance energético y recomendaciones."
- `NSCameraUsageDescription` (foto de comida) y acceso a fototeca vía `PhotosPicker` (no requiere key con el picker del sistema).
- Background mode: **Background Processing** no es necesario; la entrega en background de HealthKit despierta la app con el entitlement anterior.

**[DECISIÓN] Zona horaria**: la web hardcodeaba `Europe/Madrid`. En iOS se usa **`Calendar.current`
/ `TimeZone.current`** del dispositivo para toda la agrupación por día (natural con HealthKit,
idéntico resultado para el usuario salvo viajes). La "clave de día" es `YYYY-MM-DD` local.

---

## 3. Arquitectura

```
HealthTracker/
├── App/
│   ├── HealthTrackerApp.swift        // @main, ModelContainer, HealthStore en Environment
│   └── RootTabView.swift             // TabView 5 tabs
├── Models/                           // SwiftData @Model + tipos de dominio (enums, structs Codable)
├── Domain/                           // LÓGICA PURA portada 1:1 de la web (§6) — sin I/O, 100% testeable
│   ├── Balance.swift                 // objetivo ajustado, balance semanal
│   ├── WeightTrend.swift             // regresión de composición
│   ├── Recommendations.swift         // masa magra + BMR compartidos (motor: AdaptiveGoal)
│   └── FoodMath.swift                // computeTotals, scaleBreakdown, redondeos
├── Services/
│   ├── HealthKitService.swift        // única puerta a HealthKit (queries, observers, permisos)
│   ├── HealthMetricsStore.swift      // @Observable: agregados diarios cacheados en memoria
│   ├── GeminiClient.swift            // chat, rewriteContextDoc, parseFood (texto/foto)
│   ├── USDAClient.swift              // búsqueda nutricional + caché 24 h
│   └── KeychainStore.swift
├── Features/
│   ├── Today/                        // pantalla Hoy (§9)
│   ├── Food/                         // registro + guardados (§10)
│   ├── Coach/                        // chat + contexto (§11)
│   └── Settings/                     // ajustes (§12)
└── DesignSystem/                     // Colores, tipografía, componentes compartidos (§7)
```

Principios:

- **La lógica de dominio se porta como funciones puras** con las mismas constantes y redondeos
  que la web (§6). Escríbelas primero, con unit tests que fijen los valores de las tablas de §6.
- **HealthKit es la fuente de verdad** de actividad/sueño/peso/grasa. No se persiste en SwiftData:
  `HealthMetricsStore` mantiene en memoria los agregados diarios de una ventana de 90 días y se
  refresca con observer queries y al volver a foreground. Todo con `async/await`.
- **SwiftData es la fuente de verdad** de comidas, guardados, perfil/objetivos y contextos.
- La UI pinta el "chrome" (títulos, secciones) al instante y cada sección carga sus datos con
  `.task` + placeholders `.redacted(reason: .placeholder)` — réplica del streaming por secciones
  de la web.

---

## 4. Modelo de datos (SwiftData)

La web tenía 5 tablas Postgres. En iOS quedan **3 modelos** (+ tipos embebidos); `activity_logs` y
`weight_logs` desaparecen porque HealthKit es la fuente de verdad.

### 4.1 `UserProfile` (singleton — una sola fila, creada al primer arranque)

| Propiedad | Tipo Swift | Notas |
|---|---|---|
| `goalKcal` | `Int?` | Objetivo kcal/día. Puede fijarlo el usuario o el auto-cálculo (§6.4) |
| `goalProteinG` | `Int?` | Objetivo proteína g/día |
| `goalBodyFatPct` | `Int?` | % grasa objetivo (default efectivo 15 si nil) |
| `goalWeightKg` | `Double?` | Peso objetivo (kg, 2 decimales) |
| `goalDate` | `Date?` | **nil = "auto"**: la fecha óptima se re-deriva del peso actual en cada cálculo |
| `goalsUpdatedAt` | `Date?` | Cuándo se recalcularon/guardaron los objetivos por última vez |
| `preferredFoods` | `String?` | Texto libre |
| `avoidedFoods` | `String?` | Texto libre |
| `personalContext` | `String?` | Markdown libre — se inyecta en el system prompt del coach |
| `scienceContext` | `String?` | Markdown de referencia científica — ídem |
| `createdAt` | `Date` | |

Se eliminan de la web: `email`, `terraUserId`, `lastSyncAt` (sin sync), `activityLevel`
(**[DECISIÓN]** legacy: existía en el schema pero el formulario ya no lo enviaba y ninguna fórmula
lo usa — se omite).

### 4.2 `FoodLog`

| Propiedad | Tipo Swift | Notas |
|---|---|---|
| `id` | `UUID` | |
| `loggedAt` | `Date` | `#Index` — todas las queries filtran/ordenan por esto |
| `foodDescription` | `String` | ("description" choca con reserved en algunos contextos) |
| `kcal` | `Int` | ≥ 0 (validar en dominio) |
| `proteinG` | `Double` | ≥ 0, redondeada a 1 decimal |
| `carbsG` | `Double` | ≥ 0, 1 decimal |
| `fatG` | `Double` | ≥ 0, 1 decimal |
| `source` | `FoodSource` (enum String Codable) | `text \| photo \| manual \| saved` |
| `breakdown` | `[FoodBreakdownItem]?` | Codable. La web lo guardaba como `raw_ai_response` jsonb; aquí tipado |
| `createdAt` | `Date` | |

### 4.3 `SavedMeal`

| Propiedad | Tipo Swift | Notas |
|---|---|---|
| `id` | `UUID` | |
| `name` | `String` | `@Attribute(.unique)` — el upsert de favoritos es por nombre |
| `kind` | `SavedMealKind` (enum) | `meal \| supplement`, default `meal` |
| `kcal`, `proteinG`, `carbsG`, `fatG` | `Int` / `Double×3` | `meal`: valores absolutos de una porción. `supplement`: valores **por 100 g** |
| `breakdown` | `[FoodBreakdownItem]?` | supplement: exactamente 1 ítem con `weightG = 100` |
| `timesUsed` | `Int` | default 0 |
| `lastUsedAt` | `Date?` | |
| `createdAt` | `Date` | |
| `steps` | `String` | default `""`. Preparación de una receta: si no está vacío, el guardado se lista en "Recetas" y `breakdown` son sus ingredientes |
| `slot` | `String` | default `""`. Franja sugerida de una receta: `desayuno`, `media_manana`, `comida`, `merienda`, `cena` o vacío (sin horario). Solo sugerencia |
| `suggestedTime` | `String` | default `""`. Hora sugerida `HH:mm`; vacía = la habitual de la franja (7:30, 11:00, 14:00, 16:30, 21:00) |
| `prepNight` | `Bool` | default `false`. La receta se prepara la noche antes |
| `photoPath` | `String` | default `""`. Foto del plato generada con IA: ruta en el bucket privado `recipe-photos` de Supabase |

En `FoodBreakdownItem`, `savedFoodID: UUID?` (opcional) enlaza el ingrediente de una receta con su guardado.

`FoodSeeder` precarga una vez productos de Consum (por 100 g, de la tabla del envase) y recetas hechas con ellos; nunca pisa un guardado con el mismo nombre.

**Orden de listado** (en todas las vistas de guardados): `timesUsed DESC, lastUsedAt DESC, createdAt DESC`.

### 4.4 Tipos embebidos

```swift
struct FoodBreakdownItem: Codable, Hashable, Identifiable {
  var id = UUID()          // solo local, para ForEach
  var name: String         // ¡queda en inglés! (es el search_query de USDA — comportamiento web preservado)
  var weightG: Int
  var kcal: Int
  var proteinG: Double     // 1 decimal
  var carbsG: Double
  var fatG: Double
}
```

Preferencias ligeras en `@AppStorage`: `appearance` (`system|light|dark`), `faceIDLockEnabled: Bool`.

---

## 5. HealthKit (reemplaza el sync HTTP)

### 5.1 Tipos leídos y semántica de agregación (paridad exacta con la web)

| Métrica | Tipo HealthKit | Unidad | Agregación diaria (web → nativo) |
|---|---|---|---|
| Pasos | `HKQuantityType(.stepCount)` | `.count()` | **SUMA** del día → `HKStatisticsCollectionQuery` `.cumulativeSum` |
| Kcal activas | `HKQuantityType(.activeEnergyBurned)` | `.kilocalorie()` | **SUMA** → `.cumulativeSum` (la conversión kJ→kcal de la web desaparece: HealthKit convierte unidades) |
| Kcal reposo | `HKQuantityType(.basalEnergyBurned)` | `.kilocalorie()` | **SUMA** → `.cumulativeSum` |
| HRV | `HKQuantityType(.heartRateVariabilitySDNN)` | `.secondUnit(with: .milli)` | **PROMEDIO** → `.discreteAverage`, 2 decimales |
| Sueño | `HKCategoryType(.sleepAnalysis)` | — | ver §5.2 |
| Peso | `HKQuantityType(.bodyMass)` | `.gramUnit(with: .kilo)` | **ÚLTIMA muestra del día** (por `endDate`), 2 decimales |
| % grasa | `HKQuantityType(.bodyFatPercentage)` | `.percent()` | **ÚLTIMA del día**; ⚠️ HealthKit devuelve fracción 0–1: **multiplicar ×100** antes de usar en fórmulas |

- **NO** leer `leanBodyMass`: la masa magra se **deriva** siempre como `peso × (1 − grasa/100)`.
- **NO** leer `dietaryEnergyConsumed`: la ingesta sale del registro de comidas de la app.
- Workouts se ignoran (la web también los ignoraba).
- Redondeos al presentar/agregar: pasos/kcal a entero (`Int(round(x))`), HRV y peso/grasa a 2
  decimales. Redondear **solo el total del día**, nunca muestra a muestra.

### 5.2 Sueño

Comportamiento web a preservar: el sueño se atribuye al **día de despertar** (día local del
`endDate` del sample) y se guarda como **minutos totales dormidos** (sin etapas). Varios tramos
que terminan el mismo día se suman.

Implementación nativa:

1. `HKSampleQuery` de `sleepAnalysis` de la ventana necesaria.
2. Filtrar a valores "dormido": `HKCategoryValueSleepAnalysis.allAsleepValues`
   (`asleepUnspecified`, `asleepCore`, `asleepDeep`, `asleepREM`). Excluir `inBed` y `awake`.
3. **[DECISIÓN — mejora sobre la web]**: fusionar intervalos solapados antes de sumar (la web
   sumaba todos los tramos de todas las fuentes tal cual, con riesgo de doble conteo si iPhone y
   banda Zepp escriben a la vez). Algoritmo: ordenar por `startDate`, merge de solapes, sumar
   duraciones fusionadas, atribuir al día local del `endDate` del bloque fusionado.
4. `sleepMinutes = Int(round(duración_total / 60))`. Un día sin samples → `nil` (no 0).

### 5.3 `HealthMetricsStore` (@Observable)

- Estructura `DayMetrics { date: String /*YYYY-MM-DD*/, steps: Int?, activeKcal: Int?, restingKcal: Int?, hrvMs: Double?, sleepMinutes: Int?, weightKg: Double?, bodyFatPct: Double? }` — espejo del agregado diario web.
- Al arrancar (y en cada refresco): 1 `HKStatisticsCollectionQuery` por métrica cuantitativa con
  `anchorDate` = medianoche local e `intervalComponents = DateComponents(day: 1)`, ventana **90
  días**, lanzadas **en paralelo** (`async let` / `TaskGroup`); sueño y peso/grasa con sample
  queries. Componer el diccionario `[dateKey: DayMetrics]`.
- **[DECISIÓN] Ventana TDEE = 90 días**: la web promediaba TODO su histórico porque su BD nacía
  con el primer sync; HealthKit puede tener años de datos que sesgarían el TDEE. 90 días replica
  el espíritu ("tu gasto real reciente") con datos acotados.
- `lastRefreshedAt: Date?` — sustituye al `last_sync_at` web. La tira de semana de Alimentación muestra
  "Actualizado {hora}" junto a las fechas, como Sueño (sin cabecera desde 2026-12-11) (**[DECISIÓN]**: la línea "Sincronizado hace X" cambia de significado:
  ahora es la última lectura de HealthKit completada).
- **Observer queries + background delivery**: `HKObserverQuery` por tipo, con
  `enableBackgroundDelivery` — frecuencia `.hourly` para steps/energía, `.immediate` para
  bodyMass/bodyFat/HRV/sleep. El handler refresca el store y llama a `refreshGoalsIfStale` (§6.4).
  También refrescar en `scenePhase == .active`.
- Peso: conservar el **instante real** de cada muestra (`endDate`) para la regresión de tendencia
  (**[DECISIÓN]**: la web normalizaba a las 12:00Z por limitación del pipeline; el timestamp real
  es estrictamente mejor para la regresión).

### 5.4 Autorización

`requestAuthorization(toShare: [], read: los7Tipos)` en el primer arranque (onboarding mínimo:
una pantalla con icono + explicación + botón "Conectar con Salud"). Si el usuario deniega, las
secciones de actividad muestran sus estados vacíos ("—", mensajes de §9/§12) — la app nunca
crashea ni bloquea por falta de permisos.

---

## 6. Lógica de dominio (fórmulas y constantes — portar 1:1)

> Estas funciones son la **identidad** de la app. Portar con los MISMOS nombres de constantes,
> los mismos clamps y los mismos redondeos. Cubrir con unit tests.

### 6.1 Constantes globales

| Constante | Valor | Uso |
|---|---|---|
| `ACTIVITY_DELTA_MIN / MAX` | −500 / +1000 | Clamp del ajuste por actividad de un día (balance retroactivo) |
| `WEEKLY_ON_TRACK_BAND` | 1000 kcal/semana | Banda "en plan" |
| `WEEKLY_MIN_LOGGED_DAYS` | 3 | Mínimo de días registrados para balance informativo |
| `TREND_MIN_POINTS` | 4 | Mínimo de pesajes para tendencia |
| `TREND_MIN_SPAN_DAYS` | 18 | Span mínimo de la tendencia |
| `RECOMP_DEADBAND_KG` | 0.5 | Cambio < 0.5 kg = "estable" |
| `KCAL_PER_KG` | 7700 | kcal por kg de peso |
| `MAINTENANCE_DEADBAND_KG` | 0.5 | \|Δpeso\| ≤ 0.5 ⇒ recomposición |
| `MIN_KCAL` | 1400 | Suelo de kcal objetivo |
| `GOALS_REFRESH_DAYS` | 7 | Recalcular recomendaciones si tienen ≥ 7 días |
| `SUPPLEMENT_REF_G` | 100 | Suplementos: macros por 100 g |
| `MAX_FOOD_ITEMS` | 25 | Máx. ítems de un análisis de comida |

### 6.2 Objetivo del día ajustado por actividad

- `avgActiveKcal` = media de kcal activas de los días **anteriores** (hoy excluido: su dato está
  incompleto), redondeada a entero. Ventana: los días con datos dentro de los 90 días del store.
- **Para HOY (ring)**: `activityBonus = max(0, activeKcalHoy − avgActiveKcal)` — el bonus **nunca
  resta** (si falta alguno de los dos datos, bonus = 0).
  `adjustedGoalKcal = goalKcal + activityBonus`.
- **Para días pasados (balance semanal)**: ajuste **simétrico** con clamp:
  `adjustedGoal(d) = baseGoal + clamp(activeKcal(d) − avgActiveKcal, −500, +1000)`
  (si falta activeKcal o la media → objetivo base sin ajustar).
- ⚠️ Esta **asimetría es intencional**: hoy solo suma (no castiga un día aún incompleto); el
  ajuste retroactivo sí puede restar en días de descanso.

### 6.3 Balance semanal

- Ventana: los **7 días COMPLETOS anteriores a hoy** (hoy excluido), claves de día locales.
- Por día: `net = adjustedGoal − intakeKcal`, **solo si el día tiene ≥ 1 comida registrada**;
  un día sin registrar → `net = nil` (un día sin registrar **NO** es un déficit) y se excluye de
  todas las sumas. `net > 0` = margen (por debajo del objetivo); `net < 0` = exceso.
- `net` semanal = suma de nets de los días registrados. También `weekdayNet` (L–V) y `weekendNet`
  (sáb/dom) por separado.
- Estado: `insufficient` si no hay objetivo o `loggedDays < 3`; `over` si `net < −1000`;
  `under` si `net > +1000`; `on_track` si `|net| ≤ 1000`.
- Iniciales de día en español: `["D","L","M","X","J","V","S"]` (índice = weekday, 0 = domingo).

### 6.4 Recomendaciones (BMR/TDEE/objetivos)

- `leanMassKg = weightKg × (1 − fatPct/100)` (del **último pesaje con peso y grasa**).
- **BMR Katch-McArdle**: `bmr = round(370 + 21.6 × leanMassKg)`.
- **TDEE medido** (no fórmula de multiplicadores): `tdee = round(avg(restingKcal)) + round(avg(activeKcal))`
  sobre los días con datos (ventana 90 días §5.3). Cada media se redondea **por separado**.
- Defaults: `targetFatPct = goalBodyFatPct ?? 15`; `targetWeightKg = goalWeightKg ?? pesoActual`
  (sin peso objetivo ⇒ mantenimiento/recomp, no cut).
- **Un solo motor**: kcal/proteína/balance/semanas salen SIEMPRE de `AdaptiveGoal.compute`
  (§6.4-bis: ritmo 0,3 %/sem en bulk, tope +15 % del mantenimiento, guardarraíl de cintura,
  suelo en mantenimiento). La calculadora heredada de la web (`calcRecommendations`,
  0,5 %/sem, superávit 100-500, déficit 750) se retiró: convivían dos motores con
  constantes distintas y enseñaban números incompatibles en la misma pantalla.
- **Corrección por cambio de pasos** (`StepShift`, aplicada en `MaintenanceResolver` a
  cualquier fuente): el mantenimiento es una media de ~4 semanas y tarda un mes en
  reflejar un cambio de rutina. Se suma `(media pasos 7 d − media pasos de la ventana) ×
  ActivityBurn.kcalPerStep(peso)`, acotado a ±400 kcal, ignorando diferencias < 1.000
  pasos y exigiendo ≥ 5 días recientes y ≥ 14 de ventana con dato. Se apaga sola cuando
  la ventana ya contiene el nuevo nivel. Evita que andar más convierta la recomposición
  en un déficit involuntario.
- **Coherencia peso/grasa objetivo** (`GoalCoherence`): el modo solo depende del peso, así
  que se descompone el objetivo en masa magra y grasa y se avisa (en «Tu objetivo» y en
  Ajustes) si pide perder > 0,5 kg de magra (con el peso mínimo que la conserva), ganar
  magra mientras baja el peso, o subir > 0,5 kg de grasa. Solo avisa; no cambia las kcal.
- `AdaptiveGoal.optimalGoalDate(weightKg, targetWeightKg, now)`: fecha al ritmo por
  defecto del motor (`defaultRateKgPerWeek`: bulk `min(0.40, max(0.10, peso×0.003))`;
  cut `min(0.70, max(0.30, peso×0.006))`); `days = ceil(|Δ| / rate × 7)`; recomp ⇒ hoy.
- Salidas auxiliares (1 decimal, calculadas aparte en Ajustes): `fatToLoseKg =
  max(0, grasaActualKg − grasaObjetivoKg)`, `leanToGainKg = max(0, magraObjetivoKg −
  magraActualKg)`.
- **`refreshGoalsIfStale`** (tras cada refresco de HealthKit): si `goalKcal != nil` y
  `goalsUpdatedAt` < 7 días → no hacer nada. Si no (o nunca hubo objetivo) y hay datos
  suficientes (peso + grasa + tdee) → recalcular y **persistir** `goalKcal`/`goalProteinG` +
  `goalsUpdatedAt = now`. Sin datos suficientes → no tocar nada.
- **Objetivo efectivo** para pintar la UI: el guardado por el usuario o, si no hay, la
  recomendación calculada al vuelo (con flag `recommended` para saber que aún no está guardada).

### 6.5 Tendencia de peso y composición (recomposición)

- Datos: pesajes de los últimos **30 días** (HealthKit), ordenados por instante ascendente.
- Regresión por **mínimos cuadrados** de cada métrica sobre el tiempo (x en días):
  `slopePerDay`; `totalChange = slope × spanDays`; `perWeek = slope × 7`. Si `n < 4` o
  `spanDays < 18` → tendencia nil.
- Métricas: peso (`kg`); con los pesajes que traen %grasa: `masaGrasa = kg × fat/100` y
  `masaMagra = kg × (100 − fat)/100`.
- Estado (deadband ±0.5 kg sobre `totalChange`), **prioridad exacta**:
  1. `insufficient` (sin tendencia de peso) → 2. `no_fat` (hay peso pero no bastan pesajes con
  grasa) → 3. `recomp` (grasa↓ y magra↑) → 4. `fat_gain` (grasa↑ — aviso prioritario) →
  5. `muscle_loss` (magra↓) → 6. `fat_loss` (grasa↓) → 7. `lean_gain` (magra↑) → 8. `stalled`.

### 6.6 Matemática de comidas

- `round1(x) = round(x × 10) / 10`.
- **`computeTotals(breakdown)`** — el desglose es la ÚNICA fuente de verdad; los totales SIEMPRE
  se recalculan de él al guardar: `kcal += round(item.kcal)`; `proteinG/carbsG/fatG` se acumulan
  aplicando `round1` **en cada paso** de la suma (paridad exacta con la web).
- **`scaleBreakdown(base, factor)`**: por ítem, `weightG/kcal` → `round`, macros → `round1`.
  Siempre escalar **desde la base guardada**, nunca desde un valor ya escalado.
- Raciones: `[0.5, 1, 2]` (labels `×0.5 / ×1 / ×2`, default ×1). Gramos de suplemento: presets
  `15/30/50 g`, valor inicial 100, factor = `grams / 100`.
- Validación al guardar/editar: kcal → entero ≥ 0; macros → `round1` ≥ 0; descripción ≤ 1000
  chars; nombre de guardado ≤ 120 chars.

---

## 7. Sistema de diseño

### 7.1 Paleta (Assets.xcassets, cada color con variante Any/Dark)

| Color asset | Light | Dark | Uso |
|---|---|---|---|
| `Background` | `#f6f8fb` | `#0a0e14` | fondo de pantalla |
| `Foreground` | `#0e1116` | `#e7ecf3` | texto principal |
| `Card` | `#ffffff` | `#121821` | tarjetas |
| `Primary` / `BrandAccent` | `#15d979` | `#18e083` | botones primarios, ring |
| `PrimaryForeground` | `#06210f` | `#06210f` | texto sobre primary |
| `Brand` | `#12c972` | `#18e083` | verde de datos |
| `BrandText` | `#06210f` (light) | `#18e083` (dark) | ⚠️ patrón web: texto "verde" usa brand-foreground en light y brand en dark |
| `Muted` | `#eff2f7` | `#1a222e` | fondos suaves, tracks |
| `MutedForeground` | `#5a6473` | `#8a95a6` | texto secundario |
| `Accent` | `#ecfbf3` | `#14241c` | fondos tinted verdes |
| `Destructive` | `#e5484d` | `#ff5c60` | errores, excesos |
| `Border` | `#e4e8ef` | `#ffffff16` (blanco α~8.6%) | hairlines |
| `Kcal` | `#ff6a2b` | `#ff7a3d` | naranja calorías |
| `Protein` | `#6d5df6` | `#8b7cff` | violeta proteína |
| `Carbs` | `#f5a524` | `#ffbe3d` | ámbar carbohidratos |
| `Fat` | `#ff4d8d` | `#ff6aa0` | rosa grasa (también sueño) |

La paleta semántica de datos (Kcal/Protein/Carbs/Fat/Brand) se usa **solo** en datos y gráficas,
nunca en chrome. Patrón de identidad: **chips/cápsulas con fondo del color al 10–12 % y texto del
mismo color** (`Color.brand.opacity(0.12)` + texto brand).

### 7.2 Tipografía

**[DECISIÓN]**: empaquetar **Manrope** (cuerpo) y **Space Grotesk** (display: títulos y todos los
números grandes) — ambas OFL, definen la identidad visual. Registrar en Info.plist (`UIAppFonts`).
Números SIEMPRE con cifras tabulares: usar Space Grotesk con `monospacedDigit` fallback, o
attribute `.monospacedDigit()` donde aplique. Jerarquía observada: H1 34pt bold display ("Hoy",
"Ajustes"…), títulos de sección 12pt semibold UPPERCASE tracking amplio muted, números héroe
24–30pt bold display, cuerpo 14–15pt, captions 11–12pt.

### 7.3 Formas, materiales y componentes

- Radio base **~17.6pt** (web `--radius: 1.1rem`); tarjetas ~24pt, chips/pills cápsula completa.
- Tarjetas: fondo `Card` + hairline `Border` (la web usa ring 1px, **sin sombra**). En dark puede
  usarse Liquid Glass sutil en superficies flotantes (bottom bar del chat, overlays), manteniendo
  el look "cockpit" de tarjetas sólidas `#121821`.
- Controles nativos con hit target **≥ 44pt** (los botones web de 32px NO se replican en tamaño).
- Segmented controls → `Picker(.segmented)`. Dialogs de formulario → `.sheet` con detents;
  confirmaciones destructivas → `.confirmationDialog`/`.alert`.
- Wheel pickers → `Picker(.wheel)`; aceptar el highlight nativo (**[DECISIÓN]**: no replicar la
  franja verde web).
- Toasts sonner → **feedback inline + haptics** (`.sensoryFeedback`): success `.success`, error
  `.error`. Sin overlay de toast salvo necesidad puntual.
- Skeletons → `.redacted(reason: .placeholder)` con la misma estructura de la vista real.
- Animación característica (única de la web, portar): el **energy ring** — ver §9.2.
- `ScrollView` con `.scrollBounceBehavior(.basedOnSize)`; respetar `accessibilityReduceMotion`.

### 7.4 Formato de números y fechas (global)

- `Locale(identifier: "es_ES")`: miles con punto, decimales con coma (`1.234`, `72,5`).
- Deltas con signo salvo cero: `+250`, `−0,3` (equivale a `signDisplay: "exceptZero"`).
- Dato ausente: **"—"** (em dash).
- Fecha larga: `"EEEE, d 'de' MMMM"` capitalizada ("Viernes, 4 de julio"). Corta: `"d MMM"`.
- Relativo: `RelativeDateTimeFormatter` es ("hace 5 minutos", "ayer").
- Duración de sueño: `"{h}h {m}m"`.

---

## 8. Navegación

`TabView` con 5 tabs (orden y nombres exactos). Cada una lleva su coach en el botón flotante:

| Tab | Título | SF Symbol | Pantalla |
|---|---|---|---|
| 1 | **Alimentación** | `fork.knife` | §9 (Hoy) y §10 (Comidas) |
| 2 | **Entreno** | `dumbbell.fill` | `Features/Training` |
| 3 | **Sueño** | `bed.double.fill` | `Features/Sleep`, mockup aprobado en `previews/2026-12-08-sueno.html` |
| 4 | **Piel** | `face.smiling` | `Features/Skin` |
| 5 | **Ajustes** | `gearshape.fill` | §12 |

**Sueño**: semana con la puntuación propia de cada noche (0-100: duración 50, horario 30,
despertares 20; `Domain/SleepScore.swift`), fases e hipnograma de la noche elegida,
preparación de hoy y constantes nocturnas frente a la base, lo de antes de dormir (cena,
lácteos, café, suplementos, entreno; `Domain/SleepFactors.swift`), patrones entre las
últimas 60 noches con comidas apuntadas y las dos últimas semanas.

Usar la tab bar **nativa** de iOS 26 (con su tratamiento Liquid Glass flotante, que ya se parece
a la píldora flotante de la web). Tint activo: `Brand`. La web ocultaba el nav en /login — sin
login en iOS, no aplica. Si `faceIDLockEnabled`, al arrancar/foreground se muestra overlay de
bloqueo hasta autenticar con `LAContext`.

---

## 9. Pantalla **Hoy**

Columna única scrolleable (ancho de contenido ~max 400pt centrado), padding horizontal 20pt,
separación entre secciones 20pt. **Orden visual exacto** (de arriba a abajo):

1. **Header**
2. Sección **ENERGÍA**: EnergyCard (ring + resumen de los 4 macros)
3. Sección **ACTIVIDAD**: 3 tarjetas stat
4. Sección **COMIDAS**: encabezado con acción "Añadir" + lista del día

Los títulos de sección: texto 12pt semibold **UPPERCASE** tracking amplio, color muted
("Energía", "Actividad", "Comidas").

### 9.1 Header

- Línea 1 (eyebrow): fecha larga en mayúsculas, 12pt medium tracking amplio muted
  (ej. "VIERNES, 4 DE JULIO").
- Línea 2: "Actualizado {hace X}" (12pt muted) — último refresco de HealthKit; oculto si aún no
  hay lectura. Relativo: minutos si < 60, horas si < 24 h, si no días.
- No se repite el título "Hoy": la fecha y la pestaña activa ya dan ese contexto y permiten
  que la información diaria empiece más arriba.
- Derecha: botón de apariencia (§12.7) — círculo 40pt con icono sol/luna.

### 9.2 EnergyCard (ring + macros)

Tarjeta con decoración: círculo difuso verde (`Brand` al 15 %, blur grande) asomando por la
esquina superior izquierda, recortado por el clip de la tarjeta. La tarjeta es **tappable**
(abre el modal §9.3 cuando hay objetivo; si no, abre su configuración) y muestra un chevron
`chevron.right` arriba a la derecha.

**Izquierda — Energy ring** (SwiftUI `Circle().trim` + `AngularGradient`/`LinearGradient`):

- Diámetro **128pt**, grosor de trazo **12pt**, `strokeLinecap .round`, empieza arriba (rotación −90°).
- Track completo en `Muted`. Arco de progreso `pct = min(1, eaten/goal)` con **gradiente de
  `Kcal` (#ff6a2b) → `Brand` (#12c972)**; si `eaten > goal` el gradiente termina en `Destructive`.
- Centro: número de kcal comidas (grande, display, tabular; **count-up animado 0→valor en 1.1 s**)
  y debajo "de {goal} kcal" (o "kcal hoy" si no hay objetivo), 11pt muted.
- El arco se anima de 0→pct en **1.2 s** con easing `timingCurve(0.22, 1, 0.36, 1)`. Respetar
  Reduce Motion (sin animación). Animar solo la primera aparición por sesión de la vista.
- El balance diario (restantes/de más), el bonus de actividad y cualquier recomendación
  contextual se reservan para el modal; la portada mantiene solo kcal + macros.

**Derecha — resumen compacto de macros** (columna flexible):

- Header "MACROS" y cuatro filas: Proteína, Carbos, Grasas y Fibra.
- Cada fila muestra color semántico, `{comido}/{objetivo} g` y barra de progreso de 5pt.
- Proteína/carbohidratos/grasas se vuelven destructive al superar su objetivo; en fibra,
  superar el objetivo es positivo.

### 9.3 Modal "Detalle de energía" (sheet al tocar la EnergyCard)

Solo disponible si hay objetivo. `.sheet` grande y scrolleable. Contenido:

- Título: **"Detalle de energía"**.
- Párrafo (13pt muted): "Tu objetivo base ya incluye tu actividad media. Solo se suma lo que hoy
  te has movido por encima de esa media; el gasto activo nunca se resta."
- Desglose en filas (etiqueta izquierda, valor tabular derecha): objetivo base, bonus por
  actividad, objetivo de hoy, comido y restantes/de más.
- Nota contextual con el cálculo del bonus de actividad.
- Sección **MACROS DE HOY** con las tarjetas detalladas de proteína, carbohidratos, grasas y fibra.
- Sección **BALANCE DE 7 DÍAS**:

- Fila: "BALANCE 7 DÍAS" (11pt medium uppercase muted) + a la derecha "{logged}/{total} d"
  (10pt tabular muted).
- Número grande: `net` semanal con signo salvo cero (24pt bold display). **Verde (BrandText) solo
  si `on_track`**; si no, color foreground normal — las desviaciones NUNCA van en rojo.
  " kcal" al lado en 12pt muted. Si `net == nil` → "—".
- Línea de estado (12pt medium): `on_track` → "**En plan esta semana**"; `over` → "**Por encima
  del plan**"; `under` → "**Por debajo del plan**".
- **Barras divergentes por día** (7 columnas): track de 32pt de alto con línea central hairline;
  cada día una barra de 8pt de ancho centrada: `height = max(2, round(|net|/maxAbs × 14))` pt
  (donde `maxAbs` = mayor |net| de la semana, mínimo 1); `net ≥ 0` → barra hacia ARRIBA en
  `Brand` sólido; `net < 0` → hacia ABAJO en `Brand` al 55 % (verde translúcido, no rojo); día
  sin registro → puntito redondo `Muted` en el centro. Debajo de cada barra, la inicial del día
  (9pt medium): sáb/dom en verde (BrandText), resto muted.
- **Estados insuficientes**: con < 3 días → "Registra {3 − loggedDays} días más para
  ver el balance".

### 9.4 Tarjeta "Peso y composición"

La tarjeta se muestra como primer bloque de **Ajustes › Objetivo y nutrición**, no en Hoy:

- Header: icono `waveform.path.ecg` (web: Activity) + "**Peso y composición**" (14pt semibold) +
  meta derecha "{points} pesajes · {days}d" (singular "pesaje" si 1; "28 días" si insuficiente).
- 3 columnas de métrica (Peso / Grasa / Músculo): label 11pt uppercase muted; valor = cambio
  total de la ventana con 1 decimal y signo salvo cero + " kg". Colores: **Peso siempre neutro**;
  **Grasa**: > 0 destructive, ≤ 0 verde; **Músculo**: < 0 destructive, ≥ 0 verde. Sin dato → "—".
- Línea de veredicto (12pt medium), textos exactos por estado:
  - `recomp` → "Recomposición en marcha: grasa ↓ y músculo ↑"
  - `fat_loss` → "Perdiendo grasa, músculo estable"
  - `lean_gain` → "Ganando músculo, grasa estable"
  - `muscle_loss` → "Estás perdiendo músculo — sube proteína y kcal" (destructive) + botón "Ajustar" → Ajustes
  - `fat_gain` → "La grasa está subiendo — revisa tu plan" (destructive) + botón "Ajustar"
  - `stalled` → "Sin cambios apreciables todavía"
  - `no_fat` → "Registra tu % de grasa para juzgar la recomposición"
- Estados vacíos: < 2 pesajes → "Registra tu peso para ver la tendencia."; si no llega a
  mínimos → "Necesito ~3 semanas de pesajes para ver la tendencia (llevas {n})."

### 9.5 Macros detallados del modal

Grid de 3 tarjetas iguales (Proteína / Carbohidratos / Grasas):

- Fila 1: puntito de color (8pt, `Protein`/`Carbs`/`Fat`) + label 12pt medium truncado.
- Fila 2: "**{eaten}** / {goal}g" — comido en semibold (destructive si `eaten > goal`), resto
  muted. Sin objetivo: "{eaten}g".
- Fila 3: barra de progreso 8pt de alto, cápsula, track `Muted`, fill `min(100%, eaten/goal)` del
  color de la macro (o `Destructive` si se pasa), animación de anchura 0.7 s ease-out.
- Objetivos: `goalProteinG` del perfil; `goalFatG = round(goalKcal × 0.25 / 9)`;
  `goalCarbsG = round((goalKcal − goalProteinG×4 − goalFatG×9) / 4)` (solo si existen los datos).
- Comido = suma de macros de las comidas de HOY, redondeada a entero para mostrar.

### 9.6 Sección Actividad

Grid de 3 tarjetas stat:

| Card | Icono (SF Symbol) | Color icono | Valor |
|---|---|---|---|
| "Pasos" | `figure.walk` (web: Footprints) | `Brand` | `steps` con separador de miles |
| "Kcal act." | `flame.fill` | `Kcal` | `activeKcal` |
| "Sueño" | `moon.fill` | `Fat` (rosa) | `"{h}h {m}m"` desde sleepMinutes |

Label 11pt uppercase muted; valor 20pt bold display tabular. Sin dato (nil **o 0** en sueño —
comportamiento web preservado) → "—".

La tarjeta **Sueño** es tappable: cierra la hoja y abre la pestaña Sueño (§8).

### 9.7 Sección Comidas

- Encabezado de sección con acción a la derecha: icono `plus` + "**Añadir**" (14pt medium verde)
  → navega al tab Comidas.
- Tira de días (semana pasada a semana próxima). En un día que no es hoy y tiene comidas, encima
  de la lista va una tarjeta con sus kcal y macros frente al objetivo actual (sin extra por
  actividad). Hoy no la lleva: ya está en Energía. Los suplementos no tienen sección en Hoy; se
  gestionan en Ajustes › Suplementos.
- **Lista de comidas de HOY**, orden descendente por hora, tarjeta única con filas separadas por
  hairline:
  - Fila: descripción (14pt, truncada) / sublínea: hora "HH:MM" + puntos de macro
    (P/C/G: puntito de color + "{n}g") — 12pt muted / derecha: "{kcal}" grande + "kcal".
  - Acciones por fila (botones icono, y **swipe actions** equivalentes):
    - `pencil` "Corregir" → **edición inline** (la fila se expande): campo descripción
      (placeholder "Descripción"), selector de hora, 4 campos numéricos con labels
      "kcal / P / C / G", botones "Cancelar" (X) y "Guardar cambios" (check verde).
      Al guardar: kcal → entero, macros → 1 decimal, negativos → 0, descripción ≤ 1000 chars.
    - `arrow.counterclockwise` "Repetir comida" → inserta una **copia con la hora actual** y
      `source = .manual`, sin confirmación; feedback háptico `.success`.
    - `trash` "Borrar" → `confirmationDialog`: **"¿Borrar «{descripción}»?"** (comillas latinas),
      acción destructiva "Borrar"; eliminación optimista con animación.
- **Estado vacío**: caja con borde discontinuo (dashed), tappable → tab Comidas:
  "Sin comidas registradas" (14pt medium) + "Toca para añadir la primera" (12pt muted).

### 9.8 Criterios de aceptación (Hoy)

- [ ] Con HealthKit sin permisos, la pantalla pinta con "—" y estados vacíos sin bloquear.
- [ ] El ring anima count-up + arco solo en la primera aparición; con Reduce Motion, sin animar.
- [ ] Un día de la semana sin comidas registradas muestra puntito, no barra, y no altera `net`.
- [ ] El bonus de hoy nunca es negativo; el balance retroactivo sí puede restar (test con datos).
- [ ] Repetir comida crea una copia con timestamp actual y aparece arriba de la lista.

---

## 10. Pantalla **Comidas** (registro) y **Guardados**

### 10.1 Estructura de la pantalla de registro

Título: **"Registrar comida"** (34pt bold display). Orden visual:

1. **Card Fecha/Hora**: dos selectores nativos (`DatePicker` compacto) — fecha con **tope hoy**
   (no futuro), hora default = ahora (fallback "12:00" si inválida). El `loggedAt` final se
   compone de fecha + hora locales.
   A la derecha del título, botón circular "…" (menú): **Armar plato**, **Plan semanal**,
   **Plan de compra**, **Gestionar**.
2. **Segmented** de 3 modos (labels exactos): **"Nueva" | "Guardados" | "Recetas"** — default Nueva. Se
   **oculta** mientras hay un borrador (preview) abierto.
3. Contenido del modo activo.
4. Mensaje de error (si lo hay) — 13pt destructive.
5. **Preview editable** (si hay borrador) — §10.3.

### 10.2 Modos de entrada

**Nueva**: texto, foto y código de barras juntos. Con foto, el texto hace de pista y
"Analizar" analiza la foto; aparece además "Leer tabla nutricional". Botones secundarios
"Foto" y "Código" (escáner) bajo el texto.

**Texto**: `TextEditor` (placeholder: "Ej: 2 huevos fritos con tostada de pan integral y 10g de
mantequilla", ≤ 1000 chars) + botón primario "**Analizar**" (pending: "Analizando…").
Errores: vacío → "Escribe qué comiste"; demasiado largo → "La descripción es demasiado larga".

**Foto**: sin foto → zona punteada con icono `camera` (36pt) y texto "Toca para hacer o elegir
una foto" (abre `confirmationDialog` cámara/fototeca o `PhotosPicker`). Con foto → preview
(altura máx ~256pt, aspect fill, esquinas redondeadas) + botón X circular (negro 60 %) arriba a
la derecha para quitarla + campo hint opcional (placeholder: "¿Qué es? Ej: pollo con arroz
(opcional)", ≤ 300 chars) + botón "**Analizar foto**".
Procesado antes de enviar: respetar orientación EXIF, reescalar a **lado mayor 1280 px**, JPEG
calidad **0.82**; si el resultado no es más pequeño que el original, usar el original; límite
**10 MB** ("La imagen es demasiado grande (máx. 10 MB)"; tipo no imagen → "El archivo debe ser
una imagen"; sin foto → "Selecciona una foto").

**Guardados**: lista de todos los `SavedMeal`, comidas y suplementos juntos (orden §4.3);
recetas arriba en su sección. Buscador (placeholder "Buscar…")
**solo si hay > 6**; filtro contains case-insensitive sin normalizar acentos. Fila: nombre
(capitalizado, truncado) + sublínea "{kcal} kcal · P {p}g · C {c}g · G {f}g". Tap → abre preview
con `base = breakdown` (si no hay breakdown, sintetizar 1 ítem con `weightG = 0` desde los
macros), `source = .saved`, modo ración. Link secundario "Gestionar" → pantalla §10.5.
Vacío: "Aún no tienes comidas guardadas. Analiza una comida y marca «Guardar como favorito», o
créala desde Gestionar." Búsqueda sin resultados: "Sin resultados."

**Recetas** (`RecipesList`): guardados `meal` con `steps` no vacío, agrupados por franja con
título "{Franja} · {hora}" (la `suggestedTime` de la primera receta o la habitual). La franja de
la hora actual va primero (pill "Ahora") y le siguen las demás en el orden del día; "Sin horario"
al final (lógica pura en `Domain/RecipePlan.swift`, test `verify-recipes.sh`). Nota: "El horario
es una sugerencia: puedes tomarlas cuando quieras." Fila: nombre, "{kcal} kcal", "{p} g prot." y
"La noche antes" si `prepNight`. Tap → ficha (`RecipeDetailView`, push), según el mockup
`previews/2026-12-08-recetas.html`:
- Foto del plato arriba, generada con Gemini (modelo de imagen, `GeminiClient.generateRecipePhoto`)
  al abrir una receta sin foto o con el botón ↻: JPEG de ~1024 px, subido a `recipe-photos/<id>.jpg`
  (guarda `photoPath`) y en caché en disco (`RecipePhotoStore`). Si falla, icono, motivo y
  "Reintentar"; nunca bloquea la ficha. Badge "Sin lácteos" si el nombre no lleva "(lácteo)".
- Título, franja y hora, "Datos por 1 porción ({g} g)", 4 tiles (kcal, proteínas, carbs,
  grasas) y barra apilada con el % de kcal de cada macro.
- Cantidad (0,5–3) y Porción (la receta, sus unidades, 100 g o 1 g). "Agregar a {franja de ahora}"
  registra un `FoodLog` con la hora actual (desglose escalado, `source = .saved`, suma `timesUsed`
  y escribe en Salud); la flecha deja elegir otra toma, que se registra a su hora habitual de hoy
  (nunca en el futuro). Después vuelve al resumen de Alimentación.
- Ingredientes con miniatura (`imageURL` del guardado), kcal y gramos. Tap → `ProductDetailView`
  del guardado (por `savedFoodID`; si no, por nombre; sin guardado, sin flecha).
- Pasos: las líneas "1. …" / "1) …" son pasos numerados, las demás subtítulos. Se tachan al
  tocarlos (solo en memoria).

En el editor de un guardado (no suplemento), bloque "Horario sugerido — opcional": chips de franja
(y "Sin horario"), hora y "Se prepara la noche antes".

Suplementos (kind `supplement`) dentro de Guardados: tap → preview en modo gramos: breakdown = 1 ítem por
100 g, `grams = 100`. Vacío: "Aún no tienes suplementos. Créalos con sus valores por 100g desde
Gestionar."

### 10.3 Preview editable (borrador)

Convergen aquí los 4 modos. Orden visual:

1. Campo nombre (placeholder "Nombre de la comida") — prellenado con el `name` de Gemini (español) o el nombre del guardado.
2. **Solo si viene de guardado** (desaparece si se edita/añade/borra un ítem a mano — el borrador se "desancla" de la base: `savedBase = nil`, factor 1):
   - `meal`: selector de **ración** `×0.5 | ×1 | ×2` (default ×1) — re-escala SIEMPRE desde la base.
   - `supplement`: selector de **gramos** con presets "15 g | 30 g | 50 g" + valor libre (default 100) — factor `grams/100`.
3. **Grid de 4 tarjetas de totales** (recalculadas en vivo con `computeTotals`): "Kcal" (color
   `Kcal`), "Prot" (`Protein`), "Carbs" (`Carbs`), "Grasa" (`Fat`) — número grande + label.
4. **"Desglose"**: tarjeta por ítem: campo nombre (placeholder "Alimento") + botón `trash` (sin
   confirmación) + grid de 5 campos numéricos: "g / kcal / P / C / G".
5. Botón punteado "**Añadir alimento**" (añade ítem vacío).
6. Card **"Guardar como favorito"**: icono `star` + toggle; al activar: campo "Nombre del
   favorito" + nota "Si ya existe uno con ese nombre, se actualizará."
7. Error si lo hay.
8. Fila final: "**Descartar**" (secundario) | "**Guardar**" (primario; disabled si el desglose
   está vacío; pending "Guardando…").

**Al guardar** (`saveFoodLog`):
- Recalcular totales **desde el breakdown** (ignorar cualquier total en pantalla).
- Insertar `FoodLog` con `loggedAt` de la card Fecha/Hora, `source` del modo de origen.
- Si vino de un guardado: `timesUsed += 1`, `lastUsedAt = now` (reordena las listas).
- Si el toggle favorito está activo: **upsert por nombre** (`name = nombreFavorito ?? descripción
  ?? "Comida"`, truncado a 120): si existe, actualizar solo kcal/macros/breakdown y **preservar**
  `kind`, `timesUsed`, `lastUsedAt`; si no, crear con kind `meal`.
- Éxito: **cambiar al tab Hoy** (equivalente del redirect web a /dashboard) + háptico success.
  Sin toast. Error: "No se pudo guardar: {detalle}" / "Ponle un nombre" si falta nombre de favorito.

### 10.4 Pipeline de análisis (Gemini + USDA) — §13 para los servicios

`analizar(descripción | foto+hint) → ParseResult{name, items[{search_query, weight_g}]} →
máx 25 ítems → por cada ítem, USDA en PARALELO (TaskGroup) → FoodBreakdownItem`:

- USDA devuelve macros **por 100 g** → `ratio = weight_g / 100`;
  `kcal = round(usdaKcal × ratio)`; macros = `round1(usda × ratio)`.
- `name` del ítem = `search_query` (inglés — comportamiento web preservado).
- USDA sin resultado o error → ítem con macros a 0, **sin error visible** (el usuario corrige a mano).
- Errores Gemini: 429 → "Límite de Gemini alcanzado. Espera {n}s." (del `retryDelay` de
  `error.details`) o "Límite de Gemini alcanzado. Inténtalo en un momento."; otros →
  "No se pudo analizar: {detalle}" (mensaje real truncado a 220 chars con "…").

### 10.5 Pantalla "Comidas guardadas" (gestión)

Navegación push desde el modo Guardados ("Gestionar") — header: botón atrás circular
(`chevron.left`) + título "**Comidas guardadas**".

1. **Form de creación manual**: segmented "Comida | Suplemento"; label de valores: "Valores de la
   porción" (comida) / "Valores por 100g" (suplemento); campos: nombre (placeholder comida:
   "Nombre (ej: Tortilla de 2 huevos)"; suplemento: "Nombre (ej: Proteína Whey)") + grid numérico
   — comida: 5 campos (g/kcal/P/C/G); suplemento: 4 (sin g; `weightG` forzado a 100). Botón
   "Guardar comida" / "Guardar suplemento". Éxito: "{Comida|Suplemento} guardado «{nombre}»"
   (texto literal web, "guardado" invariable) + reset del form.
2. **Sección "Suplementos"** (si hay) y **"Comidas"** (label visible solo si también hay
   suplementos). Fila: nombre + sublínea macros ("{kcal} kcal · P… · C… · G…" + " / 100g" en
   suplementos) + acciones: `pencil` (rename inline con check/X, autofocus) y `trash`
   (confirmación "¿Borrar «{nombre}»?", borrado optimista).
3. Vacío total: "Aún no tienes comidas guardadas."

### 10.6 Criterios de aceptación (Comidas)

- [ ] Analizar "2 huevos fritos con tostada" produce un preview con ≥ 2 ítems, totales = suma del desglose.
- [ ] Editar un gramo de un ítem NO cambia otros ítems; los totales se recalculan en vivo.
- [ ] Cambiar la ración ×2 → ×0.5 escala siempre desde la base (sin acumulación de redondeos).
- [ ] Editar a mano un ítem de un guardado oculta el selector de ración.
- [ ] Guardar favorito con nombre existente actualiza macros y conserva `timesUsed` y `kind`.
- [ ] Sin API keys configuradas, Texto/Foto muestran un error claro que enlaza a Ajustes (§12.6).

---

## 11. Pantalla **Coach** (chat) y **Contexto**

### 11.1 UI del chat

- **Header**: icono `sparkles` (20pt) en cuadrado 40×40pt redondeado fondo `Primary` +
  "**Coach**" (20pt bold) + "Basado en tus datos reales" (12pt muted).
- **Hilo scrolleable** (separación 12pt). Mensaje inicial fijo del assistant:
  **"Hola, soy tu coach. ¿En qué te puedo ayudar hoy?"**
- **Burbujas**: ancho máx 82 %; radio ~14pt (rounded-md web, NO burbuja iMessage); usuario a la
  derecha (fondo `Primary`, texto `PrimaryForeground`, texto plano); coach a la izquierda (fondo
  `Card` + hairline, **Markdown renderizado** — usar swift-markdown-ui o `AttributedString` con
  soporte GFM básico: negritas, listas, tablas, código).
- **Indicador de espera**: burbuja del coach con 3 puntos (6pt) animados con delays 0/150/300 ms.
- **Input** anclado abajo (safe area, material glass): `TextField(axis: .vertical)`
  `.lineLimit(1...6)`, placeholder "**Pregunta algo…**", cápsula; botón circular 44pt `Primary`
  con `arrow.up` ("Enviar"), disabled si vacío o pending.
- **Errores** (texto 12pt destructive centrado, conserva los mensajes): 429 → "Límite de Gemini
  alcanzado." + " Espera {n}s." si hay retryDelay; resto → "Error del asistente: {detalle≤220}".
- **[DECISIÓN]** Historial **efímero** (en memoria, se pierde al matar la app — paridad web);
  ventana enviada a Gemini: **últimos 30 mensajes**; mensaje ≤ **2000 chars**. Sin streaming
  (respuesta en bloque + indicador), como la web.

### 11.2 System prompt (verbatim — interpolar datos reales)

Fuentes de datos: último pesaje (HealthKit), medias de **los últimos 7 días con datos** de
pasos/kcal activas (HealthKit, enteros), suma de kcal de las comidas de HOY (SwiftData), perfil
(SwiftData). Fallbacks literales exactos:

```
Eres un coach personal de nutrición y fitness especializado en composición corporal.
Responde siempre en español. Sé directo, concreto y motivador. Sin relleno.

DATOS DEL USUARIO:
- Peso actual: {X kg | "sin datos"}
- Grasa corporal actual: {X% | "sin datos"}
- Objetivo grasa corporal: {X% | "15% (por defecto)"}
- Objetivo calorías/día: {X kcal | "sin establecer"}
- Objetivo proteína/día: {Xg | "sin establecer"}
- Calorías ingeridas hoy: {X kcal | "sin registro"}
- Media pasos/día (7d): {X | "sin datos"}
- Media kcal activas/día (7d): {X | "sin datos"}
- Alimentos preferidos: {texto | "sin indicar"}
- Alimentos a evitar: {texto | "sin indicar"}

=== CONTEXTO PERSONAL (lo que sabemos del usuario) ===
{personalContext, solo si no está vacío}

=== BASE CIENTÍFICA (conocimiento de referencia y fuentes) ===
{scienceContext, solo si no está vacío}

Cuando el usuario pregunte sobre progreso, dieta, entrenamiento o cualquier duda de salud, responde basándote en estos datos reales y en el CONTEXTO PERSONAL. Apóyate en la BASE CIENTÍFICA para justificar recomendaciones. Si faltan datos, indícalo y sugiere cómo obtenerlos.
Al sugerir comidas, recetas o menús, prioriza sus alimentos preferidos y NO incluyas los alimentos a evitar (a menos que el usuario lo pida explícitamente).
```

### 11.3 Detección de intención "actualiza mi contexto"

Antes de responder, sobre el texto en minúsculas y **sin acentos** (folding diacrítico):

- ¿Menciona ciencia? `base cientifica | informacion cientifica | base de conocimiento`
- ¿Menciona personal? `(mi |al |el )?contexto( personal)?`
- ¿Verbo de edición? `\b(actualiza|actualizar|anade|anadir|agrega|agregar|apunta|apuntar|guarda|guardar|mete|meter|incorpora|incorporar|registra|registrar|recuerda|recordar)\b`
- Requiere mención + verbo. Ciencia tiene prioridad sobre personal. Si no matchea → chat normal.

Si matchea: llamar a `rewriteContextDoc` (§11.4), añadir mensaje del assistant "He preparado esta
actualización de tu {contexto personal|base científica}. Revísala y confírmala para guardarla." y
mostrar **tarjeta de propuesta**: borde `Brand` 40 %, fondo `Brand` 8 %; label uppercase
"Propuesta · Contexto personal" / "Propuesta · Base científica"; texto propuesto en `<pre>`
scrolleable (máx ~256pt, fuente pequeña); botones pill: "**Guardar**" (check, primario) y
"**Descartar**" (X, secundario). Confirmar → persistir en `UserProfile` + mensaje "Guardado en tu
{…}. Ya lo tendré en cuenta."; descartar → "Vale, no he cambiado nada." Error al guardar → "No se
pudo guardar: {…}". La propuesta pendiente se descarta si el usuario envía otro mensaje.

### 11.4 Prompt de reescritura de contexto (verbatim)

Rol según documento:
- personal: "Editas el DOCUMENTO DE CONTEXTO PERSONAL de un usuario de una app de salud (perfil, objetivos, hábitos, preferencias, aprendizajes)."
- science: "Editas la BASE DE CONOCIMIENTO CIENTÍFICO de una app de salud (principios, rangos, fuentes y estudios para lograr o ajustar objetivos)."

```
{role}
Te doy el DOCUMENTO ACTUAL en markdown y una INSTRUCCIÓN del usuario.
Devuelve el documento COMPLETO actualizado en markdown, integrando la instrucción de forma coherente.
Reglas:
- Mantén la estructura por secciones (encabezados ##). Crea una sección nueva solo si hace falta.
- Conserva toda la información válida existente salvo que la instrucción pida cambiarla o borrarla.
- Sé conciso y claro. Sin relleno. Escribe en español.
- Responde ÚNICAMENTE con el markdown del documento, sin comentarios ni vallas de código.

DOCUMENTO ACTUAL:
"""
{documento actual, o la plantilla vacía correspondiente}
"""

INSTRUCCIÓN:
"""
{mensaje del usuario}
"""
```

Post-proceso: quitar vallas ` ```markdown … ``` ` si el modelo las añade, y `trim`.

Plantillas de documento vacío (usadas como base y como placeholder de los editores):

- personal: `## Perfil\n\n## Objetivos y por qué\n\n## Hábitos y rutina\n\n## Preferencias y restricciones\n\n## Aprendizajes / qué ha funcionado\n\n## Notas recientes\n`
- science: `## Principios (déficit, proteína, etc.)\n\n## Composición corporal\n\n## Fuentes\n`

### 11.5 Pantalla "Contexto" (push desde Ajustes)

- Título "**Contexto**" (34pt bold) + subtítulo "Lo que el Coach sabe de ti y sus fuentes".
- Dos secciones:
  1. Label "**Contexto personal**" + hint "Perfil, objetivos, hábitos, preferencias y
     aprendizajes. Lo puedes editar aquí o pedirle al Coach que lo actualice." + `TextEditor`
     (~12 líneas, fuente mono pequeña).
  2. Label "**Base científica**" + hint "Principios, rangos y fuentes para lograr o ajustar tus
     objetivos. El Coach se apoya en esto para justificar sus recomendaciones." + `TextEditor`.
- Límite **20.000 chars por documento**. Botón pill grande "**Guardar contexto**" (pending
  "Guardando…"); guarda ambos a la vez; éxito: "Guardado correctamente." (chip verde brand 12 %).

---

## 12. Pantalla **Ajustes**

Título "**Ajustes**" + botón de apariencia. **Orden visual exacto**:

Dentro de **Objetivo y nutrición**, la tarjeta "Peso y composición" (§9.4) aparece primero;
desde ella se puede registrar cintura o abrir directamente el editor del objetivo.

### 12.1 InfoCards de composición (grid 2×2)

"Peso actual" / "Grasa actual" / "Grasa a perder" / "Músculo a ganar". Cada card: label 11pt
uppercase muted, valor grande display ("{72,5} kg", "{18,3}%"), y **delta** vs el pesaje anterior
(los 2 últimos pesajes de HealthKit): `diff = actual − anterior`; si `|diff| < 0.05` → "±0 {ud}"
neutro; color **verde si acerca al objetivo** (`|actual − objetivo| < |anterior − objetivo|`),
rojo si aleja; formato 1 decimal signo salvo cero ("−0,3 kg"). "Grasa actual" usa el rosa `Fat`
como acento. "Grasa a perder" / "Músculo a ganar" salen de `fatToLoseKg`/`leanToGainKg` (§6.4).
Sin datos: "Sin datos de peso/grasa todavía."

### 12.2 Sección OBJETIVO

Tarjeta de 3 columnas **tappable** (abre el sheet "Tu objetivo"): "Peso obj." (valor + sub
"actual {X}"), "Grasa obj." (ídem), "Fecha" (valor "d MMM" + sub "fijada" | "óptima" | "recomp";
en recomp el valor es "—"). Header de sección con acción "Editar" (`pencil`).

**Sheet "Tu objetivo"**:

- **Wheel picker de peso**: paso **0,5 kg**, rango dinámico `wMin = max(40, round(base − 15))` a
  `wMax = round(base + 20)` (base = peso actual o 70), label con 1 decimal; pie "actual {X} kg" o "kg".
- **Wheel picker de grasa**: enteros **8–30 %**, pie "actual {X}%" o "% grasa corporal"; default 15.
- **Fecha**: `DatePicker` (mínimo hoy) + botón "**Usar óptima**" que aplica `optimalGoalDate`
  (§6.4). Si el usuario no fija fecha manual, se guarda `goalDate = nil` (modo auto).
- Al guardar el formulario de Ajustes se persisten: `goalWeightKg` (2 dec), `goalBodyFatPct`
  (entero), `goalDate` (nil si auto), `goalKcal = recommendedKcal` e `goalProteinG` recalculados,
  y `goalsUpdatedAt = now` solo si se envió un `goalKcal`.

### 12.3 Sección RECOMENDACIONES

Subtítulo: "{Actualizadas hoy|ayer|hace N días · d MMM | Aún sin guardar} · se recalculan solas
al sincronizar tras 7 días". Tabla de **6 filas** (labels exactos, cada una tappable → modal
explicativo con secciones **QUÉ ES / FÓRMULA / CON TUS DATOS**):

| Fila | Sub | Valor |
|---|---|---|
| "Metabolismo basal (BMR)" | "Katch-McArdle · usando tu masa magra real" | `{bmr} kcal` |
| "Gasto total diario (TDEE)" | "Media real de tus registros de actividad" | `{tdee} kcal` |
| "Balance diario" | dinámico: "Ritmo objetivo ±n kg/sem" / "Mantenimiento + proteína alta" | `+{n}` / `−{n}` / "Mantenimiento" |
| "Calorías objetivo/día" (highlight brand 8 %) | — | `{goalTarget.kcal} kcal` |
| "Proteína objetivo/día" (highlight) | "2 g por kg de peso corporal" | `{goalTarget.proteinG} g` |
| "Tiempo estimado" | — | "{n} semanas" o "—" |

Hint bajo la tabla: "Toca cualquier fila para ver su fórmula con tus datos."
Sin actividad: "Sin datos de actividad todavía. Sincroniza desde el iPhone para calcular tu TDEE
real." → en iOS: "Sin datos de actividad todavía en Salud."

**Modal del TDEE** incluye **gráfica de 30 días** (Swift Charts): barras apiladas por día —
reposo (gris `Muted` 35 %) + activa (naranja `Kcal`, esquinas superiores 3pt, ancho máx 22pt) —,
línea de referencia discontinua (dash 4-4) verde `Brand` en la media, eje X "d MMM" (~6 ticks),
tooltip/annotation "Reposo/Activa/Total {X} kcal", leyenda "Reposo · Activa · Media".
Vacía: "Aún sin registros del último mes." 

### 12.4 Sección PREFERENCIAS DE COMIDA

Dos campos de texto libre: "Alimentos preferidos" (placeholder "Ej: pollo, salmón, arroz, huevos,
yogur griego, fruta") y "Alimentos a evitar" (placeholder "Ej: cerdo, fritos, bebidas azucaradas,
ultraprocesados"). Nota: "El Coach los tendrá en cuenta al sugerirte comidas y menús."

### 12.5 Link "Contexto del Coach"

Fila con icono `text.book.closed` (web: NotebookPen), título "Contexto del Coach", sub "Tu
perfil, hábitos y base científica" → push a §11.5.

### 12.6 Sección API KEYS **(nueva en iOS)**

Campos seguros para **Gemini API key** y **USDA API key**, guardadas en Keychain
(`kSecAttrAccessibleAfterFirstUnlock`). Ayuda breve con dónde obtenerlas (Google AI Studio /
api.data.gov). Sin key: los flujos de análisis y chat muestran error claro con link aquí.

### 12.7 Sección APARIENCIA Y SEGURIDAD **(sustituye al login web)**

- **[DECISIÓN]** Apariencia: `Picker` **Sistema | Claro | Oscuro** (`@AppStorage`,
  `preferredColorScheme`) — más idiomático que el toggle binario web. El botón sol/luna de los
  headers alterna claro/oscuro (paridad web).
- Toggle "**Bloquear con Face ID**" (`LocalAuthentication`).
- Se elimina: login, "Cerrar sesión", rate-limit.

### 12.8 Guardado

Botón pill grande "**Guardar ajustes**" (pending "Guardando…"); feedback inline: éxito "Guardado
correctamente." / error "No se pudo guardar: {detalle≤220}". (`goalsUpdatedAt` solo se toca
cuando se recalculan recomendaciones — no en cada guardado de preferencias.)

### 12.9 Analíticas (registro de análisis de sangre)

Fila "**Analíticas**" en la lista principal de Ajustes (push a `LabsView`). Subtítulo: "Última:
{fecha} · {n} a vigilar" o "todo en rango".

- **Modelo**: `LabPanel` (SwiftData), uno por informe: fecha, origen, `fasting`,
  `trainedWithin72h`, datos del mismo día opcionales (peso, talla, cintura, tensión, pulso), nota y
  los valores como `[LabResult]` serializado en `resultsData` (el catálogo crece sin migrar).
  `LabResult` guarda el valor y, si se copió, el rango impreso por el laboratorio, que manda sobre
  el del catálogo.
- **Catálogo** (`Domain/LabMarkers.swift`): 40 marcadores en 7 categorías, con unidad de
  laboratorio español, rango por defecto, `lowMatters` (un TG o una GPT bajos no se marcan) y un
  `targetHigh` más estricto solo con base publicada (glucosa ≤ 99, ADA; GPT ≤ 33 en hombres, ACG
  2017). Lectura por valor: en rango / sobre objetivo / bajo / alto.
- **Índices** (`Domain/LabIndices.swift`): TyG = ln(TG × glucosa / 2) (gris 8,5, alto 8,8);
  TG/HDL en mg/dL (gris 2, alto 3); VAI de hombre (Amato 2010; gris 1,5, alto 2,23); HOMA-IR =
  glucosa × insulina / 405 (gris 2,5, alto 3,8); FLI (Bedogni 2006; gris 30, alto 60). VAI y FLI
  usan la cintura del informe o la medición de Salud más cercana (±21 días) y el IMC del informe
  o talla del perfil + pesaje cercano.
- **Para la próxima analítica**: repetir lo marcado en la última, CK si GOT o GPT salieron
  marcadas, y lo recomendable nunca medido, agrupado por quién lo pide (cabecera / endocrino /
  opcional), con consejos de preparación (ayunas, 5-7 días sin pesas para GOT/GPT/CK, hormonas
  a primera hora).
- **Evolución**: rejilla por informe con TyG, TG/HDL, VAI y cintura. Tocar un valor del detalle
  abre su historia entre informes (gráfica desde 2 puntos).
- **Coach**: los prompts nutrición, entreno y general reciben la última analítica (valores
  marcados, índices, notas y lo pendiente) vía `LabSummary.coachText`.
- **Precarga local**: `LabSeeder` lee `Resources/LabSeed.json` si existe y mete cada informe una
  sola vez (no resucita uno borrado). Ese archivo está en `.gitignore`: los valores de salud no van
  al repositorio.
- Verificación de dominio: `./verify-lab-math.sh`.

---

## 13. Servicios externos

### 13.1 IA: Claude (principal) y Gemini (respaldo)

- **Proveedor principal: Claude Haiku 5.5** (`claude-haiku-5-5`, Messages API de Anthropic,
  `POST https://api.anthropic.com/v1/messages`, headers `x-api-key`, `anthropic-version: 2023-06-01`).
  Key `ANTHROPIC_API_KEY` en Keychain (Ajustes › API Keys).
  - `ClaudeTransport` traduce el cuerpo Gemini descrito abajo: `systemInstruction` → `system`,
    `contents` → `messages` (rol `model` → `assistant`), `inlineData` → bloque `image` base64.
    `responseMimeType: application/json` se pide en `system` y las vallas ```json se limpian al
    parsear. Sin `temperature` ni prefill (400 en Haiku 5.5); effort por defecto (`medium`);
    `max_tokens` ≥ 16000 porque el thinking cuenta dentro.
  - Ante 429/500/502/503/504/529 reintenta una vez tras 1 s. Si Claude falla por cualquier
    motivo y hay key de Gemini, la petición pasa a la cadena Gemini; si no la hay, se muestra el error.
  - `stop_reason: refusal` se trata como error.
- **Respaldo: Gemini** (Google Generative Language API), solo si hay key de Gemini.

- Endpoint: `POST https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent`
  - Texto y chat: `gemini-3.8-flash`.
  - Reintentos: ante HTTP 429/500/503/504 se reintenta una vez tras 2 s con el mismo
    modelo y después con `gemini-3.7-flash` y `gemini-3.6-flash` (1 s entre ellos); cualquier otro error se propaga sin reintentar.
  - Fotos (plato §10.4 y tabla nutricional §10.6): `gemini-3.8-flash`, con
    `generationConfig.mediaResolution: MEDIA_RESOLUTION_HIGH`; el análisis de plato añade
    `thinkingConfig.thinkingLevel: MEDIUM` para mejorar la estimación de porciones.
- Header: `x-goog-api-key: {key}` + `Content-Type: application/json`.
- **Chat**: body `{ systemInstruction: {parts:[{text: systemPrompt}]}, contents: [...] }`;
  roles: `assistant → "model"`, `user → "user"`; sin temperature/safetySettings/maxTokens.
  Respuesta: `candidates[0].content.parts[0].text`.
- **Análisis de comida (texto)**: body `{ contents: [{parts:[{text: prompt}]}],
  generationConfig: { responseMimeType: "application/json" } }`. Prompt **verbatim**:

```
You are a nutrition expert. Given a meal description in any language, identify each food component and estimate its weight in grams.
Return ONLY valid JSON:
{"name":"nombre corto del plato en español (máx 40 caracteres)","items":[{"search_query":"english term for USDA search","weight_g":100}]}

Rules:
- name: short Spanish meal name (e.g. "Huevos fritos con tostada", "Pollo a la plancha con arroz")
- Use English search terms for USDA FoodData Central
- Estimate realistic gram weights
- Include cooking method in search_query
- Split mixed dishes into components

Meal: "{descripción}"
```

- **Análisis de foto**: `contents: [{parts:[{inlineData:{mimeType, data: base64}}, {text: prompt}]}]`
  (imagen ANTES del texto) + mismo `generationConfig`. Prompt **verbatim** (hintLine = si hay
  hint: `The user says this is: "{hint}". Use this to identify the food items, but estimate
  weights and portions from the photo.`; si no: `Identify all food items from the photo.`):

```
You are a nutrition expert. {hintLine}
Return ONLY valid JSON:
{"name":"nombre corto del plato en español (máx 40 caracteres)","items":[{"search_query":"english term for USDA search","weight_g":100}]}

Rules:
- name: short Spanish meal name (e.g. "Tortilla con ensalada", "Salmón con verduras")
- Use English search terms for USDA FoodData Central
- Estimate realistic gram weights based on visual portion size
- Include cooking method if visible
- Split mixed dishes into components
```

- Manejo de error común: si `!ok`, parsear `error.message` y `error.details[].retryDelay` →
  error tipado `{status, retrySeconds}` para los copys de 429.

### 13.2 USDA FoodData Central

- `GET https://api.nal.usda.gov/fdc/v1/foods/search?query={q}&api_key={key}&dataType=Foundation,SR%20Legacy&pageSize=1`
- Tomar `foods[0]` y mapear `foodNutrients` por `nutrientId`: **1008 → kcal, 1003 → proteína,
  1004 → grasa, 1005 → carbs** (valores por 100 g). Sin resultado/error → nil (ítem a 0).
- **Caché de 24 h por query** (la web usaba revalidate 86400): `URLCache` con política propia o
  diccionario persistido con timestamp.
- Llamadas por ítem **en paralelo** con `TaskGroup`, máx 25 ítems.

---

## 14. Estados de carga, vacío y error (reglas transversales)

- Cada sección carga con `.task` independiente y muestra `.redacted(.placeholder)` con la misma
  geometría de la vista real (paridad con los skeletons por-sección de la web). SwiftData local
  es síncrono → solo las secciones de HealthKit/red necesitan placeholder real.
- Filosofía de errores single-user: **mostrar la causa real**, truncada a 220 chars con "…" —
  nunca "Algo salió mal" genérico. Errores inline en cajas `Destructive` 10 %, no alerts.
- Acciones optimistas (borrar comida/guardado): actualizar la UI al instante y revertir si falla.
- Dato ausente → "—". Nunca romper el layout por datos faltantes.

---

## 15. Rendimiento y optimización

1. **HealthKit**: una `HKStatisticsCollectionQuery` por métrica para toda la ventana (no una
   query por día); las 5+ queries en paralelo. Resultados cacheados en memoria en
   `HealthMetricsStore`; invalidar por observer o cambio de día, no por navegación.
2. **SwiftData**: `FetchDescriptor` con predicados por rango de `loggedAt` y `fetchLimit`;
   `#Index` en `FoodLog.loggedAt`. Nada de traer toda la tabla y filtrar en memoria (excepto
   guardados, que son pocos).
3. **Observation**: `@Observable` de grano fino — que una actualización de pasos no re-renderice
   la lista de comidas.
4. **Arranque**: el chrome pinta síncrono; nada de bloquear el primer frame con HealthKit.
   Objetivo: primer frame < 100 ms en dispositivo.
5. **Imágenes**: reescalado con `UIGraphicsImageRenderer`/CoreGraphics fuera del main actor.
6. **Swift 6 strict concurrency** activado; servicios como `actor` donde toque
   (USDA cache, Keychain).
7. Animaciones baratas: el ring es un `Circle().trim` — no Canvas ni timeline salvo necesidad.
8. **Tests**: unit tests de TODO §6 (balance, tendencia, recomendaciones, food math) con casos
   fijados (p. ej.: `adjustedGoalForDay(2000, 900, 500) == 2400`; clamp inferior:
   `adjustedGoalForDay(2000, 0, 800) == 1500`; `AdaptiveGoal.compute` en modo cut/bulk/recomp;
   `computeTotals` con redondeo por paso).

---

## 16. Diferencias deliberadas web → iOS (resumen)

| Tema | Web | iOS **[DECISIÓN]** |
|---|---|---|
| Datos de salud | HTTP push de Health Auto Export → Postgres | HealthKit directo, ventana 90 días, observers + background delivery |
| Auth | NextAuth Credentials + bcrypt + rate limit | Sin login; Face ID opcional |
| Zona horaria | `Europe/Madrid` hardcoded | `Calendar.current` |
| Timestamp de pesaje | Normalizado a 12:00Z | Instante real del sample |
| Sueño multi-fuente | Suma ingenua de tramos | Merge de intervalos solapados |
| TDEE | Media de todo el histórico de la BD | Media de 90 días |
| "Sincronizado hace X" | `last_sync_at` del POST | Última lectura HealthKit ("Actualizado…") |
| Tema | Toggle binario light/dark (localStorage) | Sistema/Claro/Oscuro + botón sol/luna |
| Toasts sonner | top-center | Feedback inline + haptics |
| API keys | Env vars del servidor | Ajustes → Keychain |
| Tablas activity/weight | Postgres | No existen (HealthKit on-demand) |
| Confirmación de borrado | `confirm()` del navegador | `confirmationDialog` + swipe actions |
| Componentes huérfanos (card grande de balance semanal con split Entre semana/Finde; bar chart de calorías 7d) | Código muerto sin renderizar | **No se implementan** |

Lo que NO cambia: todas las fórmulas y constantes (§6), el orden visual de cada pantalla, los
textos de UI en español (verbatim), la paleta y la identidad visual, los prompts de IA, la
semántica de agregación de métricas y los redondeos.

---

## 17. Plan de implementación por fases

1. **Fase 1 — Fundamentos**: proyecto Xcode, design system (colores/fuentes/componentes),
   modelos SwiftData, dominio puro (§6) **con sus unit tests en verde**.
2. **Fase 2 — HealthKit**: `HealthKitService` + `HealthMetricsStore` + permisos/onboarding;
   verificar agregados diarios contra la app Salud.
3. **Fase 3 — Hoy**: pantalla completa (§9) con ring, balance, composición, macros, actividad,
   comidas (lista con editar/repetir/borrar).
4. **Fase 4 — Comidas**: registro manual/guardados/suplementos + gestión (§10.5) — todo lo que
   no depende de red.
5. **Fase 5 — IA**: Keychain + Ajustes de keys, Gemini + USDA, análisis por texto y foto (§10.2–10.4).
6. **Fase 6 — Coach y Contexto**: chat completo (§11) con propuesta de contexto.
7. **Fase 7 — Ajustes**: pantalla completa (§12) con sheet de objetivo, recomendaciones y gráfica TDEE.
8. **Fase 8 — Pulido**: background delivery, refresco de goals (7 días), Face ID, haptics,
   Reduce Motion, rendimiento (§15), revisión de todos los criterios de aceptación.

Cada fase debe compilar y ser usable. Empieza cada pantalla por su estructura + estados
vacíos/placeholder, luego los datos reales.
