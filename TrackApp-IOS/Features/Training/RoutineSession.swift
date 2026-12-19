//
//  RoutineSession.swift
//  TrackApp-IOS
//
//  Sesión en curso de una rutina predefinida: series hechas (reps o segundos),
//  cronómetro de trabajo, cambio de lado y descanso con pitidos, y el guardado
//  final como Workout. Vive en TrainingView para no perderse al salir de la pantalla
//  y se copia a disco con cada serie (RoutineBackup) por si la app se cierra.
//

import AVFoundation
import Foundation
import Observation
import SwiftData
import UIKit

@Observable
final class RoutineSession {
    let routine: PresetRoutine
    /// Cualquier cambio (serie hecha, deshecha, RIR, reinicio) actualiza la copia en disco.
    private(set) var logs: [String: [SetLog]] = [:] { didSet { backUp() } }
    /// Valor elegido en el selector de cada ejercicio (reps o segundos).
    var picked: [String: Int] = [:]
    /// Peso elegido (kg por mancuerna) en los ejercicios con peso.
    var pickedWeight: [String: Double] = [:]
    /// Último peso de trabajo guardado en el historial, por nombre del banco.
    private var lastWeights: [String: Double] = [:]
    /// Ejercicios corporales en su versión con peso. No se borra al reiniciar.
    var weightedOn: Set<String> = []
    private(set) var timer: PhaseTimer?
    private(set) var startedAt: Date?
    private var lastSetAt: Date?
    private(set) var isSaving = false
    /// Texto del aviso al terminar (guardado o error).
    var finishMessage: String?

    /// Historial de cada ejercicio de la rutina (por id del ejercicio), para el objetivo de hoy.
    private(set) var history: [String: [ExerciseProgression.Session]] = [:]
    /// Músculos de cada ejercicio: los del banco o, si aún no está en él, los de la rutina.
    private(set) var muscles: [String: [MuscleShare]] = [:]
    /// Variantes del escalón siguiente de cada ejercicio (escaleras de habilidad).
    private(set) var nextStep: [String: [GymExercise]] = [:]
    /// Sitio donde entrenas (su material redondea los pesos) y si es semana de descarga.
    private(set) var place: GymPlace?
    private(set) var deloadWeek = false

    /// Segundos de cada lado en la serie cronometrada en curso.
    private var sideSeconds: [Int] = []

    static let prepareSeconds = 5
    /// Menos que esto al pulsar «Terminar» en un aguante es un toque sin querer.
    static let minHoldSeconds = 5
    /// Retraso máximo (s) que la fase siguiente recupera empezando donde acabó la anterior.
    static let maxCatchUp: TimeInterval = 3

    enum Phase: Equatable {
        case prepare(String)
        case work(String, side: Int)
        case switchSide(String)
        case rest(next: String)
    }

    struct PhaseTimer: Equatable {
        let id = UUID()
        let phase: Phase
        let start: Date
        let end: Date
        var total: Int { Int(end.timeIntervalSince(start).rounded()) }

        init(_ phase: Phase, seconds: Int, from start: Date = .now) {
            self.phase = phase
            self.start = start
            self.end = start.addingTimeInterval(TimeInterval(seconds))
        }
    }

    init(routine: PresetRoutine) {
        self.routine = routine
        weightedOn = Set(routine.exercises.filter(\.startWeighted).map(\.id))
        guard let saved = RoutineBackup.load(routine.id, exercises: routine.exercises.map(\.id)) else { return }
        logs = saved.logs
        pickedWeight = saved.pickedWeight
        weightedOn = saved.weightedOn
        startedAt = saved.startedAt
        lastSetAt = saved.lastSetAt
    }

    private func backUp() {
        RoutineBackup(logs: logs, pickedWeight: pickedWeight, weightedOn: weightedOn,
                      startedAt: startedAt, lastSetAt: lastSetAt).save(routine.id)
    }

    var hasLogs: Bool { logs.values.contains { !$0.isEmpty } }

    func done(_ ex: PresetRoutine.Exercise) -> [SetLog] { logs[ex.id] ?? [] }

    func isFinished(_ ex: PresetRoutine.Exercise) -> Bool { done(ex).count >= ex.sets }

    /// Hay un cronómetro de trabajo (preparación, aguante o cambio de lado) en marcha.
    var isTiming: Bool {
        guard let phase = timer?.phase else { return false }
        if case .rest = phase { return false }
        return true
    }

    /// Valor del selector: lo elegido, si no lo de la última serie, si no el mínimo del rango.
    func value(_ ex: PresetRoutine.Exercise) -> Int {
        if let v = picked[ex.id] { return v }
        let last = done(ex).last
        switch ex.target {
        case .reps where ex.ladder && ex.ladderNoRest:
            // Escalera seguida: las reps de lo que queda de la escalera (25 si empieza).
            return remainingTramos(ex).reduce(0, +)
        case .reps where ex.ladder:
            return SetMethods.ladderPattern[done(ex).count % SetMethods.ladderPattern.count]
        case .reps(let r):
            // Lo de la serie anterior; si no, lo que hiciste en esa serie la última vez.
            let previous = history[ex.id]?.last?.sets.compactMap(\.reps).dropFirst(done(ex).count).first
            return last?.reps ?? max(previous ?? r.lowerBound, r.lowerBound)
        case .seconds(let r):
            // Una serie corta (parada sin querer) no marca la duración de la siguiente.
            if let s = last?.seconds, s >= r.lowerBound { return s }
            return target(ex)?.holdSeconds ?? r.lowerBound
        }
    }

    /// Carga el historial de cada ejercicio para calcular el objetivo de hoy.
    func loadHistory(context: ModelContext, prefs: TrainingPreferences) {
        place = prefs.activePlace
        deloadWeek = DeloadAdvisor.isDeloadWeek(.now, deloadWeekStart: prefs.deloadWeekStart)
        let all = (try? context.fetch(FetchDescriptor<GymExercise>())) ?? []
        for ex in routine.exercises {
            let bank = try? WorkoutDraft.exactName(ex.bank.name, context: context)
            muscles[ex.id] = bank.map(\.involvement).flatMap { $0.isEmpty ? nil : $0 } ?? ex.bank.muscles
            guard !routine.isWarmup(ex.id), let bank else { continue }
            history[ex.id] = TrainingHistory.sessions(exerciseID: bank.id, context: context)
                .filter { s in s.sets.allSatisfy { ($0.weightKg ?? 0) <= maxKg(ex) } }
            nextStep[ex.id] = TrainingHistory.nextStep(seedID: bank.seedID, bank: all, place: place)
        }
    }

    /// Tope de carga de la versión con peso (los ejercicios con mancuerna no tienen).
    private func maxKg(_ ex: PresetRoutine.Exercise) -> Double {
        ex.usesWeight ? .infinity : ex.weighted?.maxKg ?? .infinity
    }

    /// Pesos que se pueden montar en el sitio para ese ejercicio.
    func grid(_ ex: PresetRoutine.Exercise) -> [Double]? {
        if ex.oneHand, let place { return place.singleHandWeights }
        // `usesWeight` = kg por mancuerna, aunque el ejercicio del banco diga otro equipo.
        return LoadGrid.weights(equipment: ex.usesWeight ? .mancuernas : ex.bank.equipment, exerciseID: nil,
                                isBodyweight: !ex.usesWeight && ex.weighted != nil, at: place)?
            .filter { $0 <= maxKg(ex) }
    }

    /// Objetivo de hoy (nil en el calentamiento o sin historial cargado).
    func target(_ ex: PresetRoutine.Exercise) -> ExerciseProgression.Target? {
        guard !routine.isWarmup(ex.id), let sessions = history[ex.id] else { return nil }
        let range: ClosedRange<Int>
        switch ex.target {
        case .reps(let r): range = r
        case .seconds(let r): range = r
        }
        var t = ExerciseProgression.next(history: sessions.filter { !$0.isTest },
                                         rule: .init(repMin: range.lowerBound, repMax: range.upperBound, sets: ex.sets),
                                         grid: usesWeight(ex) ? grid(ex) : nil, increment: 2.5, deloadWeek: deloadWeek)
        // Primera escalera tras series normales: el peso de esas series, montado en escalera.
        if ex.ladder, t.method != .escalera {
            t.method = .escalera
            t.sets = ex.sets / SetMethods.ladderPattern.count
        }
        // La tarjeta dice lo mismo que el interruptor «Con peso».
        if ex.weighted != nil, !ex.usesWeight {
            if !usesWeight(ex) {
                t.weightKg = nil
                t.lightWeightKg = nil
                t.heavySets = nil
            } else if t.weightKg == nil {
                t.weightKg = startWeight(ex)
            }
        }
        return t
    }

    /// Sube o baja el peso al siguiente que se puede montar en el sitio.
    func stepWeight(_ ex: PresetRoutine.Exercise, up: Bool) {
        let kg = weight(ex)
        pickedWeight[ex.id] = LoadGrid.step(kg, up: up, grid: grid(ex), increment: 2.5) ?? kg
    }

    func canStepWeight(_ ex: PresetRoutine.Exercise, up: Bool) -> Bool {
        LoadGrid.step(weight(ex), up: up, grid: grid(ex), increment: 2.5) != nil
    }

    /// Reps en reserva de la última serie hecha.
    func setRIR(_ ex: PresetRoutine.Exercise, _ rir: Int?) {
        guard var list = logs[ex.id], !list.isEmpty else { return }
        list[list.count - 1].rir = rir
        logs[ex.id] = list
    }

    /// Se apunta peso: ejercicios con mancuerna, o corporales con la opción de peso activada.
    func usesWeight(_ ex: PresetRoutine.Exercise) -> Bool {
        ex.usesWeight || (ex.weighted != nil && weightedOn.contains(ex.id))
    }

    /// Peso del selector: lo elegido; si hoy toca subir serie a serie, el de esa serie;
    /// si no, lo de la serie anterior, el objetivo de hoy o lo del último entreno.
    func weight(_ ex: PresetRoutine.Exercise) -> Double {
        if let picked = pickedWeight[ex.id] { return picked }
        let t = usesWeight(ex) ? target(ex) : nil
        if let t, t.heavySets != nil, let w = t.weight(forSet: done(ex).count) { return w }
        return done(ex).last?.weightKg ?? t?.weightKg ?? startWeight(ex)
    }

    /// Sin objetivo con peso: el último que usaste o el más ligero con sentido, desde 2,5 kg
    /// (la barra vacía de la mancuerna pesa 0,5).
    private func startWeight(_ ex: PresetRoutine.Exercise) -> Double {
        lastWeights[ex.bank.name] ?? grid(ex)?.first { $0 >= 2.5 } ?? 5
    }

    /// Carga el último peso usado en cada ejercicio, para empezar donde lo dejaste.
    func loadLastWeights(context: ModelContext) {
        let names = routine.exercises.filter { $0.usesWeight || $0.weighted != nil }.map(\.bank.name)
        guard !names.isEmpty, lastWeights.isEmpty else { return }
        var descriptor = FetchDescriptor<WorkoutSetEntry>(
            predicate: #Predicate { names.contains($0.exerciseName) && $0.weightKg != nil && !$0.isWarmup },
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        descriptor.fetchLimit = 200
        let caps = Dictionary(routine.exercises.map { ($0.bank.name, maxKg($0)) }, uniquingKeysWith: max)
        for set in (try? context.fetch(descriptor)) ?? []
        where lastWeights[set.exerciseName] == nil && (set.weightKg ?? 0) <= caps[set.exerciseName] ?? .infinity {
            lastWeights[set.exerciseName] = set.weightKg
        }
    }

    // MARK: - Acciones

    /// Serie por repeticiones hecha. En la escalera seguida, la escalera entera: un
    /// registro por tramo (los que no salieron, con 0, para no descuadrar la siguiente).
    func logReps(_ ex: PresetRoutine.Exercise, context: ModelContext) {
        startedAt = startedAt ?? .now
        let kg = usesWeight(ex) ? weight(ex) : nil
        if ex.ladder && ex.ladderNoRest {
            for reps in LadderSplit.split(value(ex), into: remainingTramos(ex)) {
                append(ex, SetLog(reps: reps, weightKg: kg))
            }
        } else {
            append(ex, SetLog(reps: value(ex), weightKg: kg))
        }
        afterSet(ex, context: context)
    }

    /// Tramos que faltan de la escalera en curso (3-4-5-6-7 al empezarla).
    private func remainingTramos(_ ex: PresetRoutine.Exercise) -> [Int] {
        let pattern = SetMethods.ladderPattern
        return Array(pattern[(done(ex).count % pattern.count)...])
    }

    /// Arranca una serie cronometrada: 5 s para colocarse y luego el aguante.
    func startTimed(_ ex: PresetRoutine.Exercise) {
        startedAt = startedAt ?? .now
        sideSeconds = []
        timer = PhaseTimer(.prepare(ex.id), seconds: Self.prepareSeconds)
    }

    /// Quita la última serie de ese ejercicio (en la escalera seguida, la escalera entera).
    func undoLast(_ ex: PresetRoutine.Exercise) {
        guard var list = logs[ex.id], !list.isEmpty else { return }
        list.removeLast()
        if ex.ladder && ex.ladderNoRest {
            while list.count % SetMethods.ladderPattern.count != 0 { list.removeLast() }
        }
        logs[ex.id] = list
    }

    /// "Saltar" o "Terminar": en un aguante apunta lo que llevas; el resto pasa de fase.
    func skip(context: ModelContext) {
        guard let t = timer else { return }
        let elapsed = Int(Date.now.timeIntervalSince(t.start).rounded())
        if case .work = t.phase {
            // Parar en los primeros segundos es un toque sin querer: no se apunta la serie.
            guard elapsed >= Self.minHoldSeconds else {
                timer = nil
                sideSeconds = []
                return
            }
            advance(from: t, elapsed: min(elapsed, t.total), context: context)
        } else {
            advance(from: t, elapsed: t.total, context: context)
        }
    }

    func reset() {
        logs = [:]
        picked = [:]
        pickedWeight = [:]
        timer = nil
        startedAt = nil
        lastSetAt = nil
        sideSeconds = []
    }

    // MARK: - Cronómetro

    /// Pitido corto en los últimos 5 s y largo al llegar a 0. Lo lanza la vista con `.task(id:)`.
    func run(context: ModelContext) async {
        guard let t = timer else { return }
        for mark in (1...5).reversed() where mark <= t.total {
            let at = t.end.addingTimeInterval(-TimeInterval(mark))
            guard await sleep(until: at), timer?.id == t.id else { return }
            // Al volver a la pantalla tarde, no se recuperan los pitidos pasados.
            if at.timeIntervalSinceNow > -0.5 { Beeper.tick() }
        }
        guard await sleep(until: t.end), timer?.id == t.id else { return }
        Beeper.done()
        // Si el hilo principal se retrasó un momento, la fase siguiente empieza donde
        // acabó esta: el retraso no se acumula ni deja el reloj parado. Tras un rato
        // fuera de la app (bloqueo, otra app) empieza ahora, para no dar series por hechas.
        let late = Date.now.timeIntervalSince(t.end)
        advance(from: t, elapsed: t.total, start: late < Self.maxCatchUp ? t.end : .now, context: context)
    }

    private func sleep(until date: Date) async -> Bool {
        let wait = date.timeIntervalSinceNow
        if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
        return !Task.isCancelled
    }

    private func advance(from t: PhaseTimer, elapsed: Int, start: Date = .now, context: ModelContext) {
        switch t.phase {
        case .prepare(let id):
            guard let ex = routine.exercise(id) else { timer = nil; return }
            timer = PhaseTimer(.work(id, side: 1), seconds: value(ex), from: start)
        case .work(let id, let side):
            guard let ex = routine.exercise(id) else { timer = nil; return }
            sideSeconds.append(elapsed)
            if ex.perSide && side == 1 {
                timer = PhaseTimer(.switchSide(id), seconds: Self.prepareSeconds, from: start)
            } else {
                // Por lado se apunta el peor de los dos: lo que aguantaste en ambos.
                append(ex, SetLog(seconds: sideSeconds.min() ?? elapsed, weightKg: usesWeight(ex) ? weight(ex) : nil))
                sideSeconds = []
                afterSet(ex, start: start, context: context)
            }
        case .switchSide(let id):
            guard let ex = routine.exercise(id) else { timer = nil; return }
            timer = PhaseTimer(.work(id, side: 2), seconds: value(ex), from: start)
        case .rest:
            timer = nil
        }
    }

    private func append(_ ex: PresetRoutine.Exercise, _ log: SetLog) {
        lastSetAt = .now
        logs[ex.id, default: []].append(log)
        picked[ex.id] = nil
    }

    private func afterSet(_ ex: PresetRoutine.Exercise, start: Date = .now, context: ModelContext) {
        let count = done(ex).count
        if count >= ex.sets && ex.id == routine.exercises.last?.id {
            timer = nil
            Task { await finish(context: context) }
            return
        }
        guard ex.restSeconds > 0 else { timer = nil; return }
        let pattern = SetMethods.ladderPattern
        let next = count >= ex.sets ? routine.next(after: ex.id)?.name ?? "Terminar"
            : ex.ladder && ex.ladderNoRest ? "Escalera \(count / pattern.count + 1): 3-4-5-6-7 seguidas"
            : ex.ladder ? "Escalera \(count / pattern.count + 1): \(pattern[count % pattern.count]) reps"
            : "Serie \(count + 1) de \(ex.sets)"
        // Escalera: 15 s entre tramos y 2,5 min al acabar cada escalera.
        let rest = ex.ladder && count % pattern.count == 0 && count < ex.sets ? 150 : ex.restSeconds
        timer = PhaseTimer(.rest(next: next), seconds: rest, from: start)
    }

    // MARK: - Guardado

    /// Guarda lo hecho como Workout (se une a la sesión del Apple Watch si la hay) y reinicia.
    func finish(context: ModelContext) async {
        timer = nil
        guard hasLogs, !isSaving else { reset(); return }
        isSaving = true
        defer { isSaving = false }
        let start = startedAt ?? .now
        let minutes = RoutineBackup.minutes(start: start, lastSet: lastSetAt)
        // Trae antes el entreno del reloj si ya llegó, para rellenarlo en vez de duplicar.
        await WatchWorkoutImporter.sync(context: context)
        do {
            let draft = WorkoutDraft(name: routine.name, kind: .calistenia, date: start, durationMin: minutes)
            for ex in routine.exercises {
                guard let sets = logs[ex.id], !sets.isEmpty else { continue }
                let bank = try bankExercise(ex.bank, context: context)
                var entry = DraftExercise(bank: bank)
                let warmup = routine.isWarmup(ex.id)
                // Tramos de una escalera seguida que no salieron: no son series.
                entry.sets = sets.filter { !(ex.ladder && $0.reps == 0) }.map {
                    DraftSet(reps: $0.reps, weightKg: $0.weightKg, holdSeconds: $0.seconds,
                             isWarmup: warmup, rir: $0.rir, style: ex.ladder ? .escalera : .normal)
                }
                guard !entry.sets.isEmpty else { continue }
                draft.entries.append(entry)
            }
            let workSets = draft.entries.flatMap(\.sets).filter { !$0.isWarmup }.count
            // Solo se une a un entreno del reloj cercano: no a la clase de otra hora.
            let workout = try draft.save(context: context, watchMergeWindow: 3600)
            workout.name = routine.name
            try context.save()
            finishMessage = "Guardado en tu historial: \(workSets) serie\(workSets == 1 ? "" : "s") en \(minutes) min."
                + (workout.isFromWatch ? " Unido al entreno del Apple Watch." : "")
            // La próxima vez arranca con el peso de hoy.
            for ex in routine.exercises where !routine.isWarmup(ex.id) {
                if let w = logs[ex.id]?.last?.weightKg { lastWeights[ex.bank.name] = w }
            }
            reset()
        } catch {
            finishMessage = "No se pudo guardar: \(error.localizedDescription)"
        }
    }

    /// Ejercicio del banco por nombre; si no existe lo crea y lo guarda ya, para que
    /// dos entradas con el mismo nombre (bird dog) no creen dos ejercicios.
    private func bankExercise(_ ref: PresetRoutine.BankRef, context: ModelContext) throws -> GymExercise {
        if let found = try WorkoutDraft.exactName(ref.name, context: context) { return found }
        let created = GymExercise(name: ref.name, kind: .calistenia, involvement: ref.muscles,
                                  equipment: ref.equipment, isCompound: false)
        context.insert(created)
        try context.save()
        return created
    }
}

// MARK: - Sonido

/// Pitidos generados en memoria. Categoría `.playback`: suenan aunque el iPhone esté
/// en silencio, y `.mixWithOthers` no corta tu música.
enum Beeper {
    private static let tickPlayer = player(frequency: 880, duration: 0.12)
    private static let donePlayer = player(frequency: 1320, duration: 0.6)

    static func activate() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    static func deactivate() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    static func tick() { play(tickPlayer) }

    static func done() {
        play(donePlayer)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    private static func play(_ p: AVAudioPlayer?) {
        p?.currentTime = 0
        p?.play()
    }

    private static func player(frequency: Double, duration: Double) -> AVAudioPlayer? {
        let p = try? AVAudioPlayer(data: wav(frequency: frequency, duration: duration))
        p?.prepareToPlay()
        return p
    }

    /// WAV PCM 16 bit mono con 10 ms de entrada y salida para que no chasque.
    static func wav(frequency: Double, duration: Double, rate: Int = 44_100) -> Data {
        let n = Int(Double(rate) * duration)
        let fade = 0.01 * Double(rate)
        var pcm = Data(capacity: n * 2)
        for i in 0..<n {
            let envelope = min(1, Double(min(i, n - i)) / fade)
            let sample = sin(2 * .pi * frequency * Double(i) / Double(rate)) * envelope * 0.7
            withUnsafeBytes(of: Int16(sample * Double(Int16.max)).littleEndian) { pcm.append(contentsOf: $0) }
        }
        var d = Data()
        func text(_ s: String) { d.append(contentsOf: Array(s.utf8)) }
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        text("RIFF"); u32(UInt32(36 + pcm.count)); text("WAVE")
        text("fmt "); u32(16); u16(1); u16(1); u32(UInt32(rate)); u32(UInt32(rate * 2)); u16(2); u16(16)
        text("data"); u32(UInt32(pcm.count))
        d.append(pcm)
        return d
    }
}
