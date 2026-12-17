# TrackApp

A personal health tracker for iPhone and Apple Watch, built in SwiftUI with an LLM in the loop.
It logs meals (by text, photo or barcode), training, supplements, skin routine, lab results and
sleep, reads Apple Health directly, and syncs both ways with your own Supabase project, so
Claude (or any LLM with database access) can read and write the same data you see on the phone.

It is built for one person: you. Nothing is shared, there is no backend of mine, and your
health data never goes into this repository.

The app's interface is in Spanish.

## Screenshots

Sample data from the simulator, not real health data.

| Food | Training | Sleep | Skin |
|---|---|---|---|
| ![Food: today's energy ring, macros and meals](docs/screenshots/food.png) | ![Training: saved routines](docs/screenshots/training.png) | ![Sleep: nightly score and stages](docs/screenshots/sleep.png) | ![Skin: morning and evening routine](docs/screenshots/skin.png) |

## What it does

- **Today**: energy ring (food vs a goal adjusted to the day's activity), macros, meals,
  supplements to tick, activity and sleep.
- **Food**: log by text or photo (Gemini or Claude estimate the breakdown, USDA and
  Open Food Facts give the numbers), saved foods, recipes by time of day with an AI dish photo,
  automatic dairy detection.
- **Training**: exercise bank (`Resources/ExerciseBank.json`), guided routines with supersets,
  progression and deloads, 1RM–6RM tables, and an Apple Watch app to run saved routines.
- **Sleep**: nightly score from Health sleep stages, readiness, and what you did before bed
  (dinner, dairy, caffeine, supplements, training).
- **Skin, supplements and labs**: routine with an alternating schedule, adherence, lab panels with
  derived indices (TyG, TG/HDL, VAI, waist-to-height).
- **Coach**: per-area AI coaches that see your real data, with safety rules.
- **Two-way sync** with Supabase, a 30-day trash for deleted rows, and a daily JSON export.

## Stack

- Swift, SwiftUI, SwiftData, HealthKit, WatchKit. Xcode 16+ (synchronised folders).
- [supabase-swift](https://github.com/supabase/supabase-swift) for sync, Postgres with RLS.
- Gemini, Claude and USDA FoodData Central APIs, keys stored in the Keychain (entered in the app).
- Pure domain logic in `TrackApp-IOS/Domain/`, tested with fast `swiftc` regression scripts.

## Requirements

- A Mac with Xcode (the project targets iOS 27 and watchOS; use the current Xcode).
- An iPhone, and optionally an Apple Watch paired with it.
- An Apple ID. A free one works, but the app expires every 7 days and has to be re-signed
  (see [Weekly renewal](#weekly-renewal-free-apple-id)). A paid developer account lasts a year.
- Optional: a Supabase project (free tier is enough) and API keys for Gemini, Claude or USDA.

## Install on your iPhone

1. Clone and open the project:
   ```bash
   git clone https://github.com/cristiand395/trackapp-ios.git
   cd trackapp-ios
   open TrackApp-IOS.xcodeproj
   ```
2. In Xcode, for the **TrackApp-IOS** and **TrackAppWatch** targets, open *Signing & Capabilities*:
   pick your team (your Apple ID) and change the bundle identifier to one of yours, for example
   `com.yourname.trackapp` and `com.yourname.trackapp.watchkitapp`.
3. On the iPhone, turn on Developer Mode (Settings › Privacy & Security) and connect it to the
   Mac once by cable. After that, Wi-Fi is enough.
4. Find your iPhone's identifier and install:
   ```bash
   xcrun devicectl list devices            # copy the Identifier of your iPhone
   export TRACKAPP_DEVICE=<iphone-identifier>
   export TRACKAPP_BUNDLE=com.yourname.trackapp
   ./reinstall.sh
   ```
   `reinstall.sh` backs up the app's data to the Mac, runs every regression test, checks the
   SwiftData migration against your last backup (skipped until you have one), builds in Release,
   installs, opens the app and installs the Watch app. If a test fails, nothing is installed.
5. The first time, trust your developer certificate on the iPhone
   (Settings › General › VPN & Device Management) and grant Health access when the app asks.

You can also just press Run in Xcode. The script exists so the weekly renewal can run unattended.

### Environment variables

| Variable | Used by | Meaning |
| --- | --- | --- |
| `TRACKAPP_DEVICE` | `reinstall.sh`, `tools/pull-data.sh` | iPhone identifier from `xcrun devicectl list devices`. Required. |
| `TRACKAPP_TEAM` | `reinstall.sh`, `tools/install-watch.sh` | Your signing team ID (the `OU` of your Apple Development certificate). Needed unless you set a team in Xcode. |
| `TRACKAPP_BUNDLE` | `reinstall.sh`, `tools/*.sh` | Your bundle identifier. |
| `TRACKAPP_DATA` | `tools/pull-data.sh`, `tools/verify-migration.sh` | Where backups go. Default `~/TrackAppData`. |
| `TRACKAPP_SIM` | `tools/verify-migration.sh` | Simulator to test migrations on (`xcrun simctl list devices`). |

## Weekly renewal (free Apple ID)

With a free Apple ID the provisioning profile lasts 7 days. `resign-auto.sh` wraps
`reinstall.sh`, writes to `resign.log` and shows a macOS notification with the result.
Run it from launchd once a week:

1. Copy the template and fill in your path, iPhone identifier and bundle identifier:
   ```bash
   cp tools/launchd/com.example.trackapp.reinstall.plist ~/Library/LaunchAgents/
   open -e ~/Library/LaunchAgents/com.example.trackapp.reinstall.plist
   ```
2. Load it:
   ```bash
   launchctl load ~/Library/LaunchAgents/com.example.trackapp.reinstall.plist
   launchctl start com.example.trackapp.reinstall   # optional: run it now to test
   ```

The Mac has to be awake and the iPhone unlocked and on the same network at that time. If you
want a nudge instead, create a weekly personal automation in the Shortcuts app (iPhone or Mac)
that shows "Re-sign TrackApp" the day before, or one on the Mac that runs
`/PATH/TO/TrackApp-IOS/resign-auto.sh` with a *Run Shell Script* action.

### Tip: updating the Apple Watch too

Xcode copies the Watch app over a live connection, and the watch drops it when the screen
goes to sleep, so the install fails if the watch is asleep. Before running `reinstall.sh`
(or `tools/install-watch.sh`), unlock the watch, keep it near the Mac and **turn on the
flashlight** from Control Center: while it is on, the screen stays awake. Turn it off when
the script prints "✓ Reloj listo." If the watch still missed an update, the iPhone shows
"El reloj no está al día" in Training until the watch has the same build.

## Fill it with your data

The app starts with generic examples you edit or delete in the app:

- **Foods and recipes**: `Services/FoodSeeder.swift` (supermarket products with label values and
  two recipes). Add your own from the app by text, photo or barcode, and save them.
- **Skin routine and tips**: `Models/SkinModels.swift` (`SkinRoutineStep.seed()`, `SkinTip.seed()`).
- **Supplements**: `Models/SupplementModels.swift` (`Supplement.seed()`).
- **Home equipment and meal times**: `Domain/GymPlaces.swift`, `Domain/RecipePlan.swift`.
- **Lab results**: put your reports in `TrackApp-IOS/Resources/LabSeed.json` (format in
  `Services/LabSeeder.swift`). The file is git-ignored and loaded once.
- **Body data** comes from Apple Health: weight, waist, steps, energy, sleep, heart rate, HRV and
  blood pressure.

Seeds run once per install: after that, the app's data is yours and the seed code is not used.

### Export and backups

- In the app, *Ajustes › Copia de datos* exports everything to `export.json` (also automatically
  when the app goes to the background), optionally to an iCloud Drive folder.
- `tools/pull-data.sh` copies the app's container (SwiftData store + export) from the iPhone to
  `~/TrackAppData/snapshots/<date>/`, keeping 90 days and the first of each month.
- `tools/replay-goal.sh` replays the goal engine week by week on your real export.

## Connect your own Supabase

Sync is optional: without `Supabase.json` the app works fully offline.

1. Create a project at [supabase.com](https://supabase.com).
2. In the SQL editor, run [`supabase/schema.sql`](supabase/schema.sql). It creates the tables,
   views, the `log_meal` function, the 30-day trash, the private `recipe-photos` bucket and
   row level security so only your user can read or write.
3. In *Authentication › Users*, create your user (email and password) and allow it:
   ```sql
   insert into public.app_owner (uid) values ('<your auth user id>');
   ```
4. Copy the config and fill in your project URL and **publishable** key
   (*Project Settings › API Keys*). Never put the service role key in the app.
   ```bash
   cp Supabase.example.json TrackApp-IOS/Resources/Supabase.json
   ```
   `Supabase.json` is git-ignored.
5. Rebuild, then sign in from *Ajustes › Supabase* in the app.

How sync works: the app uploads its changes and pulls rows written by anyone without a user
session (an LLM through the service role), marked `origin = 'claude'`. Deletions made outside the
app are queued in `deleted_rows` and applied on the phone. Every deleted row stays 30 days in
`trash`; restore it with `select public.restore_deleted(<id>)`.

The views assume the `Europe/Madrid` time zone for day boundaries: change it in `schema.sql`
before running it if you live elsewhere.

## Use it with Claude or any LLM

Because your data lives in Postgres, any LLM that can run SQL becomes a coach with your real
history, and anything it writes shows up on the phone after the next sync.

**Claude (claude.ai, Claude Desktop or Claude Code)**: connect the official
[Supabase MCP server](https://supabase.com/docs/guides/getting-started/mcp) and select your
project. Other clients work the same way: any MCP client with the Supabase server, or a SQL client
using a server-side connection.

Useful entry points:

- `daily_summary`, `daily_energy_goal`: one day per row with calories, protein, weight, steps,
  sleep and the activity-adjusted goal.
- `workout_overview`, `exercise_best_sets`: sessions, volume and estimated 1RM per exercise.
- `supplement_adherence`, `skin_weekly`, `lab_latest`, `sleep_with_context`.
- `log_meal(description, items, logged_at, source, dairy)`: log a meal in the exact format
  the app expects.

Example prompts:

- "Log lunch: 150 g grilled chicken, 200 g rice, a green salad. Use `log_meal`."
- "How did my protein and weight trend over the last 4 weeks against my goal?"
- "Which exercises stalled this month? Suggest the next session's weights."
- "Do nights with a late dinner or dairy score worse? Use `sleep_with_context`."
- "I deleted the wrong workout: restore it from `trash`."

Inside the app, the Coach uses your own Claude or Gemini key (entered in *Ajustes › API keys*).

## Working on it with Claude Code

The repository is set up for [Claude Code](https://claude.com/claude-code):

- `CLAUDE.md`: build commands, folder map, conventions, the Supabase rules and how to query
  your real data read-only.
- `.claude/hooks/`: block writing health data into the repo (`guard.sh`, shared with the git
  `pre-commit` hook), run `check.sh` before every push and after each turn with Swift changes,
  pull the latest commits at session start and remind you of unpushed commits.
- `.claude/agents/`: an `auditor` that reviews the code without the author's context, and a
  `verificador` that runs the checks and reports only failures.
- `.claude/skills/`: `verificar` (build, every `verify-*.sh` and lint in one command),
  `previsualizacion` (an HTML mockup faithful to the app, approved before coding a screen) and
  `auditoria` (the full audit procedure).

Turn on the git hook once per clone:

```bash
git config core.hooksPath .githooks
```

## Tests

Each `verify-*.sh` compiles the code it tests from `Domain/` with `swiftc` together with its
`Tests/*Regression.swift` and runs it in seconds, with synthetic data and no simulator:

```bash
for s in verify-*.sh; do ./$s || { echo "FAILS: $s"; break; }; done
```

`.claude/skills/verificar/check.sh` adds the simulator build and the lint.

## Privacy

Health data stays on your iPhone, your Mac (`~/TrackAppData`) and your own Supabase project.
`.gitignore`, the pre-commit hook and the Claude Code hooks keep `export.json`, SwiftData stores,
`LabSeed.json`, `Supabase.json` and photos out of git.

This is a personal project, not a medical device. The coaches support, never replace, a
professional's advice.

## License

[MIT](LICENSE)
