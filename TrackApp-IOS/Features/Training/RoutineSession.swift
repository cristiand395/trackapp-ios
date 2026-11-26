//
//  RoutineSession.swift
//  TrackApp-IOS
//
//  Sesión en curso de una rutina predefinida: series hechas (reps o segundos),
//  cronómetro de trabajo, cambio de lado y descanso con pitidos, y el guardado
//  final como Workout. Vive en TrainingView para no perderse al salir de la pantalla.
//

import AVFoundation
import Foundation
import Observation
import SwiftData
import UIKit

struct SetLog: Equatable {
    var reps: Int?
    var seconds: Int?
    var weightKg: Double?
}

@Observable
final class RoutineSession {
    let routine: PresetRoutine
    private(set) var logs: [String: [SetLog]] = [:]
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
    private(set) var isSaving = false
    /// Texto del aviso al terminar (guardado o error).
    var finishMessage: String?

    /// Segundos de cada lado en la serie cronometrada en curso.
    private var sideSeconds: [Int] = []

    static let prepareSeconds = 5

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

    init(routine: PresetRoutine) { self.routine = routine }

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
        case .reps(let r): return last?.reps ?? r.lowerBound
        case .seconds(let r): return last?.seconds ?? r.lowerBound
        }
    }

    /// Se apunta peso: ejercicios con mancuerna, o corporales con la opción de peso activada.
    func usesWeight(_ ex: PresetRoutine.Exercise) -> Bool {
        ex.usesWeight || (ex.weighted != nil && weightedOn.contains(ex.id))
    }

    /// Peso del selector: lo elegido, si no lo de la última serie, si no lo del último entreno.
    func weight(_ ex: PresetRoutine.Exercise) -> Double {
        pickedWeight[ex.id] ?? done(ex).last?.weightKg ?? lastWeights[ex.bank.name] ?? 5
    }

    /// Carga el último peso usado en cada ejercicio, para empezar donde lo dejaste.
    func loadLastWeights(context: ModelContext) {
        let names = routine.exercises.filter { $0.usesWeight || $0.weighted != nil }.map(\.bank.name)
        guard !names.isEmpty, lastWeights.isEmpty else { return }
        var descriptor = FetchDescriptor<WorkoutSetEntry>(
            predicate: #Predicate { names.contains($0.exerciseName) && $0.weightKg != nil && !$0.isWarmup },
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        descriptor.fetchLimit = 200
        for set in (try? context.fetch(descriptor)) ?? [] where lastWeights[set.exerciseName] == nil {
            lastWeights[set.exerciseName] = set.weightKg
        }
    }

    // MARK: - Acciones

    /// Serie por repeticiones hecha.
    func logReps(_ ex: PresetRoutine.Exercise, context: ModelContext) {
        startedAt = startedAt ?? .now
        append(ex, SetLog(reps: value(ex), weightKg: usesWeight(ex) ? weight(ex) : nil))
        afterSet(ex, context: context)
    }

    /// Arranca una serie cronometrada: 5 s para colocarse y luego el aguante.
    func startTimed(_ ex: PresetRoutine.Exercise) {
        startedAt = startedAt ?? .now
        sideSeconds = []
        timer = PhaseTimer(.prepare(ex.id), seconds: Self.prepareSeconds)
    }

    /// Quita la última serie de ese ejercicio.
    func undoLast(_ ex: PresetRoutine.Exercise) {
        guard var list = logs[ex.id], !list.isEmpty else { return }
        list.removeLast()
        logs[ex.id] = list
    }

    /// "Saltar" o "Terminar": en un aguante apunta lo que llevas; el resto pasa de fase.
    func skip(context: ModelContext) {
        guard let t = timer else { return }
        let elapsed = Int(Date.now.timeIntervalSince(t.start).rounded())
        if case .work = t.phase {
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
        advance(from: t, elapsed: t.total, context: context)
    }

    private func sleep(until date: Date) async -> Bool {
        let wait = date.timeIntervalSinceNow
        if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
        return !Task.isCancelled
    }

    private func advance(from t: PhaseTimer, elapsed: Int, context: ModelContext) {
        switch t.phase {
        case .prepare(let id):
            guard let ex = routine.exercise(id) else { timer = nil; return }
            timer = PhaseTimer(.work(id, side: 1), seconds: value(ex))
        case .work(let id, let side):
            guard let ex = routine.exercise(id) else { timer = nil; return }
            sideSeconds.append(elapsed)
            if ex.perSide && side == 1 {
                timer = PhaseTimer(.switchSide(id), seconds: Self.prepareSeconds)
            } else {
                // Por lado se apunta el peor de los dos: lo que aguantaste en ambos.
                append(ex, SetLog(seconds: sideSeconds.min() ?? elapsed, weightKg: usesWeight(ex) ? weight(ex) : nil))
                sideSeconds = []
                afterSet(ex, context: context)
            }
        case .switchSide(let id):
            guard let ex = routine.exercise(id) else { timer = nil; return }
            timer = PhaseTimer(.work(id, side: 2), seconds: value(ex))
        case .rest:
            timer = nil
        }
    }

    private func append(_ ex: PresetRoutine.Exercise, _ log: SetLog) {
        logs[ex.id, default: []].append(log)
        picked[ex.id] = nil
    }

    private func afterSet(_ ex: PresetRoutine.Exercise, context: ModelContext) {
        let count = done(ex).count
        if count >= ex.sets && ex.id == routine.exercises.last?.id {
            timer = nil
            Task { await finish(context: context) }
            return
        }
        guard ex.restSeconds > 0 else { timer = nil; return }
        let next = count < ex.sets ? "Serie \(count + 1) de \(ex.sets)"
            : routine.next(after: ex.id)?.name ?? "Terminar"
        timer = PhaseTimer(.rest(next: next), seconds: ex.restSeconds)
    }

    // MARK: - Guardado

    /// Guarda lo hecho como Workout (se une a la sesión del Apple Watch si la hay) y reinicia.
    func finish(context: ModelContext) async {
        timer = nil
        guard hasLogs, !isSaving else { reset(); return }
        isSaving = true
        defer { isSaving = false }
        let start = startedAt ?? .now
        let minutes = max(1, Int(Date.now.timeIntervalSince(start) / 60))
        // Trae antes el entreno del reloj si ya llegó, para rellenarlo en vez de duplicar.
        await WatchWorkoutImporter.sync(context: context)
        do {
            let draft = WorkoutDraft(name: routine.name, kind: .calistenia, date: start, durationMin: minutes)
            for ex in routine.exercises {
                guard let sets = logs[ex.id], !sets.isEmpty else { continue }
                let bank = try bankExercise(ex.bank, context: context)
                var entry = DraftExercise(bank: bank)
                let warmup = routine.isWarmup(ex.id)
                entry.sets = sets.map { DraftSet(reps: $0.reps, weightKg: $0.weightKg, holdSeconds: $0.seconds, isWarmup: warmup) }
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
