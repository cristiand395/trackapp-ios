//
//  WatchLink.swift
//  TrackApp-IOS
//
//  Enlace con la app del Apple Watch (WatchConnectivity):
//  - manda las rutinas guardadas con el objetivo de hoy de cada ejercicio
//    (applicationContext: el reloj se queda la última copia y entrena sin iPhone);
//  - recibe las sesiones hechas en el reloj (transferUserInfo: el sistema las
//    guarda en cola hasta que el iPhone las recoge) y las guarda como entrenos;
//  - compara el build del reloj con el que lleva dentro la app del iPhone y
//    avisa si el reloj quedó desactualizado (tools/watch-stamp.sh).
//

import CryptoKit
import Foundation
import Observation
import SwiftData
import WatchConnectivity

@Observable
final class WatchLink: NSObject {
    static let shared = WatchLink()

    /// Qué falta para que el reloj reciba las rutinas; nil = todo listo.
    private(set) var watchProblem: String? = "Conectando con el reloj…"
    /// Reloj emparejado y con TrackApp instalada.
    var watchReady: Bool { watchProblem == nil }

    /// Build que mandó el reloj la última vez que se abrió TrackApp en él.
    private(set) var reportedWatchBuild = UserDefaults.standard.string(forKey: WatchLink.reportedBuildKey)
    /// El reloj tiene otro código que el que va dentro de esta app del iPhone.
    var watchOutdated: Bool {
        watchReady && WatchMessage.watchIsOutdated(expected: Self.expectedWatchBuild, reported: reportedWatchBuild)
    }

    /// Build de la app del reloj que va dentro de la del iPhone (la que debería tener el reloj).
    static let expectedWatchBuild: String? = {
        let embedded = Bundle(url: Bundle.main.bundleURL.appending(path: "Watch/TrackAppWatch.app"))
        return (embedded ?? Bundle.main).object(forInfoDictionaryKey: "CFBundleVersion") as? String
    }()

    @ObservationIgnored private var context: ModelContext?
    @ObservationIgnored private var settings: AppSettings?
    @ObservationIgnored private var publishTask: Task<Void, Never>?
    @ObservationIgnored private var saveObserver: NSObjectProtocol?

    private static let pendingKey = "watch.pendingResults"
    private static let importedKey = "watch.importedResults"
    private static let reportedBuildKey = "watch.reportedBuild"

    /// Pronto al arrancar (AppDelegate): así el sistema entrega lo que esperaba en cola.
    func activate() {
        guard WCSession.isSupported(), WCSession.default.delegate == nil else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func start(context: ModelContext, settings: AppSettings) {
        self.context = context
        self.settings = settings
        activate()
        importPending()
        publish()
        // Cada entreno guardado cambia el objetivo de hoy: se reenvía.
        if saveObserver == nil {
            saveObserver = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: nil,
                                                                  queue: .main) { [weak self] note in
                // Solo si cambian entrenos o ejercicios: recalcular los objetivos pesa en el hilo principal.
                let keys: [ModelContext.NotificationKey] = [.insertedIdentifiers, .updatedIdentifiers, .deletedIdentifiers]
                let ids = keys.flatMap { note.userInfo?[$0.rawValue] as? [PersistentIdentifier] ?? [] }
                // Sin detalle de qué cambió (no debería pasar): se reenvía por si acaso.
                guard ids.isEmpty || ids.contains(where: { ["Workout", "WorkoutSetEntry", "GymExercise"].contains($0.entityName) })
                else { return }
                MainActor.assumeIsolated { self?.publish() }
            }
        }
    }

    /// Manda las rutinas al reloj (los cambios seguidos se agrupan en un envío).
    func publish() {
        publishTask?.cancel()
        publishTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.sendNow()
        }
    }

    private func refreshState() {
        let s = WCSession.default
        watchProblem = s.activationState != .activated ? "Conectando con el reloj…"
            : !s.isPaired ? "El iPhone no ve ningún reloj emparejado"
            : !s.isWatchAppInstalled ? "El iPhone no ve TrackApp en el reloj"
            : nil
    }

    private func sendNow() {
        refreshState()
        guard watchReady, let context, let settings else { return }
        let prefs = settings.training
        let bank = (try? context.fetch(FetchDescriptor<GymExercise>())) ?? []
        let store = RoutineStore.shared
        let byName = Dictionary(bank.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        let plans = { (r: SavedRoutine) in Self.withPlans(r, bank: bank, context: context, prefs: prefs) }
        // La sesión del día primero; después las guiadas y las guardadas.
        let routines = (store.oneOff.map { [$0] } ?? []).map(plans)
            + GuidedRoutineStore.shared.routines.map { Self.watchRoutine($0, bank: byName, context: context, prefs: prefs) }
            + store.routines.map(plans)
        guard let data = WatchMessage.encode(routines) else { return }
        try? WCSession.default.updateApplicationContext([WatchMessage.routinesKey: data,
                                                         WatchMessage.defaultRestKey: prefs.restSeconds])
    }

    /// La rutina con el objetivo de hoy de cada ejercicio (el mismo que la tarjeta «Hoy»).
    static func withPlans(_ routine: SavedRoutine, bank: [GymExercise], context: ModelContext,
                          prefs: TrainingPreferences) -> SavedRoutine {
        var r = routine
        for i in r.items.indices {
            let item = r.items[i]
            guard let id = item.exerciseID, let ex = bank.first(where: { $0.id == id }) else { continue }
            let sessions = TrainingHistory.sessions(exerciseID: id, context: context)
            let grid = LoadGrid.weights(equipment: ex.equipment, exerciseID: id,
                                        isBodyweight: ex.kind == .calistenia, at: prefs.activePlace)
            let t = TrainingHistory.target(sessions: sessions, sets: item.sets, grid: grid,
                                           increment: ex.incrementKg, prefs: prefs)
            let range = t.reps ?? prefs.defaultRepRange
            let top = (sessions.last?.sets ?? [])
                .filter { ($0.reps ?? 0) > 0 || ($0.holdSeconds ?? 0) > 0 }
                .max { ($0.weightKg ?? 0, $0.reps ?? 0, $0.holdSeconds ?? 0) < ($1.weightKg ?? 0, $1.reps ?? 0, $1.holdSeconds ?? 0) }
            r.items[i].plan = SavedRoutine.Plan(
                weights: (0..<max(1, item.sets)).map { t.weight(forSet: $0) },
                repMin: range.lowerBound, repMax: range.upperBound,
                holdSeconds: t.holdSeconds,
                usesWeight: ex.kind != .calistenia || t.weightKg != nil,
                grid: (grid?.count ?? 0) <= 400 ? grid : nil,
                step: ex.incrementKg,
                hint: hint(t.kind),
                lastBest: top.map { .init(kg: $0.weightKg, reps: $0.reps, holdSeconds: $0.holdSeconds) },
                oneRM: ExerciseRecords.referenceRM(sessions)?.kg)
        }
        return r
    }

    /// Rutina guiada (escalera, series o tiempo) como rutina del reloj: un bloque por
    /// ejercicio, con el mismo peso de partida que propone la sesión del iPhone.
    static func watchRoutine(_ g: GuidedRoutine, bank: [String: GymExercise], context: ModelContext,
                             prefs: TrainingPreferences) -> SavedRoutine {
        let preset = g.preset(bank: bank, tips: GuidedRoutineStore.shared.tips)
        let session = RoutineSession(routine: preset)
        session.loadHistory(context: context, prefs: prefs)
        session.loadLastWeights(context: context)
        let pattern = SetMethods.ladderPattern
        let items = preset.exercises.map { ex -> SavedRoutine.Item in
            let warm = preset.isWarmup(ex.id)
            let range: ClosedRange<Int>
            var hold: Int?
            switch ex.target {
            case .reps(let r): range = r
            case .seconds(let r): range = r; hold = r.upperBound
            }
            let weighs = !warm && session.usesWeight(ex)
            let kg = weighs ? session.weight(ex) : nil
            let grid = session.grid(ex)
            let side = ex.perSide ? " por \(ex.sideName)" : ""
            // Escalera seguida: una serie del reloj por escalera (25 reps de un toque) y
            // 2,5 min entre escaleras; el reloj la apunta tramo a tramo (`tramos`).
            let nonStop = ex.ladder && ex.ladderNoRest
            let sets = nonStop ? max(1, ex.sets / pattern.count) : ex.sets
            let plan = SavedRoutine.Plan(
                weights: Array(repeating: kg, count: max(1, sets)),
                repMin: range.lowerBound, repMax: range.upperBound, holdSeconds: hold,
                usesWeight: ex.usesWeight || ex.weighted != nil,
                grid: (grid?.count ?? 0) <= 400 ? grid : nil,
                hint: warm ? "Calentamiento" : nonStop ? "Escalera seguida\(side)" : ex.ladder ? "Escalera\(side)"
                    : side.isEmpty ? nil : "Series\(side)",
                reps: nonStop ? Array(repeating: pattern.reduce(0, +), count: sets)
                    : ex.ladder ? (0..<ex.sets).map { pattern[$0 % pattern.count] } : nil,
                rests: nonStop ? Array(repeating: 150, count: sets)
                    : ex.ladder ? (0..<ex.sets).map { ($0 + 1) % pattern.count == 0 ? 150 : 15 } : nil,
                tramos: nonStop ? pattern : nil)
            return SavedRoutine.Item(exerciseID: bank[ex.bank.name]?.id, name: ex.name, sets: sets,
                                     restSeconds: ex.restSeconds, plan: plan, warmupOnly: warm ? true : nil)
        }
        return SavedRoutine(id: stableID(g.id), name: g.name, updatedAt: g.updatedAt, items: items)
    }

    /// UUID fijo a partir del id de texto de la rutina guiada (el reloj identifica las rutinas por UUID).
    private static func stableID(_ text: String) -> UUID {
        let h = Array(SHA256.hash(data: Data(text.utf8)))
        return UUID(uuid: (h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7],
                           h[8], h[9], h[10], h[11], h[12], h[13], h[14], h[15]))
    }

    private static func hint(_ kind: ExerciseProgression.Kind) -> String {
        switch kind {
        case .first: "Primera vez"
        case .increase: "Sube peso"
        case .hold: "Mismo peso"
        case .addHeavySet: "Una serie más pesada"
        case .deload: "Baja peso"
        case .harder: "Prueba la versión difícil"
        case .deloadWeek: "Semana de descarga"
        }
    }

    // MARK: Versión del reloj

    /// Guarda el build que mandó el reloj (el sistema conserva el último hasta que mande otro).
    fileprivate func receive(watchBuild: String?) {
        guard let watchBuild, watchBuild != reportedWatchBuild else { return }
        reportedWatchBuild = watchBuild
        UserDefaults.standard.set(watchBuild, forKey: Self.reportedBuildKey)
    }

    // MARK: Sesiones que llegan del reloj

    private func enqueue(_ data: Data) {
        var pending = UserDefaults.standard.array(forKey: Self.pendingKey) as? [Data] ?? []
        pending.append(data)
        UserDefaults.standard.set(pending, forKey: Self.pendingKey)
        importPending()
    }

    /// Guarda las sesiones en cola. Se quedan en la cola si falla el guardado.
    func importPending() {
        guard let context else { return }
        let pending = UserDefaults.standard.array(forKey: Self.pendingKey) as? [Data] ?? []
        guard !pending.isEmpty else { return }
        var imported = Set(UserDefaults.standard.stringArray(forKey: Self.importedKey) ?? [])
        var left: [Data] = []
        for data in pending {
            // Ilegible (el reloj tiene otra versión de Shared/): se queda en la cola,
            // que es la única copia; se importará al instalar la versión que la entienda.
            guard let r = WatchMessage.decode(WatchSessionResult.self, from: data) else {
                print("WatchLink: sesión del reloj ilegible; se conserva en la cola.")
                left.append(data)
                continue
            }
            if imported.contains(r.id.uuidString) { continue }
            do {
                try Self.save(r, context: context)
                imported.insert(r.id.uuidString)
                // La sesión del día ya está hecha: deja de estar en el reloj.
                if let today = RoutineStore.shared.oneOff, r.routineID == today.id { RoutineStore.shared.setOneOff(nil) }
            } catch {
                print("WatchLink: no se pudo guardar la sesión del reloj (\(error)).")
                left.append(data)
            }
        }
        UserDefaults.standard.set(left, forKey: Self.pendingKey)
        UserDefaults.standard.set(Array(imported), forKey: Self.importedKey)
    }

    /// La sesión del reloj como entreno con sus series. Si Salud ya la trajo
    /// (WatchWorkoutImporter), las series van dentro de esa sesión.
    static func save(_ r: WatchSessionResult, context: ModelContext) throws {
        let bank = try context.fetch(FetchDescriptor<GymExercise>())
        let entries: [DraftExercise] = r.byExercise.map { x in
            var e = bank.first { $0.id == x.exerciseID }.map(DraftExercise.init(bank:))
                ?? DraftExercise(name: x.name, kind: .pesas, involvement: [], sets: [])
            e.sets = x.sets.map { s in
                var d = DraftSet(reps: s.reps, weightKg: s.weightKg, holdSeconds: s.holdSeconds, isWarmup: s.isWarmup,
                                 restSeconds: s.restSeconds, rir: s.rir, plannedRest: s.group == nil ? s.plannedRest : nil)
                if s.ladder == true { d.style = .escalera }
                return d
            }
            e.supersetID = x.group
            return e
        }
        let draft = WorkoutDraft(name: r.name, kind: .fuerza, date: r.start, durationMin: r.durationMin, entries: entries)
        draft.restSeconds = r.groupRest
        if let hk = r.healthKitID {
            let from = r.start.addingTimeInterval(-86_400), to = r.start.addingTimeInterval(86_400)
            let near = try context.fetch(FetchDescriptor<Workout>(predicate: #Predicate { $0.date >= from && $0.date <= to }))
            if let w = near.first(where: { $0.healthKitID == hk }) {
                guard w.sets.isEmpty else { return }   // ya tiene series: no duplicar
                draft.editing = w
            }
        }
        let w = try draft.save(context: context, watchMergeWindow: 60)
        w.name = r.name
        w.durationMin = r.durationMin
        if w.healthKitID == nil { w.healthKitID = r.healthKitID }
        w.activeKcal = w.activeKcal ?? r.activeKcal
        w.avgHeartRate = w.avgHeartRate ?? r.avgHeartRate
        w.maxHeartRate = w.maxHeartRate ?? r.maxHeartRate
        if w.watchActivity == nil { w.watchActivity = "Fuerza" }
        try context.save()
    }
}

extension WatchLink: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                             error: Error?) {
        let build = session.receivedApplicationContext[WatchMessage.buildKey] as? String
        Task { @MainActor in
            self.receive(watchBuild: build)
            self.publish()
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let build = applicationContext[WatchMessage.buildKey] as? String
        Task { @MainActor in self.receive(watchBuild: build) }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    /// Cambio de reloj: se vuelve a activar con el nuevo.
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.publish() }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard let data = userInfo[WatchMessage.resultKey] as? Data else { return }
        Task { @MainActor in self.enqueue(data) }
    }
}
