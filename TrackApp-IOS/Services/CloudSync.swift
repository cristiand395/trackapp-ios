//
//  CloudSync.swift
//  TrackApp-IOS
//
//  Copia de los datos de salud en Supabase (proyecto «salud»), para consultarlos
//  desde cualquier chat. Cada fila se sube con upsert por su UUID: nunca duplica.
//  Solo se envía lo que cambió desde la última vez (huella SHA-256 por fila) y se
//  borra allí lo que se borró aquí. La URL y la clave publicable van en
//  Resources/Supabase.json, fuera de git; la clave de servicio no entra nunca en
//  la app. Solo el usuario de Auth que esté en `app_owner` puede escribir (RLS).
//

import Foundation
import SwiftData
import CryptoKit
import BackgroundTasks
import HealthKit
import UIKit
import Supabase

@MainActor @Observable
final class CloudSync {
    static let shared = CloudSync()
    /// Debe coincidir con BGTaskSchedulerPermittedIdentifiers (TrackApp-IOS-Info.plist).
    static let refreshTaskID = "dev.cristiandavila.track.cloudsync"

    typealias Row = [String: AnyJSON]

    let client: SupabaseClient?
    private(set) var email: String?
    private(set) var isSyncing = false
    private(set) var lastSyncAt: Date?
    /// Error de la última sincronización (nil si fue bien).
    private(set) var lastError: String?

    /// Grupo de filas → (id → huella) de lo último que se subió.
    @ObservationIgnored private var sent: [String: [String: String]] = [:]

    private struct Config: Decodable { let url: URL; let publishableKey: String }
    private enum Keys {
        static let lastAt = "cloudSync.lastAt"
        static let medsAsked = "cloudSync.medicationsAsked"
    }
    private static let stateURL = URL.applicationSupportDirectory.appending(path: "cloud-sync-state.json")

    private init() {
        if let url = Bundle.main.url(forResource: "Supabase", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let config = try? JSONDecoder().decode(Config.self, from: data) {
            client = SupabaseClient(supabaseURL: config.url, supabaseKey: config.publishableKey,
                                    options: .init(auth: .init(emitLocalSessionAsInitialSession: true)))
        } else {
            client = nil
        }
        email = client?.auth.currentUser?.email
        lastSyncAt = UserDefaults.standard.object(forKey: Keys.lastAt) as? Date
        if let data = try? Data(contentsOf: Self.stateURL) {
            sent = (try? JSONDecoder().decode([String: [String: String]].self, from: data)) ?? [:]
        }
    }

    var isConfigured: Bool { client != nil }
    var isSignedIn: Bool { email != nil }

    // MARK: - Sesión

    /// Crea el usuario. Supabase manda un correo de confirmación: hasta pulsar el
    /// enlace (o confirmarlo desde el panel) no deja entrar.
    func signUp(email: String, password: String) async throws {
        guard let client else { return }
        _ = try await client.auth.signUp(email: email, password: password)
    }

    func signIn(email: String, password: String, context: ModelContext) async throws {
        guard let client else { return }
        let session = try await client.auth.signIn(email: email, password: password)
        self.email = session.user.email
        // Primera vez: elegir qué medicamentos de Salud se pueden leer.
        if !UserDefaults.standard.bool(forKey: Keys.medsAsked) {
            UserDefaults.standard.set(true, forKey: Keys.medsAsked)
            try? await HealthKitService.shared.requestMedicationAuthorization()
        }
        await sync(context: context)
    }

    func signOut() async {
        try? await client?.auth.signOut()
        email = nil
    }

    // MARK: - Sincronización

    /// Sube lo que cambió. `full` lo reenvía todo: repara lo que se haya tocado a
    /// mano en Supabase. Sin sesión o sin Supabase.json no hace nada.
    func sync(context: ModelContext, full: Bool = false) async {
        guard let client, client.auth.currentUser != nil, !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }
        if full { sent = [:] }
        var problems: [String] = []
        do {
            try await pullFoodLogs(context)
        } catch {
            problems.append("Traer comidas: \(error.localizedDescription)")
        }
        do {
            try await pullSavedFoods(context)
        } catch {
            problems.append("Traer guardados: \(error.localizedDescription)")
        }
        do {
            problems += try await pushSwiftData(context)
        } catch {
            problems.append("TrackApp: \(error.localizedDescription)")
        }
        // Con el iPhone bloqueado Salud no se puede leer: queda para la próxima.
        if UIApplication.shared.isProtectedDataAvailable {
            problems += await pushHealth()
        }
        saveState()
        lastError = problems.isEmpty ? nil : problems.joined(separator: "\n")
        lastSyncAt = .now
        UserDefaults.standard.set(lastSyncAt, forKey: Keys.lastAt)
    }

    /// Solo trae lo que Claude escribió (comidas y guardados), sin subir nada ni
    /// leer Salud: es rápido y sirve para el pull-to-refresh y el refresco
    /// periódico. No espera a una `sync` en curso (que puede tardar con Salud).
    func pullFromClaude(context: ModelContext) async {
        guard client?.auth.currentUser != nil, !isPulling else { return }
        isPulling = true
        defer { isPulling = false }
        do {
            try await pullFoodLogs(context)
            try await pullSavedFoods(context)
        } catch {
            lastError = "Traer de Supabase: \(error.localizedDescription)"
        }
    }
    private var isPulling = false

    /// Tarea de segundo plano (BGAppRefreshTask): sincroniza y deja la siguiente pedida.
    func backgroundRefresh(container: ModelContainer) async {
        scheduleBackgroundRefresh()
        await sync(context: container.mainContext)
    }

    /// iOS decide cuándo la lanza; esto solo marca que no antes de una hora.
    func scheduleBackgroundRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshTaskID)
        request.earliestBeginDate = .now.addingTimeInterval(3600)
        try? BGTaskScheduler.shared.submit(request)
    }

    /// Pide de nuevo qué medicamentos de Salud puede leer y sincroniza.
    func chooseMedications(context: ModelContext) async {
        try? await HealthKitService.shared.requestMedicationAuthorization()
        await sync(context: context)
    }

    // MARK: - Traer de Supabase

    /// Comidas que Claude escribió o borró en Supabase. Un trigger marca con
    /// `origin = 'claude'` lo que se escribe sin sesión de usuario, y apunta en
    /// `deleted_rows` lo que se borra igual. Se aplica aquí antes de subir; al
    /// subirse de nuevo desde la app, la fila pasa a `origin = 'app'` y no vuelve a bajar.
    private func pullFoodLogs(_ context: ModelContext) async throws {
        guard let client else { return }
        struct Remote: Decodable {
            let id: UUID, logged_at: Date, description: String, kcal: Int
            let protein_g: Double, carbs_g: Double, fat_g: Double, fiber_g: Double
            let source: String?, breakdown: [FoodBreakdownItem]?, created_at: Date
        }
        let remote: [Remote] = try await client.from("food_logs")
            .select("id,logged_at,description,kcal,protein_g,carbs_g,fat_g,fiber_g,source,breakdown,created_at")
            .eq("origin", value: "claude").execute().value
        for r in remote {
            let id = r.id
            let log: FoodLog
            if let existing = try context.fetch(FetchDescriptor<FoodLog>(predicate: #Predicate { $0.id == id })).first {
                log = existing
            } else {
                log = FoodLog(id: id, loggedAt: r.logged_at, foodDescription: r.description, kcal: r.kcal,
                              proteinG: r.protein_g, carbsG: r.carbs_g, fatG: r.fat_g, source: .manual,
                              createdAt: r.created_at)
                context.insert(log)
            }
            log.loggedAt = r.logged_at
            log.foodDescription = r.description
            log.kcal = r.kcal
            log.proteinG = r.protein_g
            log.carbsG = r.carbs_g
            log.fatG = r.fat_g
            log.fiberG = r.fiber_g
            log.sourceRaw = r.source ?? FoodSource.manual.rawValue
            log.breakdown = r.breakdown
            // Fuerza la subida aunque coincida con lo último enviado: así pasa a 'app'.
            if let key = Self.key(j(id)) { sent["food_logs"]?[key] = nil }
        }

        struct Gone: Decodable { let row_id: UUID }
        let gone: [Gone] = try await client.from("deleted_rows").select("row_id")
            .eq("table_name", value: "food_logs").execute().value
        for g in gone {
            let id = g.row_id
            for log in try context.fetch(FetchDescriptor<FoodLog>(predicate: #Predicate { $0.id == id })) {
                context.delete(log)
            }
        }
        try context.save()
        if !gone.isEmpty {
            try await client.from("deleted_rows").delete(returning: .minimal)
                .eq("table_name", value: "food_logs").in("row_id", values: gone.map(\.row_id.uuidString))
                .execute()
        }
    }

    /// Alimentos guardados que Claude escribió o borró en `saved_foods` (mismo
    /// mecanismo que las comidas). Se busca por id y, si no, por nombre (único en
    /// los dos lados): así un producto que Claude añade con un nombre ya guardado
    /// actualiza ese guardado en vez de chocar.
    private func pullSavedFoods(_ context: ModelContext) async throws {
        guard let client else { return }
        struct Remote: Decodable {
            let id: UUID, name: String, kind: String, kcal: Int
            let protein_g: Double, carbs_g: Double, fat_g: Double, fiber_g: Double
            let breakdown: [FoodBreakdownItem]?, portions: [FoodPortion]?
            let brand: String, store: String, product_url: String, image_url: String, ingredients: String
            let package_g: Int, max_per_day_g: Int, steps: String
            let is_staple: Bool, is_quick_action: Bool, created_at: Date
        }
        let remote: [Remote] = try await client.from("saved_foods").select()
            .eq("origin", value: "claude").execute().value
        for r in remote {
            let id = r.id, name = r.name
            let meal: SavedMeal
            if let existing = try context.fetch(FetchDescriptor<SavedMeal>(predicate: #Predicate { $0.id == id })).first
                ?? context.fetch(FetchDescriptor<SavedMeal>(predicate: #Predicate { $0.name == name })).first {
                meal = existing
            } else {
                meal = SavedMeal(id: id, name: name, kcal: r.kcal, proteinG: r.protein_g, carbsG: r.carbs_g,
                                 fatG: r.fat_g, createdAt: r.created_at)
                context.insert(meal)
            }
            meal.id = id
            meal.name = name
            meal.kindRaw = r.kind
            meal.kcal = r.kcal
            meal.proteinG = r.protein_g
            meal.carbsG = r.carbs_g
            meal.fatG = r.fat_g
            meal.fiberG = r.fiber_g
            meal.breakdown = r.breakdown
            meal.portions = r.portions
            meal.brand = r.brand
            meal.store = r.store
            meal.productURL = r.product_url
            meal.imageURL = r.image_url
            meal.ingredients = r.ingredients
            meal.packageG = r.package_g
            meal.maxPerDayG = r.max_per_day_g
            meal.steps = r.steps
            meal.isStaple = r.is_staple
            meal.isQuickAction = r.is_quick_action
            // Fuerza la subida: así la fila pasa a 'app' y no vuelve a bajar.
            if let key = Self.key(j(id)) { sent["saved_foods"]?[key] = nil }
        }

        struct Gone: Decodable { let row_id: UUID }
        let gone: [Gone] = try await client.from("deleted_rows").select("row_id")
            .eq("table_name", value: "saved_foods").execute().value
        for g in gone {
            let id = g.row_id
            for meal in try context.fetch(FetchDescriptor<SavedMeal>(predicate: #Predicate { $0.id == id })) {
                context.delete(meal)
            }
        }
        try context.save()
        if !gone.isEmpty {
            try await client.from("deleted_rows").delete(returning: .minimal)
                .eq("table_name", value: "saved_foods").in("row_id", values: gone.map(\.row_id.uuidString))
                .execute()
        }
    }

    // MARK: - SwiftData

    /// Cada tabla va por separado: si una falla (columna que falta en Supabase), las demás suben.
    /// Devuelve los errores para mostrarlos en Ajustes.
    private func pushSwiftData(_ context: ModelContext) async throws -> [String] {
        func all<T: PersistentModel>(_ type: T.Type) throws -> [T] { try context.fetch(FetchDescriptor<T>()) }
        var problems: [String] = []
        func send(_ table: String, _ rows: [Row], mirrorDeletes: Bool = true) async {
            do { try await push(table, rows, mirrorDeletes: mirrorDeletes) }
            catch { problems.append("\(table): \(error.localizedDescription)") }
        }

        let foods = try all(FoodLog.self)
        await send("food_logs", foods.map { f in [
            "id": j(f.id), "logged_at": j(f.loggedAt), "description": j(f.foodDescription),
            "kcal": j(f.kcal), "protein_g": j(f.proteinG), "carbs_g": j(f.carbsG), "fat_g": j(f.fatG),
            "fiber_g": j(f.fiberG), "source": j(f.sourceRaw), "breakdown": j(f.breakdown),
        ] })

        let saved = try all(SavedMeal.self)
        await send("saved_foods", saved.map { m in [
            "id": j(m.id), "name": j(m.name), "kind": j(m.kindRaw), "kcal": j(m.kcal),
            "protein_g": j(m.proteinG), "carbs_g": j(m.carbsG), "fat_g": j(m.fatG), "fiber_g": j(m.fiberG),
            "breakdown": j(m.breakdown), "portions": j(m.portions), "brand": j(m.brand), "store": j(m.store),
            "product_url": j(m.productURL), "image_url": j(m.imageURL), "ingredients": j(m.ingredients),
            "package_g": j(m.packageG), "max_per_day_g": j(m.maxPerDayG), "steps": j(m.steps),
            "is_staple": j(m.isStaple), "is_quick_action": j(m.isQuickAction), "times_used": j(m.timesUsed),
            "last_used_at": j(m.lastUsedAt), "created_at": j(m.createdAt),
        ] })

        let skinDays = try all(SkinDayLog.self)
        await send("skin_day_logs", skinDays.map { d in [
            "id": j(d.id), "day": j(d.day), "tone": j(d.tone), "oiliness": j(d.oiliness),
            "irritation": j(d.irritation), "active_lesions": j(d.activeLesions), "am_done": j(d.amDone),
            "pm_done": j(d.pmDone), "sunscreen_applied": j(d.sunscreenApplied),
            "sunscreen_reapplied": j(d.sunscreenReapplied), "applied": j(d.applied), "notes": j(d.notes),
        ] })

        let steps = try all(SkinRoutineStep.self)
        await send("skin_routine_steps", steps.map { s in [
            "id": j(s.id), "zone": j(s.zoneRaw), "time_of_day": j(s.timeRaw), "sort_order": j(s.order),
            "step_name": j(s.stepName), "product": j(s.product), "active_ingredient": j(s.activeIngredient),
            "cadence": j(s.cadenceRaw), "spot_only": j(s.spotOnly), "enabled": j(s.enabled),
            "note": j(s.note), "options": j(s.options),
        ] })

        let supplements = try all(Supplement.self)
        let intakes = try all(SupplementIntake.self)
        let supplementIDs = Set(supplements.map(\.id))
        // Si no se guardó cuándo se empezó, vale el día de la primera toma.
        let firstIntake = Dictionary(intakes.map { ($0.supplementID, $0.dayKey) }, uniquingKeysWith: min)
        await send("supplements", supplements.map { s in [
            "id": j(s.id), "name": j(s.name), "dose": j(s.dose), "time_of_day": j(s.timeRaw),
            "cadence": j(s.cadenceRaw), "purpose": j(s.purpose), "note": j(s.note), "active": j(s.active),
            "started_on": j(s.startedAt.map { DayKey.string($0) } ?? firstIntake[s.id]),
            "stopped_on": j(s.stoppedAt.map { DayKey.string($0) }), "sort_order": j(s.order),
        ] })
        // Las tomas de un suplemento borrado se quedan aquí (sin relación), pero allí
        // la clave foránea las rechazaría y tumbaría el lote entero.
        await send("supplement_intakes", intakes.filter { supplementIDs.contains($0.supplementID) }.map { i in [
            "id": j(i.id), "supplement_id": j(i.supplementID), "taken_at": j(i.takenAt), "day": j(i.dayKey),
        ] })

        let exercises = try all(GymExercise.self)
        let exerciseIDs = Set(exercises.map(\.id))
        await send("exercises", exercises.map { e in [
            "id": j(e.id), "name": j(e.name), "aliases": j(e.aliases), "kind": j(e.kindRaw),
            "equipment": j(e.equipmentRaw), "muscles": j(e.involvement), "is_compound": j(e.isCompound),
            "notes": j(e.notes),
        ] })

        let workouts = try all(Workout.self)
        await send("workouts", workouts.map { w in [
            "id": j(w.id), "started_at": j(w.date), "name": j(w.name), "kind": j(w.kindRaw),
            "duration_min": j(w.durationMin), "intensity": j(w.intensity), "areas": j(w.areas),
            "notes": j(w.notes), "healthkit_id": j(w.healthKitID?.uuidString), "active_kcal": j(w.activeKcal),
            "avg_hr": j(w.avgHeartRate), "max_hr": j(w.maxHeartRate),
        ] })
        let sets = workouts.flatMap { w in w.sets.map { (w.id, $0) } }
        await send("workout_sets", sets.map { workoutID, s in [
            "id": j(s.id), "workout_id": j(workoutID),
            "exercise_id": j(exerciseIDs.contains(s.exerciseID) ? s.exerciseID : nil),
            "exercise_name": j(s.exerciseName), "set_order": j(s.order), "weight_kg": j(s.weightKg),
            "reps": j(s.reps), "hold_seconds": j(s.holdSeconds), "rir": j(s.rir), "is_warmup": j(s.isWarmup),
            "tempo": j(Self.tempo(s)), "superset_group": j(s.supersetGroup), "rest_seconds": j(s.restSeconds),
        ] })

        let panels = try all(LabPanel.self)
        await send("lab_panels", panels.map { p in [
            "id": j(p.id), "taken_on": j(DayKey.string(p.date)), "source": j(p.source), "fasting": j(p.fasting),
            "weight_kg": j(p.weightKg), "height_cm": j(p.heightCm), "waist_cm": j(p.waistCm),
            "systolic": j(p.systolic), "diastolic": j(p.diastolic), "resting_hr": j(p.restingHR), "note": j(p.note),
        ] })
        await send("lab_results", panels.flatMap { p in p.results.map { r in
            let marker = LabCatalog.marker(r.markerID)
            return [
                "id": j(Self.stableID("lab-\(p.id.uuidString)-\(r.markerID)")), "panel_id": j(p.id),
                "marker": j(r.markerID), "value": j(r.value), "unit": j(marker?.unit),
                "ref_low": j(r.refLow ?? marker?.refLow), "ref_high": j(r.refHigh ?? marker?.refHigh),
            ]
        } })

        // Perfil: una sola fila (id 1). Lo que esté vacío aquí no pisa lo de allí.
        if let profile = try all(UserProfile.self).first {
            let row: Row = [
                "id": 1, "height_cm": j(profile.heightCm), "goal_kcal": j(profile.goalKcal),
                "goal_protein_g": j(profile.goalProteinG), "goal_body_fat_pct": j(profile.goalBodyFatPct),
                "goal_weight_kg": j(profile.goalWeightKg), "goal_date": j(profile.goalDate.map { DayKey.string($0) }),
                "updated_at": j(profile.goalsUpdatedAt ?? profile.createdAt),
            ]
            await send("profile", [row.filter { $0.value != .null }], mirrorDeletes: false)
        }
        return problems
    }

    private static func tempo(_ s: WorkoutSetEntry) -> String? {
        let parts = [s.tempoEccentric, s.tempoPauseBottom, s.tempoConcentric, s.tempoPauseTop]
        guard parts.contains(where: { $0 != nil }) else { return nil }
        return parts.map { String($0 ?? 0) }.joined(separator: "-")
    }

    // MARK: - Salud

    /// Cada grupo va por separado: si uno falla (sin permiso), los demás suben.
    /// Devuelve los errores para mostrarlos en Ajustes.
    private func pushHealth() async -> [String] {
        let hk = HealthKitService.shared
        var problems: [String] = []
        func attempt(_ label: String, _ work: () async throws -> Void) async {
            do { try await work() } catch { problems.append("\(label): \(error.localizedDescription)") }
        }
        // Mediciones sueltas: una fila por muestra, con su UUID de Salud.
        func quantity(_ label: String, _ metric: String, _ type: HKQuantityTypeIdentifier,
                      _ unit: HKUnit, _ unitName: String, scale: Double = 1) async {
            await attempt(label) {
                let raw = try await hk.fetchAllSamples(type, unit: unit)
                let rows: [Row] = raw.map { s in [
                    "id": j(s.id), "metric": j(metric), "value": j(s.value * scale), "unit": j(unitName),
                    "start_at": j(s.start), "end_at": j(s.end), "source": "healthkit", "healthkit_uuid": j(s.id.uuidString),
                ] }
                try await push("health:\(metric)", "health_samples", rows)
            }
        }
        await quantity("Peso", "weight", .bodyMass, .gramUnit(with: .kilo), "kg")
        await quantity("Grasa", "body_fat", .bodyFatPercentage, .percent(), "%", scale: 100)
        await quantity("Cintura", "waist", .waistCircumference, .meterUnit(with: .centi), "cm")
        await quantity("Pulso en reposo", "resting_hr", .restingHeartRate, .count().unitDivided(by: .minute()), "bpm")
        await quantity("VFC", "hrv_sdnn", .heartRateVariabilitySDNN, .secondUnit(with: .milli), "ms")
        await attempt("Tensión") {
            // Una lectura de Salud son dos filas: sistólica y diastólica.
            let readings = try await hk.fetchBloodPressure(daysBack: 36_500)
            let rows: [Row] = readings.flatMap { r in
                [("bp_systolic", r.systolic), ("bp_diastolic", r.diastolic)].map { metric, value -> Row in [
                    "id": j(Self.stableID("\(metric)-\(r.id.uuidString)")), "metric": j(metric), "value": j(value),
                    "unit": "mmHg", "start_at": j(r.date), "end_at": j(r.date), "source": "healthkit",
                    "healthkit_uuid": j("\(r.id.uuidString)-\(metric)"),
                ] }
            }
            try await push("health:bp", "health_samples", rows)
        }

        // Pasos y sueño son totales por día (Salud junta iPhone y reloj sin contar
        // dos veces). La primera vez, todo el histórico; después, el último mes.
        await attempt("Pasos") {
            let days = sent["health:steps"] == nil ? 3650 : 31
            let rows = try await hk.fetchDailySteps(daysBack: days).filter { $0.value > 0 }.map { day, steps -> Row in
                dailyRow("steps", day: day, value: Double(steps), unit: "count")
            }
            try await push("health:steps", "health_samples", rows, mirrorDeletes: false)
        }
        await attempt("Sueño") {
            let days = sent["health:sleep"] == nil ? 3650 : 31
            let rows = try await hk.fetchSleepMinutes(daysBack: days).map { day, sleep -> Row in
                dailyRow("sleep_minutes", day: day, value: Double(sleep.minutes), unit: "min")
            }
            try await push("health:sleep", "health_samples", rows, mirrorDeletes: false)
        }

        await attempt("Medicación") { try await pushMedications() }
        return problems
    }

    /// Fila de un total diario: va de las 00:00 a las 24:00 locales de ese día.
    private func dailyRow(_ metric: String, day: String, value: Double, unit: String) -> Row {
        let start = DayKey.date(day) ?? .now
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start) ?? start
        return [
            "id": j(Self.stableID("\(metric)-\(day)")), "metric": j(metric), "value": j(value), "unit": j(unit),
            "start_at": j(start), "end_at": j(end), "source": "healthkit", "healthkit_uuid": j("\(metric)-\(day)"),
        ]
    }

    /// Enlaza cada medicamento de Salud con su fila de `medications` (por
    /// `healthkit_id`, o por nombre la primera vez, como la cabergolina que ya
    /// estaba) y sube sus dosis.
    private func pushMedications() async throws {
        guard let client else { return }
        let (meds, doses) = try await HealthKitService.shared.fetchMedications()
        guard !meds.isEmpty else { return }

        struct Remote: Decodable { let id: UUID; let name: String; let active_ingredient: String?; let healthkit_id: String? }
        let remote: [Remote] = try await client.from("medications")
            .select("id,name,active_ingredient,healthkit_id").execute().value
        var medicationID: [String: String] = [:]
        for med in meds {
            let names = [med.key, med.name].map { $0.lowercased() }
            // "Dostinex 0,5 mg" contiene "dostinex"; "cabergoline" empieza como "cabergolina".
            func sameDrug(_ r: Remote) -> Bool {
                let terms = [r.name.lowercased()] + [r.active_ingredient.map { String($0.lowercased().prefix(6)) }].compactMap { $0 }
                return names.contains { n in terms.contains { !$0.isEmpty && n.contains($0) } }
            }
            if let row = remote.first(where: { $0.healthkit_id == med.key })
                ?? remote.first(where: { $0.healthkit_id == nil && sameDrug($0) }) {
                if row.healthkit_id == nil {
                    try await client.from("medications").update(["healthkit_id": med.key]).eq("id", value: row.id.uuidString).execute()
                }
                medicationID[med.key] = row.id.uuidString
            } else {
                let id = Self.stableID("medication-\(med.key)")
                try await client.from("medications")
                    .upsert(["id": .string(id), "name": .string(med.name), "healthkit_id": .string(med.key)] as Row,
                            returning: .minimal)
                    .execute()
                medicationID[med.key] = id
            }
        }
        let rows: [Row] = doses.compactMap { d in
            guard let medID = medicationID[d.key] else { return nil }
            return [
                "id": j(d.id), "medication_id": j(medID), "taken_at": j(d.date), "amount": j(d.amount),
                "unit": j(d.unit), "status": j(d.taken ? "taken" : "skipped"), "source": "healthkit",
                "healthkit_uuid": j(d.id.uuidString),
            ]
        }
        try await push("medication_doses", rows)
    }

    // MARK: - Envío

    private func push(_ table: String, _ rows: [Row], mirrorDeletes: Bool = true) async throws {
        try await push(table, table, rows, mirrorDeletes: mirrorDeletes)
    }

    /// Upsert de las filas nuevas o cambiadas y borrado de las que ya no están.
    /// `group` separa lo que comparte tabla (cada métrica de `health_samples`).
    private func push(_ group: String, _ table: String, _ rows: [Row], mirrorDeletes: Bool = true) async throws {
        guard let client else { return }
        let old = sent[group] ?? [:]
        var now: [String: String] = [:]
        var changed: [Row] = []
        for row in rows {
            guard let id = Self.key(row["id"]) else { continue }
            let hash = Self.fingerprint(row)
            now[id] = hash
            if old[id] != hash { changed.append(row) }
        }
        for batch in changed.chunked(500) {
            try await client.from(table).upsert(batch, returning: .minimal).execute()
        }
        var gone = old.keys.filter { now[$0] == nil }
        // Si desaparece de golpe mucho (almacén apartado tras una migración fallida,
        // permiso de Salud retirado), no se borra nada allí: es más probable un
        // fallo que un borrado de verdad. Se quedan apuntados por si vuelven.
        if !mirrorDeletes || rows.isEmpty || gone.count > max(10, old.count / 4) {
            for id in gone { now[id] = old[id] }
            gone = []
        }
        for batch in gone.chunked(100) {
            try await client.from(table).delete(returning: .minimal).in("id", values: batch).execute()
        }
        sent[group] = now
    }

    private func saveState() {
        guard let data = try? JSONEncoder().encode(sent) else { return }
        try? data.write(to: Self.stateURL, options: .atomic)
    }

    // MARK: - Utilidades

    private static let fingerprintEncoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return encoder
    }()

    static func fingerprint(_ row: Row) -> String {
        let data = (try? fingerprintEncoder.encode(row)) ?? Data()
        return SHA256.hash(data: data).prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    /// UUID estable para filas que no tienen uno propio (totales diarios, resultados de analítica).
    static func stableID(_ text: String) -> String {
        let hex = SHA256.hash(data: Data(text.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
        let c = Array(hex)
        return [c[0..<8], c[8..<12], c[12..<16], c[16..<20], c[20..<32]].map { String($0) }.joined(separator: "-")
    }

    private static func key(_ value: AnyJSON?) -> String? {
        switch value {
        case .string(let s): s
        case .integer(let i): String(i)
        default: nil
        }
    }
}

/// Valor JSON de cualquier Codable (nil se sube como null; fechas en ISO 8601).
private func j(_ value: some Codable) -> AnyJSON { (try? AnyJSON(value)) ?? .null }

private extension Array {
    func chunked(_ size: Int) -> [[Element]] {
        stride(from: 0, to: count, by: size).map { Array(self[$0..<Swift.min($0 + size, count)]) }
    }
}
