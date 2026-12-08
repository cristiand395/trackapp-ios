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
        // tools/verify-migration.sh abre la base real en el simulador: sin cliente no
        // sube nada ni consume `deleted_rows` que aún tiene que recibir el iPhone.
        if ProcessInfo.processInfo.environment["TRACKAPP_OFFLINE"] == nil,
           let url = Bundle.main.url(forResource: "Supabase", withExtension: "json"),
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
        // Con el almacén apartado (migración fallida) la base está vacía o recién
        // sembrada: subirla metería duplicados y pisaría el perfil de Supabase.
        guard let client, client.auth.currentUser != nil, !isSyncing, StoreRecovery.warning == nil else { return }
        isSyncing = true
        defer { isSyncing = false }
        if full { sent = [:] }
        var problems: [String] = []
        do {
            _ = try await pullFoodLogs(context)
        } catch {
            problems.append("Traer comidas: \(error.localizedDescription)")
        }
        do {
            _ = try await pullSavedFoods(context)
        } catch {
            problems.append("Traer guardados: \(error.localizedDescription)")
        }
        do {
            _ = try await pullTraining(context)
        } catch {
            problems.append("Traer entrenos: \(error.localizedDescription)")
        }
        do {
            _ = try await pullCare(context)
        } catch {
            problems.append("Traer suplementos, piel y analíticas: \(error.localizedDescription)")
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

    /// Trae lo que Claude escribió (comidas, guardados, entrenos, suplementos, piel y analíticas): sirve para el
    /// pull-to-refresh y el refresco periódico. Si llegó algo, sincroniza en el
    /// acto: mientras la fila siga en `origin = 'claude'`, cada refresco la
    /// volvería a aplicar y pisaría lo que se edite aquí.
    func pullFromClaude(context: ModelContext) async {
        guard client?.auth.currentUser != nil, !isPulling, StoreRecovery.warning == nil else { return }
        isPulling = true
        var pulled = 0
        do {
            pulled += try await pullFoodLogs(context)
            pulled += try await pullSavedFoods(context)
            pulled += try await pullTraining(context)
            pulled += try await pullCare(context)
        } catch {
            lastError = "Traer de Supabase: \(error.localizedDescription)"
        }
        isPulling = false
        if pulled > 0 { await sync(context: context) }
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
    /// Salud recibe los mismos cambios que al apuntar a mano. Devuelve cuántas
    /// filas trajo (escritas más borradas).
    private func pullFoodLogs(_ context: ModelContext) async throws -> Int {
        // Con el iPhone bloqueado Salud no deja escribir: si se trajeran ahora,
        // se subirían como 'app' sin haber llegado nunca a Salud. Quedan para luego.
        guard let client, UIApplication.shared.isProtectedDataAvailable else { return 0 }
        struct Remote: Decodable {
            let id: UUID, logged_at: Date, description: String, kcal: Int
            let protein_g: Double, carbs_g: Double, fat_g: Double, fiber_g: Double
            let source: String?, breakdown: [FoodBreakdownItem]?, created_at: Date
        }
        let remote: [Remote] = try await client.from("food_logs")
            .select("id,logged_at,description,kcal,protein_g,carbs_g,fat_g,fiber_g,source,breakdown,created_at")
            .eq("origin", value: "claude").execute().value
        // Todo se lee antes de tocar nada: si falla la red, no queda a medias.
        let goneIDs = try await deletedRows(["food_logs"])
        let gone = goneIDs["food_logs"] ?? []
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

        for id in gone {
            for log in try context.fetch(FetchDescriptor<FoodLog>(predicate: #Predicate { $0.id == id })) {
                context.delete(log)
            }
        }
        try context.save()
        let hk = HealthKitService.shared
        for r in remote {
            await hk.replaceNutrition(foodLogID: r.id, loggedAt: r.logged_at, kcal: r.kcal, proteinG: r.protein_g,
                                      carbsG: r.carbs_g, fatG: r.fat_g, fiberG: r.fiber_g)
        }
        for id in gone { await hk.deleteNutrition(foodLogID: id) }
        try await clearDeletedRows(goneIDs)
        return remote.count + gone.count
    }

    /// Alimentos guardados que Claude escribió o borró en `saved_foods` (mismo
    /// mecanismo que las comidas). Se busca por id y, si no, por nombre (único en
    /// los dos lados): así un producto que Claude añade con un nombre ya guardado
    /// actualiza ese guardado en vez de chocar. Devuelve cuántas filas trajo.
    private func pullSavedFoods(_ context: ModelContext) async throws -> Int {
        guard let client else { return 0 }
        struct Remote: Decodable {
            let id: UUID, name: String, kind: String, kcal: Int
            let protein_g: Double, carbs_g: Double, fat_g: Double, fiber_g: Double
            let breakdown: [FoodBreakdownItem]?, portions: [FoodPortion]?
            let brand: String, store: String, product_url: String, image_url: String, ingredients: String
            let package_g: Int, max_per_day_g: Int, steps: String
            let slot: String, suggested_time: String, prep_night: Bool, photo_path: String
            let is_staple: Bool, is_quick_action: Bool, created_at: Date
        }
        let remote: [Remote] = try await client.from("saved_foods").select()
            .eq("origin", value: "claude").execute().value
        // Todo se lee antes de tocar nada: si falla la red, no queda a medias.
        let goneIDs = try await deletedRows(["saved_foods"])
        let gone = goneIDs["saved_foods"] ?? []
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
            meal.slot = r.slot
            meal.suggestedTime = r.suggested_time
            meal.prepNight = r.prep_night
            meal.photoPath = r.photo_path
            meal.isStaple = r.is_staple
            meal.isQuickAction = r.is_quick_action
            // Fuerza la subida: así la fila pasa a 'app' y no vuelve a bajar.
            if let key = Self.key(j(id)) { sent["saved_foods"]?[key] = nil }
        }

        for id in gone {
            for meal in try context.fetch(FetchDescriptor<SavedMeal>(predicate: #Predicate { $0.id == id })) {
                context.delete(meal)
            }
        }
        try context.save()
        try await clearDeletedRows(goneIDs)
        return remote.count + gone.count
    }

    /// Ejercicios, entrenos y series que Claude escribió o borró (mismo mecanismo
    /// que las comidas). Solo toca los campos que existen en Supabase: la técnica o
    /// el equipo extra de un ejercicio siguen como estaban. Devuelve cuántas filas trajo.
    private func pullTraining(_ context: ModelContext) async throws -> Int {
        guard let client else { return 0 }
        struct RemoteExercise: Decodable {
            let id: UUID, name: String, aliases: [String], kind: String?, equipment: String?
            let muscles: AnyJSON?, is_compound: Bool?, notes: String?
        }
        struct RemoteWorkout: Decodable {
            let id: UUID, started_at: Date, name: String, kind: String?, duration_min: Int?
            let intensity: String?, areas: [String], notes: String?
            let active_kcal: Int?, avg_hr: Int?, max_hr: Int?, watch_activity: String?, class_results: AnyJSON?
        }
        struct RemoteSet: Decodable {
            let id: UUID, workout_id: UUID, exercise_id: UUID?, exercise_name: String, set_order: Int
            let weight_kg: Double?, reps: Int?, hold_seconds: Int?, rir: Int?, is_warmup: Bool, tempo: String?
            let superset_group: String?, rest_seconds: Int?
            let set_style: String?, eccentric_mode: String?, planned_rest_seconds: Int?
        }
        // Todo se lee antes de tocar nada: si falla la red, no queda a medias.
        let goneIDs = try await deletedRows(["exercises", "workouts", "workout_sets"])
        let remoteExercises: [RemoteExercise] = try await client.from("exercises").select()
            .eq("origin", value: "claude").execute().value
        let remoteWorkouts: [RemoteWorkout] = try await client.from("workouts").select()
            .eq("origin", value: "claude").execute().value
        let remoteSets: [RemoteSet] = try await client.from("workout_sets").select()
            .eq("origin", value: "claude").execute().value
        guard !(goneIDs.isEmpty && remoteExercises.isEmpty && remoteWorkouts.isEmpty && remoteSets.isEmpty) else { return 0 }

        // Fuerza la subida: así la fila pasa a 'app' y no vuelve a bajar.
        func resend(_ table: String, _ id: UUID) {
            if let key = Self.key(j(id)) { sent[table]?[key] = nil }
        }

        // 1) Borrados, antes que las altas: una fila borrada y vuelta a crear debe quedar.
        for set in try context.fetch(FetchDescriptor<WorkoutSetEntry>())
        where goneIDs["workout_sets"]?.contains(set.id) == true { context.delete(set) }
        for workout in try context.fetch(FetchDescriptor<Workout>())
        where goneIDs["workouts"]?.contains(workout.id) == true {
            // Que el reloj no la vuelva a traer.
            if let hk = workout.healthKitID { WatchWorkoutImporter.forget(hk) }
            context.delete(workout)
        }
        for exercise in try context.fetch(FetchDescriptor<GymExercise>())
        where goneIDs["exercises"]?.contains(exercise.id) == true {
            ExerciseSeeder.markDeleted(exercise)
            context.delete(exercise)
        }
        try context.save()

        // 2) Ejercicios. El nombre es único aquí: uno nuevo con un nombre que ya
        // existe actualiza el de aquí, y la copia de Supabase sobra.
        var exercises = try context.fetch(FetchDescriptor<GymExercise>())
        var duplicates: [UUID] = []
        for r in remoteExercises {
            let sameName = exercises.first { SeedExercise.key($0.name) == SeedExercise.key(r.name) }
            let exercise: GymExercise
            if let existing = exercises.first(where: { $0.id == r.id }) {
                exercise = existing
                if sameName == nil || sameName === existing { exercise.name = r.name }
            } else if let sameName {
                exercise = sameName
                duplicates.append(r.id)
            } else {
                exercise = GymExercise(id: r.id, name: r.name)
                context.insert(exercise)
                exercises.append(exercise)
            }
            exercise.aliases = r.aliases
            if let kind = r.kind { exercise.kindRaw = kind }
            if let equipment = r.equipment { exercise.equipmentRaw = equipment }
            if let shares = Self.decoded([MuscleShare].self, r.muscles) { exercise.involvement = shares }
            if let compound = r.is_compound { exercise.isCompound = compound }
            exercise.notes = r.notes
            exercise.userEdited = true   // el banco precargado ya no lo pisa
            resend("exercises", exercise.id)
        }

        // 3) Entrenos.
        var workouts = Dictionary(try context.fetch(FetchDescriptor<Workout>()).map { ($0.id, $0) },
                                  uniquingKeysWith: { a, _ in a })
        for r in remoteWorkouts {
            let workout: Workout
            if let existing = workouts[r.id] {
                workout = existing
            } else {
                workout = Workout(id: r.id, date: r.started_at, name: r.name, kind: .fuerza)
                context.insert(workout)
                workouts[r.id] = workout
            }
            workout.date = r.started_at
            workout.name = r.name
            if let kind = r.kind { workout.kindRaw = kind }
            workout.durationMin = r.duration_min
            workout.intensity = r.intensity
            workout.areas = r.areas
            workout.notes = r.notes
            workout.activeKcal = r.active_kcal
            workout.avgHeartRate = r.avg_hr
            workout.maxHeartRate = r.max_hr
            workout.watchActivity = r.watch_activity
            if let results = Self.decoded([ClassResult].self, r.class_results) {
                workout.classResults = results
            } else if r.class_results == nil || r.class_results == .null {
                workout.classResults = []
            }
            resend("workouts", r.id)
        }

        // 4) Series. Manda exercise_id; sin él (o si no existe aquí), el nombre.
        let sets = Dictionary(try context.fetch(FetchDescriptor<WorkoutSetEntry>()).map { ($0.id, $0) },
                              uniquingKeysWith: { a, _ in a })
        var pulledSets = 0
        for r in remoteSets {
            // Su entreno llegó después de leer la lista: entra la próxima vez.
            guard let workout = workouts[r.workout_id] else { continue }
            let exercise = exercises.first { $0.id == r.exercise_id }
                ?? exercises.first { SeedExercise.key($0.name) == SeedExercise.key(r.exercise_name) }
            let set: WorkoutSetEntry
            if let existing = sets[r.id] {
                set = existing
                if let exercise { set.exerciseID = exercise.id }
            } else {
                // Con la fecha del entreno: el historial ordena por alta.
                set = WorkoutSetEntry(id: r.id, exerciseID: exercise?.id ?? r.exercise_id ?? UUID(),
                                      exerciseName: r.exercise_name, order: r.set_order, createdAt: workout.date)
                context.insert(set)
            }
            set.workout = workout
            set.exerciseName = exercise?.name ?? r.exercise_name
            set.order = r.set_order
            set.weightKg = r.weight_kg
            set.reps = r.reps
            set.holdSeconds = r.hold_seconds
            set.rir = r.rir
            set.isWarmup = r.is_warmup
            set.tempo = Self.tempo(r.tempo)
            set.supersetGroup = r.superset_group
            set.restSeconds = r.rest_seconds
            set.setStyleRaw = r.set_style
            set.eccentricModeRaw = r.eccentric_mode ?? EccentricMode.normal.rawValue
            set.plannedRestSeconds = r.planned_rest_seconds
            resend("workout_sets", r.id)
            pulledSets += 1
        }
        try context.save()

        for batch in duplicates.map(\.uuidString).chunked(100) {
            try await client.from("exercises").delete(returning: .minimal).in("id", values: batch).execute()
        }
        try await clearDeletedRows(goneIDs)
        return goneIDs.values.map(\.count).reduce(0, +) + remoteExercises.count + remoteWorkouts.count + pulledSets
    }

    /// Suplementos, tomas, rutina de piel, días de piel y analíticas que Claude
    /// escribió o borró (mismo mecanismo que las comidas). Solo toca los campos que
    /// existen en Supabase. Devuelve cuántas filas trajo.
    private func pullCare(_ context: ModelContext) async throws -> Int {
        guard let client else { return 0 }
        let tables = ["supplements", "supplement_intakes", "skin_routine_steps", "skin_day_logs",
                      "lab_panels", "lab_results"]
        struct RemoteSupplement: Decodable {
            let id: UUID, name: String, dose: String?, time_of_day: String?, cadence: String?
            let purpose: String?, note: String?, active: Bool, started_on: String?, stopped_on: String?
            let sort_order: Int, created_at: Date
        }
        struct RemoteIntake: Decodable {
            let id: UUID, supplement_id: UUID, taken_at: Date, day: String, units: Int?
        }
        struct RemoteStep: Decodable {
            let id: UUID, zone: String, time_of_day: String, sort_order: Int, step_name: String
            let product: String?, active_ingredient: String?, cadence: String, spot_only: Bool
            let enabled: Bool, note: String?, options: AnyJSON?, created_at: Date
        }
        struct RemoteSkinDay: Decodable {
            let id: UUID, day: String, tone: Int?, oiliness: Int?, irritation: Int?, active_lesions: Int?
            let am_done: Bool, pm_done: Bool, sunscreen_applied: Bool, sunscreen_reapplied: Int
            let applied: AnyJSON?, notes: String?, created_at: Date
        }
        struct RemotePanel: Decodable {
            let id: UUID, taken_on: String, source: String, fasting: Bool?
            let weight_kg: Double?, height_cm: Double?, waist_cm: Double?
            let systolic: Int?, diastolic: Int?, resting_hr: Int?, note: String?, created_at: Date
        }
        struct RemoteResult: Decodable {
            let id: UUID, panel_id: UUID, marker: String, value: Double, ref_low: Double?, ref_high: Double?
        }
        func claude<T: Decodable>(_ table: String) async throws -> [T] {
            try await client.from(table).select().eq("origin", value: "claude").execute().value
        }
        // Todo se lee antes de tocar nada: si falla la red, no queda a medias.
        let goneIDs = try await deletedRows(tables)
        let supplements: [RemoteSupplement] = try await claude("supplements")
        let intakes: [RemoteIntake] = try await claude("supplement_intakes")
        let steps: [RemoteStep] = try await claude("skin_routine_steps")
        let skinDays: [RemoteSkinDay] = try await claude("skin_day_logs")
        let panels: [RemotePanel] = try await claude("lab_panels")
        let results: [RemoteResult] = try await claude("lab_results")
        let pulled = goneIDs.values.map(\.count).reduce(0, +) + supplements.count + intakes.count + steps.count + skinDays.count
            + panels.count + results.count
        guard pulled > 0 else { return 0 }

        // Fuerza la subida: así la fila pasa a 'app' y no vuelve a bajar.
        func resend(_ table: String, _ id: some Codable) {
            if let key = Self.key(j(id)) { sent[table]?[key] = nil }
        }
        func labID(_ panel: LabPanel, _ marker: String) -> UUID? {
            UUID(uuidString: Self.stableID("lab-\(panel.id.uuidString)-\(marker)"))
        }

        // 1) Borrados, antes que las altas: una fila borrada y vuelta a crear debe quedar.
        func isGone(_ table: String, _ id: UUID) -> Bool { goneIDs[table]?.contains(id) == true }
        for s in try context.fetch(FetchDescriptor<Supplement>()) where isGone("supplements", s.id) { context.delete(s) }
        for i in try context.fetch(FetchDescriptor<SupplementIntake>()) where isGone("supplement_intakes", i.id) { context.delete(i) }
        for s in try context.fetch(FetchDescriptor<SkinRoutineStep>()) where isGone("skin_routine_steps", s.id) { context.delete(s) }
        for d in try context.fetch(FetchDescriptor<SkinDayLog>()) where isGone("skin_day_logs", d.id) { context.delete(d) }
        for p in try context.fetch(FetchDescriptor<LabPanel>()) {
            if isGone("lab_panels", p.id) { context.delete(p); continue }
            if goneIDs["lab_results"] != nil {
                let kept = p.results.filter { r in labID(p, r.markerID).map { !isGone("lab_results", $0) } ?? true }
                if kept.count != p.results.count { p.results = kept }
            }
        }
        try context.save()

        // 2) Suplementos y tomas.
        var localSupplements = Dictionary(try context.fetch(FetchDescriptor<Supplement>()).map { ($0.id, $0) },
                                          uniquingKeysWith: { a, _ in a })
        for r in supplements {
            let s: Supplement
            if let existing = localSupplements[r.id] {
                s = existing
            } else {
                s = Supplement(id: r.id, name: r.name, dose: r.dose ?? "", time: .morning)
                s.createdAt = r.created_at
                context.insert(s)
                localSupplements[r.id] = s
            }
            s.name = r.name
            s.dose = r.dose ?? ""
            if let time = r.time_of_day { s.timeRaw = time }
            if let cadence = r.cadence { s.cadenceRaw = cadence }
            s.purpose = r.purpose ?? ""
            s.note = r.note
            s.active = r.active
            s.startedAt = r.started_on.flatMap { DayKey.date($0) }
            s.stoppedAt = r.stopped_on.flatMap { DayKey.date($0) }
            s.order = r.sort_order
            resend("supplements", r.id)
        }
        let localIntakes = Dictionary(try context.fetch(FetchDescriptor<SupplementIntake>()).map { ($0.id, $0) },
                                      uniquingKeysWith: { a, _ in a })
        for r in intakes {
            let i: SupplementIntake
            if let existing = localIntakes[r.id] {
                i = existing
            } else {
                i = SupplementIntake(id: r.id, supplementID: r.supplement_id, dayKey: r.day, takenAt: r.taken_at)
                context.insert(i)
            }
            i.supplementID = r.supplement_id
            i.dayKey = r.day
            i.takenAt = r.taken_at
            i.units = r.units
            resend("supplement_intakes", r.id)
        }

        // 3) Rutina y días de piel. El día es único aquí: uno nuevo con un día que
        // ya existe actualiza el de aquí, y la copia de Supabase sobra.
        let localSteps = Dictionary(try context.fetch(FetchDescriptor<SkinRoutineStep>()).map { ($0.id, $0) },
                                    uniquingKeysWith: { a, _ in a })
        for r in steps {
            let s: SkinRoutineStep
            if let existing = localSteps[r.id] {
                s = existing
            } else {
                s = SkinRoutineStep(id: r.id, time: .am, order: r.sort_order, stepName: r.step_name,
                                    product: r.product ?? "", createdAt: r.created_at)
                context.insert(s)
            }
            s.zoneRaw = r.zone
            s.timeRaw = r.time_of_day
            s.order = r.sort_order
            s.stepName = r.step_name
            s.product = r.product ?? ""
            s.activeIngredient = r.active_ingredient
            s.cadenceRaw = r.cadence
            s.spotOnly = r.spot_only
            s.enabled = r.enabled
            s.note = r.note
            if let options = Self.decoded([ProductOption].self, r.options) { s.options = options }
            resend("skin_routine_steps", r.id)
        }
        var localDays = try context.fetch(FetchDescriptor<SkinDayLog>())
        var duplicateDays: [UUID] = []
        for r in skinDays {
            let d: SkinDayLog
            if let existing = localDays.first(where: { $0.id == r.id }) {
                d = existing
            } else if let sameDay = localDays.first(where: { $0.day == r.day }) {
                d = sameDay
                duplicateDays.append(r.id)
            } else {
                d = SkinDayLog(id: r.id, day: r.day, date: DayKey.date(r.day) ?? r.created_at, createdAt: r.created_at)
                context.insert(d)
                localDays.append(d)
            }
            d.tone = r.tone
            d.oiliness = r.oiliness
            d.irritation = r.irritation
            d.activeLesions = r.active_lesions
            d.amDone = r.am_done
            d.pmDone = r.pm_done
            d.sunscreenApplied = r.sunscreen_applied
            d.sunscreenReapplied = r.sunscreen_reapplied
            d.applied = Self.decoded([SkinApplication].self, r.applied) ?? []
            d.notes = r.notes
            resend("skin_day_logs", d.id)
        }

        // 4) Analíticas. Los valores viven dentro del informe; en Supabase cada uno
        // tiene un id derivado del informe y el marcador.
        var localPanels = Dictionary(try context.fetch(FetchDescriptor<LabPanel>()).map { ($0.id, $0) },
                                     uniquingKeysWith: { a, _ in a })
        for r in panels {
            let p: LabPanel
            if let existing = localPanels[r.id] {
                p = existing
            } else {
                p = LabPanel(source: r.source)
                p.id = r.id
                p.createdAt = r.created_at
                context.insert(p)
                localPanels[r.id] = p
            }
            p.date = DayKey.date(r.taken_on) ?? p.date
            p.source = r.source
            if let fasting = r.fasting { p.fasting = fasting }
            p.weightKg = r.weight_kg
            p.heightCm = r.height_cm
            p.waistCm = r.waist_cm
            p.systolic = r.systolic
            p.diastolic = r.diastolic
            p.restingHR = r.resting_hr
            p.note = r.note
            resend("lab_panels", r.id)
        }
        var pulledResults = 0
        var strayResults: [UUID] = []
        for r in results {
            // Su informe llegó después de leer la lista: entra la próxima vez.
            guard let p = localPanels[r.panel_id] else { continue }
            var list = p.results
            // Mismo id (quizá con otro marcador) o mismo marcador: se cambia; si no, se añade.
            list.removeAll { labID(p, $0.markerID) == r.id || $0.markerID == r.marker }
            list.append(LabResult(markerID: r.marker, value: r.value, refLow: r.ref_low, refHigh: r.ref_high))
            p.results = list
            // Al subir lleva el id derivado: una fila de Claude con otro id sobra allí.
            resend("lab_results", Self.stableID("lab-\(p.id.uuidString)-\(r.marker)"))
            if labID(p, r.marker) != r.id { strayResults.append(r.id) }
            pulledResults += 1
        }
        try context.save()

        for batch in duplicateDays.map(\.uuidString).chunked(100) {
            try await client.from("skin_day_logs").delete(returning: .minimal).in("id", values: batch).execute()
        }
        for batch in strayResults.map(\.uuidString).chunked(100) {
            try await client.from("lab_results").delete(returning: .minimal).in("id", values: batch).execute()
        }
        try await clearDeletedRows(goneIDs)
        return pulled - results.count + pulledResults
    }

    /// Ids que Claude borró en Supabase (`deleted_rows`), por tabla. Cada `pull*` lee
    /// solo sus tablas y las limpia con `clearDeletedRows` cuando ya las aplicó: si
    /// falla o se salta (iPhone bloqueado), sus borrados siguen allí para la próxima.
    private func deletedRows(_ tables: [String]) async throws -> [String: Set<UUID>] {
        guard let client else { return [:] }
        struct Gone: Decodable { let table_name: String, row_id: UUID }
        let gone: [Gone] = try await client.from("deleted_rows").select("table_name,row_id")
            .in("table_name", values: tables).execute().value
        return Dictionary(grouping: gone, by: \.table_name).mapValues { Set($0.map(\.row_id)) }
    }

    private func clearDeletedRows(_ goneIDs: [String: Set<UUID>]) async throws {
        guard let client else { return }
        for (table, ids) in goneIDs {
            for batch in ids.map(\.uuidString).chunked(100) {
                try await client.from("deleted_rows").delete(returning: .minimal)
                    .eq("table_name", value: table).in("row_id", values: batch).execute()
            }
        }
    }

    /// JSON de Supabase como tipo de la app; nil si está vacío o no encaja.
    private static func decoded<T: Decodable>(_ type: T.Type, _ json: AnyJSON?) -> T? {
        guard let json, json != .null, let data = try? JSONEncoder().encode(json) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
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
            "slot": j(m.slot), "suggested_time": j(m.suggestedTime), "prep_night": j(m.prepNight),
            "photo_path": j(m.photoPath),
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
            "units": j(i.units),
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
            "avg_hr": j(w.avgHeartRate), "max_hr": j(w.maxHeartRate), "watch_activity": j(w.watchActivity),
            "class_results": w.classResults.isEmpty ? .null : j(w.classResults),
        ] })
        let sets = workouts.flatMap { w in w.sets.map { (w.id, $0) } }
        await send("workout_sets", sets.map { workoutID, s in [
            "id": j(s.id), "workout_id": j(workoutID),
            "exercise_id": j(exerciseIDs.contains(s.exerciseID) ? s.exerciseID : nil),
            "exercise_name": j(s.exerciseName), "set_order": j(s.order), "weight_kg": j(s.weightKg),
            "reps": j(s.reps), "hold_seconds": j(s.holdSeconds), "rir": j(s.rir), "is_warmup": j(s.isWarmup),
            "tempo": j(Self.tempo(s)), "superset_group": j(s.supersetGroup), "rest_seconds": j(s.restSeconds),
            "set_style": j(s.setStyleRaw), "eccentric_mode": j(s.eccentricModeRaw),
            "planned_rest_seconds": j(s.plannedRestSeconds),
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

    /// Lo contrario: «3-1-0-0» (bajada, pausa, subida, pausa).
    private static func tempo(_ text: String?) -> Tempo? {
        let parts = (text ?? "").split(separator: "-").compactMap { Int($0) }
        guard parts.count == 4 else { return nil }
        return Tempo(eccentric: parts[0], pauseBottom: parts[1], concentric: parts[2], pauseTop: parts[3])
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

        problems += await pushDailyTotals()
        await attempt("Medicación") { try await pushMedications() }
        return problems
    }

    /// Aviso de Salud (también con la app en segundo plano): sube solo los totales
    /// del día, como mucho cada 30 minutos, para que Supabase tenga la energía
    /// activa al día sin abrir la app.
    func syncDailyTotalsFromObserver() async {
        guard client?.auth.currentUser != nil, !isSyncing,
              UIApplication.shared.isProtectedDataAvailable,
              lastDailyTotalsAt.map({ Date.now.timeIntervalSince($0) > 1800 }) ?? true else { return }
        isSyncing = true
        defer { isSyncing = false }
        lastDailyTotalsAt = .now
        let problems = await pushDailyTotals()
        saveState()
        if !problems.isEmpty { lastError = problems.joined(separator: "\n") }
    }

    @ObservationIgnored private var lastDailyTotalsAt: Date?

    /// Pasos, sueño y energía son totales por día (Salud junta iPhone y reloj sin
    /// contar dos veces). La primera vez, todo el histórico; después, el último mes.
    private func pushDailyTotals() async -> [String] {
        let hk = HealthKitService.shared
        var problems: [String] = []
        func attempt(_ label: String, _ work: () async throws -> Void) async {
            do { try await work() } catch { problems.append("\(label): \(error.localizedDescription)") }
        }
        await attempt("Energía") {
            let days = sent["health:energy"] == nil ? 3650 : 31
            let rows = try await hk.fetchDailyEnergy(daysBack: days).flatMap { day, e -> [Row] in
                [("active_kcal", e.active), ("resting_kcal", e.resting)]
                    .filter { $0.1 > 0 }
                    .map { dailyRow($0.0, day: day, value: Double($0.1), unit: "kcal") }
            }
            try await push("health:energy", "health_samples", rows, mirrorDeletes: false)
        }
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
        await attempt("Noches") {
            let days = sent["sleep_nights"] == nil ? 3650 : 31
            // 20 días de más para que la primera noche enviada tenga base de horario:
            // si no, su puntuación cambiaría cada vez que entra en la ventana.
            let nights = SleepNightBuilder.nights(from: try await hk.fetchSleepSegments(daysBack: days + 20))
            let since = Date.now.addingTimeInterval(-Double(days) * 86_400)
            let sending = nights.filter { $0.wakeTime >= since }
            // Las constantes nocturnas solo las mide el reloj: no se piden años de pulsera.
            let vitalsSince = Date.now.addingTimeInterval(-120 * 86_400)
            let vitals = await hk.fetchNightVitals(for: sending.filter { $0.wakeTime >= vitalsSince })
            let rows = sending.map { sleepNightRow($0, score: SleepScoring.score($0, previous: nights), vitals: vitals[$0.day]) }
            try await push("sleep_nights", rows, mirrorDeletes: false)
        }
        return problems
    }

    private func sleepNightRow(_ n: SleepNight, score: SleepScore, vitals v: NightVitals?) -> Row {
        func r1(_ x: Double?) -> AnyJSON { j(x.map { ($0 * 10).rounded() / 10 }) }
        return [
            "id": j(Self.stableID("sleep-night-\(n.day)")), "day": j(n.day),
            "bedtime": j(n.bedtime), "sleep_onset": j(n.sleepOnset), "wake_time": j(n.wakeTime),
            "asleep_min": j(n.asleepMin), "rem_min": j(n.remMin), "core_min": j(n.coreMin), "deep_min": j(n.deepMin),
            "awake_min": j(n.awakeMin), "awakenings": j(n.awakenings), "latency_min": j(n.latencyMin),
            "nap_min": j(n.napMin), "has_stages": j(n.hasStages), "source": j(n.source),
            "score": j(score.total), "score_duration": j(score.duration),
            "score_schedule": j(score.schedule), "score_interruptions": j(score.interruptions),
            "hrv_ms": r1(v?.hrvMs), "hrv_rmssd_ms": r1(v?.hrvRmssdMs),
            "heart_rate_avg": r1(v?.heartRateAvg), "heart_rate_min": r1(v?.heartRateMin),
            "respiratory_rate": r1(v?.respiratoryRate), "wrist_temp_c": j(v?.wristTempC.map { ($0 * 100).rounded() / 100 }),
            "spo2_pct": r1(v?.spo2Pct), "breathing_disturbances": r1(v?.breathingDisturbances),
            "stages": j(n.segments),
        ]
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

    /// Upsert de las filas nuevas o cambiadas y borrado de las que ya no están
    /// (reglas y freno de borrado en `SyncPlan`). `group` separa lo que comparte
    /// tabla (cada métrica de `health_samples`).
    private func push(_ group: String, _ table: String, _ rows: [Row], mirrorDeletes: Bool = true) async throws {
        guard let client else { return }
        var byID: [String: Row] = [:]
        let keyed: [(id: String, hash: String)] = rows.compactMap { row in
            guard let id = Self.key(row["id"]) else { return nil }
            byID[id] = row
            return (id, Self.fingerprint(row))
        }
        let plan = SyncPlan.plan(old: sent[group] ?? [:], rows: keyed, mirrorDeletes: mirrorDeletes)
        for batch in plan.changed.compactMap({ byID[$0] }).chunked(500) {
            try await client.from(table).upsert(batch, returning: .minimal).execute()
        }
        for batch in plan.gone.chunked(100) {
            try await client.from(table).delete(returning: .minimal).in("id", values: batch).execute()
        }
        sent[group] = plan.sent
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

    static func stableID(_ text: String) -> String { SyncPlan.stableID(text) }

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
