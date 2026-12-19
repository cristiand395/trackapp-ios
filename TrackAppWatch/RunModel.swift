//
//  RunModel.swift
//  TrackAppWatch
//
//  Recorrido de una rutina en el reloj: serie a serie según RoutineRun (A1, A2,
//  descanso de la ronda…), resumen al acabar cada bloque, elegir el siguiente
//  (o saltar a otro si la máquina está ocupada) y el RIR de cada serie.
//

import Foundation
import Observation

@Observable
final class RunModel {
    enum Phase: Equatable {
        case set
        case rest(until: Date, total: Int)
        case blockDone
        case finished
    }

    let routine: SavedRoutine
    let blocks: [SavedRoutine.Block]
    let defaultRest: Int

    private(set) var phase: Phase = .set
    private(set) var blockIndex = 0
    private(set) var stepIndex = 0
    private(set) var done: Set<Int> = []
    /// Series hechas, en orden, con su etiqueta (A1, B…).
    private(set) var results: [WatchSessionResult.SetResult] = []
    private(set) var tags: [String] = []
    /// Series de trabajo sin RIR apuntado (índices de `results`).
    private(set) var pendingRIR: [Int] = []

    /// Lo que se edita con la corona: reps (o segundos) y el peso (índice en `weightOptions`).
    var reps: Double = 10
    var weightIndex: Double = 0
    var editingWeight = false
    private(set) var weightOptions: [Double] = []

    /// Escalera automática: cuándo empezó la serie en curso (nil = se marca a mano).
    private(set) var autoStart: Date?
    @ObservationIgnored private var autoRepSeconds = 0

    /// Escalera automática: cuándo se da por hecha sola la serie en curso. Sigue a las reps
    /// de la corona: subir de 3 a 7 reps alarga la cuenta atrás.
    var autoUntil: Date? {
        autoStart.map { $0.addingTimeInterval(Double(max(1, Int(reps.rounded())) * autoRepSeconds)) }
    }

    @ObservationIgnored private var restStartedAt: Date?
    @ObservationIgnored private var beforeFinish: Phase?

    init(routine: SavedRoutine, defaultRest: Int) {
        self.routine = routine
        self.blocks = routine.blocks
        self.defaultRest = defaultRest
        if blocks.isEmpty { phase = .finished } else { enter() }
    }

    var block: SavedRoutine.Block { blocks[blockIndex] }
    var steps: [RoutineRun.Step] { RoutineRun.steps(block, defaultRest: defaultRest) }

    /// Serie en curso.
    var current: (item: SavedRoutine.Item, index: Int, round: Int)? {
        guard phase == .set, steps.indices.contains(stepIndex),
              case let .set(i, r) = steps[stepIndex] else { return nil }
        return (block.items[i], i, r)
    }

    /// La serie que viene después del descanso.
    var nextSet: (tag: String, name: String)? {
        guard steps.indices.contains(stepIndex) else { return nil }
        for step in steps[stepIndex...] {
            if case let .set(i, _) = step { return (block.tag(i), block.items[i].name) }
        }
        return nil
    }

    var weight: Double? {
        guard !weightOptions.isEmpty else { return nil }
        return weightOptions[min(max(0, Int(weightIndex.rounded())), weightOptions.count - 1)]
    }

    var isHold: Bool { current?.item.plan?.holdSeconds != nil }

    /// Serie anterior del mismo ejercicio hoy: con ella se calcula el +/− de los números grandes.
    var previousSet: WatchSessionResult.SetResult? {
        guard let c = current, !c.item.isWarmup(round: c.round) else { return nil }
        return results.last { $0.exerciseID == c.item.exerciseID && $0.name == c.item.name && !$0.isWarmup }
    }

    var repsDelta: Int? {
        guard let p = previousSet, let before = isHold ? p.holdSeconds : p.reps else { return nil }
        return Int(reps.rounded()) - before
    }

    var weightDelta: Double? {
        guard let before = previousSet?.weightKg, let now = weight else { return nil }
        return now - before
    }

    /// Bloques que faltan, en el orden de la rutina.
    var remaining: [Int] { blocks.indices.filter { !done.contains($0) } }

    var workSetsDone: Int { results.filter { !$0.isWarmup }.count }

    // MARK: Acciones

    func completeSet() {
        guard let c = current else { return }
        let hold = c.item.plan?.holdSeconds != nil
        let value = Int(reps.rounded())
        let r = WatchSessionResult.SetResult(
            exerciseID: c.item.exerciseID, name: c.item.name,
            weightKg: weight.flatMap { $0 > 0 ? $0 : nil },
            reps: hold ? nil : value, holdSeconds: hold ? value : nil,
            isWarmup: c.item.isWarmup(round: c.round),
            group: block.isSuperset ? block.id : nil,
            plannedRest: block.rest(default: defaultRest),
            ladder: c.item.plan?.reps != nil ? true : nil)
        results.append(r)
        tags.append(block.tag(c.index))
        if !r.isWarmup { pendingRIR.append(results.count - 1) }
        stepIndex += 1
        enter()
    }

    func endRest() {
        guard case .rest = phase else { return }
        if let start = restStartedAt, !results.isEmpty {
            results[results.count - 1].restSeconds = Int(Date.now.timeIntervalSince(start).rounded())
        }
        restStartedAt = nil
        stepIndex += 1
        enter()
    }

    func addRest(_ seconds: Int) {
        guard case let .rest(until, total) = phase else { return }
        phase = .rest(until: until.addingTimeInterval(Double(seconds)), total: total + seconds)
    }

    func setRIR(_ index: Int, _ value: Int) {
        guard results.indices.contains(index) else { return }
        results[index].rir = value
        pendingRIR.removeAll { $0 == index }
    }

    func start(block index: Int) {
        guard blocks.indices.contains(index), !done.contains(index) else { return }
        blockIndex = index
        stepIndex = 0
        enter()
    }

    /// Deja el bloque a medias y pasa a elegir el siguiente.
    func skipBlock() {
        restStartedAt = nil
        finishBlock()
    }

    func finishEarly() {
        guard phase != .finished else { return }
        beforeFinish = phase
        phase = .finished
    }

    /// Vuelve de «Terminar» a donde estaba.
    func resume() {
        guard let before = beforeFinish else { return }
        beforeFinish = nil
        phase = before
    }

    var canResume: Bool { beforeFinish != nil }

    func result(start: Date, end: Date, healthKitID: UUID?, kcal: Int?, avgHR: Int?, maxHR: Int?) -> WatchSessionResult {
        WatchSessionResult(routineID: routine.id, name: routine.name, start: start, end: end,
                           healthKitID: healthKitID, activeKcal: kcal, avgHeartRate: avgHR, maxHeartRate: maxHR,
                           sets: results)
    }

    // MARK: Pasos

    private func enter() {
        autoStart = nil
        guard steps.indices.contains(stepIndex) else { finishBlock(); return }
        switch steps[stepIndex] {
        case let .set(i, r):
            phase = .set
            let item = block.items[i]
            preload(item, round: r)
            if let secs = item.plan?.autoRepSeconds, secs > 0, item.plan?.holdSeconds == nil, !item.isWarmup(round: r) {
                autoRepSeconds = secs
                autoStart = .now
            }
        case let .rest(seconds):
            restStartedAt = .now
            phase = .rest(until: .now.addingTimeInterval(Double(seconds)), total: seconds)
        }
    }

    private func finishBlock() {
        autoStart = nil
        done.insert(blockIndex)
        phase = remaining.isEmpty ? .finished : .blockDone
    }

    /// Reps y peso de partida: el objetivo de hoy; si cambiaste el peso en la serie
    /// anterior del mismo ejercicio, se queda el tuyo.
    private func preload(_ item: SavedRoutine.Item, round: Int) {
        let plan = item.plan
        let prev = results.last { $0.exerciseID == item.exerciseID && $0.name == item.name && !$0.isWarmup }
        let work = round - (item.warmup ? 1 : 0)
        if let hold = plan?.holdSeconds {
            reps = Double(prev?.holdSeconds ?? hold)
        } else if let ladder = plan?.reps, !ladder.isEmpty, work >= 0 {
            // Escalera: cada serie tiene sus reps; no se arrastran las de la anterior.
            reps = Double(ladder[min(work, ladder.count - 1)])
        } else {
            reps = Double(prev?.reps ?? plan?.repMax ?? 10)
        }
        editingWeight = false
        guard plan?.usesWeight ?? true else { weightOptions = []; return }
        let step = max(0.25, plan?.step ?? 2.5)
        if let grid = plan?.grid, !grid.isEmpty {
            weightOptions = grid
        } else {
            weightOptions = stride(from: 0.0, through: 300, by: step).map { $0 }
        }
        let planned = plan?.weight(forSet: max(0, work))
        var target: Double?
        if item.isWarmup(round: round) {
            target = planned.map { $0 / 2 }
        } else if let prev, prev.weightKg != plan?.weight(forSet: work - 1) {
            target = prev.weightKg
        } else {
            target = planned ?? prev?.weightKg
        }
        weightIndex = Double(nearest(target ?? 0))
    }

    /// Pone un peso concreto (p. ej. el 85 % del RM) en la serie en curso.
    func setWeight(_ kg: Double) {
        guard !weightOptions.isEmpty else { return }
        weightIndex = Double(nearest(kg))
        editingWeight = true
    }

    private func nearest(_ kg: Double) -> Int {
        weightOptions.indices.min { abs(weightOptions[$0] - kg) < abs(weightOptions[$1] - kg) } ?? 0
    }
}
