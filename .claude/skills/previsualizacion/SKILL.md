---
name: previsualizacion
description: Mockup en HTML fiel a TrackApp (colores, tipografía, espaciados, componentes; antes y después, claro y oscuro, tamaño iPhone) para que el usuario vea y pula una feature con interfaz ANTES de escribir código. Úsalo siempre al planificar una pantalla nueva o un cambio de UI, aunque no lo pida, y cuando diga "previsualiza", "enséñame cómo quedaría" o "/previsualizacion".
---

# Previsualización de UI

Antes de programar una pantalla nueva o un cambio visual, el usuario ve un mockup fiel, pide ajustes y lo aprueba. Solo entonces se programa, con el mockup aprobado como especificación.

No hace falta para cambios sin efecto visible (lógica, sincronización, modelos) ni para retoques de una línea que él ya ha descrito con exactitud (un texto, un color concreto).

## 1. Preparar

1. Lee el código SwiftUI de las pantallas afectadas (`TrackApp-IOS/`, `Features/<Área>/`) y lo que usen de `DesignSystem/`. Copia medidas, fuentes y colores del código, no de memoria.
2. Copia la plantilla a la carpeta de previsualizaciones:
   ```bash
   mkdir -p previews && cp .claude/skills/previsualizacion/base.html previews/$(date +%F)-<feature>.html
   ```
3. Cambia el título y las notas de la página (qué cambia y por qué, en dos o tres frases).

## 2. Montar el antes y el después

- `<template id="antes">`: la pantalla como está hoy, fiel al código. Si la pantalla es nueva, deja `antes` vacío y solo se pintará el después.
- `<template id="despues">`: la propuesta. Marca con `class="new"` lo que cambia: sale con un contorno discontinuo.
- El script pinta cada plantilla en claro y en oscuro, en un iPhone de 402 × 874 pt, con la barra de estado, la barra de pestañas y el botón del coach. En `#config` elige la pestaña activa (`data-tab`) y oculta la barra (`data-tabbar="none"`) o el coach (`data-coach="hide"`) en hojas y pantallas de detalle.
- Usa las clases de la plantilla: `card`, `section-header`, `pill`, `progress`, `dashed-box`, `btn-primary`, `btn-secondary`, `chip`, `circle-btn`, `avatar`, `icon-box`, `tile` (`done`, `dimmed`, `action`), `row2`, las de Alimentación (`today-header`, `week`, `energy-card`, `ring` con `data-ring="0.45"`, `macros`) y las de Sueño (`sleep-week`, `score-card` con `score-ring` y `data-score="43/50,23/30,16/20"`, `parts`, `card-head`, `hypno` con `data-hypno="core 20,deep 25,…"`, `stages`, `metrics`, `factor`, `pattern`, `trend` con `data-trend="402,431,…"`, `stats3`, `note`). Colores por variable: `var(--brand)`, `var(--protein)`, fases `var(--awake)`, `var(--rem)`, `var(--core)`, `var(--deep)`… Para teñir un componente: `style="--c: var(--protein)"`.
- Un componente nuevo que vaya a repetirse (o uno existente de la app que la plantilla aún no tenga) se añade a `base.html`, no solo al mockup.
- Datos inventados y verosímiles. Nunca los datos reales de `~/TrackAppData`: el repo es público.

### Iconos

La web no tiene SF Symbols. La plantilla usa Phosphor (catálogo en phosphoricons.com), que es lo más parecido: `<i class="ph-fill ph-…">` para los SF Symbols `.fill` y `<i class="ph-bold ph-…">` para los de trazo. Equivalencias habituales:

| SF Symbol | Phosphor |
|---|---|
| `fork.knife` | `ph-fill ph-fork-knife` |
| `dumbbell.fill` | `ph-fill ph-barbell` |
| `face.smiling` | `ph-bold ph-smiley` |
| `gearshape.fill` | `ph-fill ph-gear-six` |
| `pills.fill` | `ph-fill ph-pill` |
| `message.fill` | `ph-fill ph-chat-circle` |
| `checkmark.circle.fill` / `circle` | `ph-fill ph-check-circle` / `ph-bold ph-circle` |
| `chevron.right` / `.left` / `.down` | `ph-bold ph-caret-right` / `ph-caret-left` / `ph-caret-down` |
| `plus` / `xmark` | `ph-bold ph-plus` / `ph-bold ph-x` |
| `flame.fill` | `ph-fill ph-flame` |
| `drop.fill` | `ph-fill ph-drop` |
| `moon.fill` / `sun.max.fill` | `ph-fill ph-moon` / `ph-fill ph-sun` |
| `heart.fill` | `ph-fill ph-heart` |
| `figure.walk` | `ph-bold ph-person-simple-walk` |
| `bed.double.fill` | `ph-fill ph-bed` |
| `scalemass.fill` | `ph-fill ph-scales` |
| `camera.fill` | `ph-fill ph-camera` |
| `sparkles` | `ph-fill ph-sparkle` |
| `exclamationmark.triangle.fill` | `ph-fill ph-warning` |

El tamaño del icono es el `font-size` (igual que `.font(.body(n))` en SwiftUI). En el código final se usa el SF Symbol real; dilo en las notas si la aproximación se aleja mucho.

### Fidelidad

- Alto de línea: SwiftUI usa unas 1,2 veces el tamaño de la fuente. Si una pieza sale más baja o más alta que en la app, fija `line-height`.
- `.lineLimit(1).minimumScaleFactor(x)`: pon `data-min-scale="x"` al texto (los títulos de `.tile` ya lo hacen con 0,65) y la plantilla lo encoge hasta que cabe.
- Un `Circle().stroke(lineWidth:)` sobresale la mitad del trazo fuera de su marco: tenlo en cuenta al copiar diámetros.
- Si dudas de una pieza, compárala con una captura del simulador de la pantalla actual: mockup y captura a 402 × 874 pt, uno encima del otro al 50 %.

## 3. Comprobar y enseñar

1. Renderízalo y míralo tú antes de enseñarlo. Chrome sin ventana, con un perfil temporal para no tocar el Chrome del usuario; los iconos se cargan de unpkg, así que hace falta red:
   ```bash
   "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --headless=new --user-data-dir=<scratchpad>/chrome-profile \
     --hide-scrollbars --force-device-scale-factor=2 --window-size=1800,1040 --virtual-time-budget=4000 \
     --screenshot=<scratchpad>/preview.png "file://$PWD/previews/<archivo>.html"
   ```
   Para dos teléfonos basta `--window-size=920,1040`; para cuatro, `1800,1040`. Compara con el código: tamaños, márgenes, colores y textos. La fuente redondeada de los números grandes solo sale en Safari; en Chrome se ve la normal.
2. Envíaselo al usuario con `SendUserFile` (`display: "render"`), el HTML y, si ayuda, el PNG. Así también lo ve en el iPhone.
3. Resume en dos o tres líneas qué cambia y qué decisiones quedan abiertas.

## 4. Iterar y aprobar

- Cada ajuste que pida se hace sobre el mismo HTML y se vuelve a enseñar. No empieces a programar hasta que diga que lo aprueba.
- Al aprobarlo, el mockup es la especificación: programa lo que se ve, con los mismos textos, orden y medidas. Si al programar algo no encaja, avisa antes de desviarte.
- El HTML aprobado se queda en `previews/` y entra en el mismo commit que la feature.

## 5. Mantener la plantilla

Cuando cambie `DesignSystem/` (colores, radios, fuentes, componentes) o una pieza de la app que esté en la plantilla, actualiza `base.html` en el mismo cambio. Los valores llevan comentario con su origen en Swift para encontrarlos.
