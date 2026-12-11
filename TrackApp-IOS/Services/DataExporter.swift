//
//  DataExporter.swift
//  TrackApp-IOS
//
//  Escribe Documents/Export/trackapp-export.json con todo el histórico legible
//  (ver `ExportSnapshot`) y, si se eligió una, lo copia también a la carpeta de
//  exportación (iCloud Drive). Así el histórico se puede consultar desde el Mac
//  y sobrevive aunque el almacén de la app se pierda.
//
//  Cuándo se exporta:
//  - al pasar a segundo plano, si se guardó algo en SwiftData desde la última
//    exportación o si ha pasado más de una hora (Salud cambia sin avisar aquí);
//  - al arrancar, si ha pasado más de una hora;
//  - a mano, desde Ajustes › Copia de datos.
//

import Foundation
import HealthKit
import SwiftData
import UIKit

enum DataExporter {
    static let schemaVersion = 1
    static let fileName = "trackapp-export.json"
    /// Días de Salud que se exportan (series diarias, pesajes, cintura, tensión).
    static let healthDaysBack = 365
    static let staleAfter: TimeInterval = 3600

    static var exportURL: URL {
        URL.documentsDirectory.appending(path: "Export/\(fileName)")
    }

    private static let lastExportKey = "dataExport.lastExportAt"
    static var lastExportAt: Date? {
        UserDefaults.standard.object(forKey: lastExportKey) as? Date
    }

    /// Se guardó algo en SwiftData desde la última exportación.
    @MainActor static var hasUnexportedChanges = false
    @MainActor private static var isExporting = false

    enum Trigger { case launch, background }

    enum ExportError: LocalizedError {
        case deviceLocked, storeReset
        var errorDescription: String? {
            switch self {
            case .deviceLocked: "El iPhone está bloqueado y Salud no deja leer datos. Se exportará al desbloquearlo."
            case .storeReset: "La base de datos se apartó al arrancar: exportarla ahora pisaría la copia buena."
            }
        }
    }

    /// Exporta si toca según el disparador. Al ir a segundo plano pide tiempo
    /// extra al sistema para terminar las consultas a Salud.
    @MainActor
    static func exportIfDue(_ trigger: Trigger, context: ModelContext,
                            health: HealthMetricsStore, foodTotals: FoodTotalsStore) {
        let stale = lastExportAt.map { Date().timeIntervalSince($0) > staleAfter } ?? true
        let due = switch trigger {
        case .launch: stale
        case .background: stale || hasUnexportedChanges
        }
        guard due, !isExporting else { return }

        var taskID = UIBackgroundTaskIdentifier.invalid
        if trigger == .background {
            taskID = UIApplication.shared.beginBackgroundTask(withName: "DataExport") {
                UIApplication.shared.endBackgroundTask(taskID)
                taskID = .invalid
            }
        }
        Task { @MainActor in
            defer {
                if taskID != .invalid { UIApplication.shared.endBackgroundTask(taskID) }
            }
            do {
                try await export(context: context, health: health, foodTotals: foodTotals)
            } catch {
                print("DataExporter: exportación fallida (\(error)).")
            }
        }
    }

    /// Construye el snapshot, lo escribe y lo copia a la carpeta elegida.
    /// Devuelve la URL local del JSON.
    @MainActor
    @discardableResult
    static func export(context: ModelContext, health: HealthMetricsStore,
                       foodTotals: FoodTotalsStore, now: Date = .now) async throws -> URL {
        guard !isExporting else { return exportURL }
        guard StoreRecovery.warning == nil else { throw ExportError.storeReset }
        // Con el iPhone bloqueado Salud no se puede leer: exportar ahora dejaría
        // un archivo sin datos de Salud encima del bueno. Queda pendiente.
        guard UIApplication.shared.isProtectedDataAvailable else {
            hasUnexportedChanges = true
            throw ExportError.deviceLocked
        }
        isExporting = true
        // Lo que se guarde a partir de aquí ya irá en la próxima exportación; si
        // esta falla, los cambios siguen pendientes.
        hasUnexportedChanges = false
        var succeeded = false
        defer {
            isExporting = false
            if !succeeded { hasUnexportedChanges = true }
        }

        var snapshot = try swiftDataSnapshot(context: context, now: now)
        snapshot.engine = engine(health: health, foodTotals: foodTotals,
                                 profile: try context.fetch(FetchDescriptor<UserProfile>()).first,
                                 now: now)
        do {
            snapshot.health = try await healthSnapshot()
        } catch let error as HKError where error.code == .errorDatabaseInaccessible {
            throw ExportError.deviceLocked   // se bloqueó mientras exportaba
        } catch {
            snapshot.healthError = String(describing: error)
        }

        let data = try encoder.encode(snapshot)
        let url = exportURL
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
        UserDefaults.standard.set(now, forKey: lastExportKey)
        succeeded = true
        ExportFolder.write(data, fileName: fileName)
        return url
    }

    // MARK: - Partes del snapshot

    @MainActor
    private static func swiftDataSnapshot(context: ModelContext, now: Date) throws -> ExportSnapshot {
        let info = Bundle.main.infoDictionary
        let foods = try context.fetch(FetchDescriptor<FoodLog>(sortBy: [SortDescriptor(\.loggedAt)]))
        let workouts = try context.fetch(FetchDescriptor<Workout>(sortBy: [SortDescriptor(\.date)]))
        let exercises = try context.fetch(FetchDescriptor<GymExercise>(sortBy: [SortDescriptor(\.name)]))
        let supplements = try context.fetch(FetchDescriptor<Supplement>(sortBy: [SortDescriptor(\.order)]))
        let intakes = try context.fetch(FetchDescriptor<SupplementIntake>(sortBy: [SortDescriptor(\.takenAt)]))
        let labs = try context.fetch(FetchDescriptor<LabPanel>(sortBy: [SortDescriptor(\.date)]))
        let skin = try context.fetch(FetchDescriptor<SkinDayLog>(sortBy: [SortDescriptor(\.day)]))
        let skinSteps = try context.fetch(FetchDescriptor<SkinRoutineStep>(sortBy: [SortDescriptor(\.order)]))
        let skinProducts = try context.fetch(FetchDescriptor<SkinProduct>(sortBy: [SortDescriptor(\.name)]))
        let saved = try context.fetch(FetchDescriptor<SavedMeal>(sortBy: [SortDescriptor(\.name)]))
        let pantry = try context.fetch(FetchDescriptor<PantryItem>(sortBy: [SortDescriptor(\.name)]))
        let incomplete = try context.fetch(FetchDescriptor<FoodDayFlag>(sortBy: [SortDescriptor(\.day)]))
            .filter(\.incomplete).map(\.day)

        return ExportSnapshot(
            schemaVersion: schemaVersion,
            exportedAt: now,
            timeZone: TimeZone.current.identifier,
            app: .init(version: info?["CFBundleShortVersionString"] as? String ?? "?",
                       build: info?["CFBundleVersion"] as? String ?? "?",
                       signatureExpiresAt: BuildExpiry.expirationDate),
            notes: [
                "Fechas en ISO 8601 con la zona horaria local; los campos 'date'/'day' de texto son días locales YYYY-MM-DD.",
                "engine se calcula al exportar con los mismos datos que usa la app (pesajes 120 días, cintura 180 días, comidas 90 días).",
                "health.daily: los ceros de Salud se exportan como null (sin dato, no cero real).",
                "health.sleepNights: una noche por día de despertar con sus fases, la puntuación propia (duración 50, horario 30, despertares 20) y las constantes nocturnas de los últimos 120 días. health.daily.sleepMinutes es el total antiguo (todas las fuentes y siestas juntas).",
                "No incluye el plan semanal, la lista de la compra ni el banco de ejercicios precargado.",
                "skinRoutine trae los pasos y sus opciones; cada opción enlaza por productID con skinProducts, que tiene la ficha del producto (enlace, foto, descripción, activos e INCI). skinDays.applied, cada producto puesto ese día y si fue mañana (am) o noche (pm).",
                "workouts con healthKitID vienen del Apple Watch (o se fusionaron con él); health.workouts trae todos los entrenos de Salud.",
            ],
            profile: try context.fetch(FetchDescriptor<UserProfile>()).first.map(ExportSnapshot.Profile.init),
            engine: nil,
            health: nil,
            healthError: nil,
            foodLogs: foods.map(ExportSnapshot.Food.init),
            savedMeals: saved.map(ExportSnapshot.Saved.init),
            pantry: pantry.map(\.name),
            workouts: workouts.map(ExportSnapshot.WorkoutDTO.init),
            routines: RoutineStore.shared.routines,
            guidedRoutines: GuidedRoutineStore.shared.routines,
            exerciseTips: GuidedRoutineStore.shared.tips,
            customExercises: exercises.filter { $0.seedID == nil || $0.userEdited }
                .map(ExportSnapshot.Exercise.init),
            supplements: supplements.map(ExportSnapshot.SupplementDTO.init),
            supplementIntakes: intakes.map(ExportSnapshot.Intake.init),
            labPanels: labs.map(ExportSnapshot.Lab.init),
            skinDays: skin.map(ExportSnapshot.SkinDay.init),
            skinRoutine: skinSteps.map(ExportSnapshot.SkinStep.init),
            skinProducts: skinProducts.map(ExportSnapshot.SkinProductDTO.init),
            incompleteDays: incomplete)
    }

    /// El objetivo de `AdaptiveGoal.current` (el mismo que aplica la app) con los
    /// pasos intermedios a la vista, para poder auditarlo desde fuera.
    @MainActor
    static func engine(health: HealthMetricsStore, foodTotals: FoodTotalsStore,
                       profile: UserProfile?, now: Date) -> ExportSnapshot.Engine {
        let latest = health.weighIns.max(by: { $0.date < $1.date })
        let w = latest?.weightKg
        let navy = BodyFat.navyMale(
            waistCm: health.waistSamples.max(by: { $0.date < $1.date })?.cm,
            neckCm: profile?.neckCm, heightCm: profile?.heightCm)
        let fat = BodyFat.blended(bia: latest?.bodyFatPct, navy: navy)
        let wt = WaistTrendMath.compute(samples: health.waistSamples)
        let waistPerWeek = WaistTrendMath.enginePerWeek(samples: health.waistSamples, now: now)
        let tdee = health.averageTDEE()
        let comp = health.compositionTrend()
        let cov = AdaptiveMaintenance.coverage(kcalByDay: foodTotals.kcalByDay, now: now)

        var cal = Calendar.current; cal.timeZone = .current
        let windowStart = cal.date(byAdding: .day, value: -AdaptiveMaintenance.windowDays,
                                   to: cal.startOfDay(for: now)) ?? now
        let weighInsInWindow = health.weighIns.filter { $0.date >= windowStart }.count

        var maintenance: ExportSnapshot.Engine.Maintenance?
        var target: ExportSnapshot.Engine.Target?
        if let r = AdaptiveGoal.current(
            weighIns: health.weighIns, waistSamples: health.waistSamples,
            kcalByDay: foodTotals.kcalByDay, healthTDEE: tdee, stepsByDay: health.stepsByDay,
            neckCm: profile?.neckCm, heightCm: profile?.heightCm,
            goalWeightKg: profile?.goalWeightKg, goalDate: profile?.goalDate, now: now) {
            let m = r.maintenance, t = r.target
            maintenance = .init(
                kcal: m.kcal, bmr: m.bmr, floorKcal: m.floorKcal, source: m.source.rawValue,
                raisedToFloor: m.raisedToFloor, stepShiftKcal: m.stepShift?.kcal,
                adaptive: m.adaptive.map {
                    .init(maintenanceKcal: $0.maintenanceKcal, avgIntakeKcal: $0.avgIntakeKcal,
                          weeklyRateKg: $0.weeklyRateRawKg, loggedDays: $0.loggedDays,
                          completeness: $0.completeness, nonFatGainIgnored: $0.nonFatGainIgnored,
                          partialDaysIgnored: $0.partialDaysIgnored,
                          windowStart: $0.windowStart, windowDays: $0.windowDays)
                })
            target = .init(
                kcal: t.kcal, proteinG: t.proteinG, fiberG: t.fiberG,
                maintenanceKcal: t.maintenanceKcal, balanceKcal: t.balanceKcal,
                mode: t.mode.rawValue, targetRateKgPerWeek: t.targetRateKgPerWeek,
                waistTrimmed: t.waistTrimmed, dateCapped: t.dateCapped,
                weeksNeeded: t.weeksNeeded, reason: t.reason)
        }

        func round(_ x: Double?, _ places: Double) -> Double? { x.map { ($0 * places).rounded() / places } }
        return .init(
            weightKg: round(w, 100), biaFatPct: round(latest?.bodyFatPct, 10),
            navyFatPct: round(navy, 10), workingFatPct: round(fat, 10),
            healthTDEE: tdee,
            waist: .init(currentCm: wt.currentCm, changeCm: wt.changeCm, cmPerWeek: waistPerWeek,
                         points: wt.points, spanDays: wt.spanDays),
            composition: .init(status: comp.status.rawValue, points: comp.points, spanDays: comp.spanDays,
                               weightChangeKg: comp.weightChangeKg, fatMassChangeKg: comp.fatMassChangeKg,
                               leanMassChangeKg: comp.leanMassChangeKg),
            coverage: .init(loggedDays: cov.loggedDays, effectiveDays: cov.effectiveDays,
                            completeness: cov.completeness),
            weighInsInWindow: weighInsInWindow,
            maintenance: maintenance,
            target: target)
    }

    private static func healthSnapshot() async throws -> ExportSnapshot.Health {
        let service = HealthKitService.shared
        let days = healthDaysBack
        async let metrics = service.fetchDailyMetrics(daysBack: days)
        async let weighIns = service.fetchWeighIns(daysBack: days)
        async let waist = service.fetchWaist(daysBack: days)
        async let bp = service.fetchBloodPressure(daysBack: days)
        async let workouts = service.fetchWorkouts(daysBack: days)
        async let segments = service.fetchSleepSegments(daysBack: days + 20)
        let (m, wi, ws, bps, wos, segs) = try await (metrics, weighIns, waist, bp, workouts, segments)

        // 20 días de más como base de horario de la primera noche; constantes solo
        // de los últimos 120 días, que son las que mide el reloj.
        let nights = SleepNightBuilder.nights(from: segs)
        let since = Date.now.addingTimeInterval(-Double(days) * 86_400)
        let exported = nights.filter { $0.wakeTime >= since }
        let vitals = await service.fetchNightVitals(for: exported.filter { $0.wakeTime >= .now.addingTimeInterval(-120 * 86_400) })
        let sleepNights = exported.map { n -> ExportSnapshot.Health.SleepNightDTO in
            var light = n
            light.segments = []
            return .init(night: light, score: SleepScoring.score(n, previous: nights), vitals: vitals[n.day])
        }

        func positive(_ x: Int) -> Int? { x > 0 ? x : nil }
        let daily = m.keys.sorted().compactMap { key -> ExportSnapshot.Health.Day? in
            guard let d = m[key] else { return nil }
            return .init(date: key, steps: positive(d.steps), activeKcal: positive(d.active),
                         restingKcal: positive(d.resting), sleepMinutes: positive(d.sleepMinutes),
                         sleepSegments: positive(d.sleepSegments), restingHR: d.restingHR, hrvMs: d.hrvMs)
        }
        return .init(
            daysBack: days,
            daily: daily,
            weighIns: wi.map { .init(date: $0.date, weightKg: $0.weightKg, bodyFatPct: $0.bodyFatPct) },
            waist: ws.map { .init(date: $0.date, cm: $0.cm) },
            bloodPressure: bps.map { .init(date: $0.date, systolic: $0.systolic, diastolic: $0.diastolic) },
            workouts: wos.map {
                .init(id: $0.id, activity: WatchWorkoutImporter.name(for: $0.activityType),
                      start: $0.start, end: $0.end, durationMin: $0.durationMin,
                      activeKcal: $0.activeKcal, avgHeartRate: $0.avgHeartRate,
                      maxHeartRate: $0.maxHeartRate, source: $0.sourceName)
            },
            sleepNights: sleepNights)
    }

    // MARK: - Codificación

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        // ISO 8601 con la zona local (no UTC): el día se lee directamente.
        e.dateEncodingStrategy = .custom { date, encoder in
            var c = encoder.singleValueContainer()
            try c.encode(isoFormatter.string(from: date))
        }
        return e
    }()

    private static let isoFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        f.timeZone = .current
        return f
    }()
}
