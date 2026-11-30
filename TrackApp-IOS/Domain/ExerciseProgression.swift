//
//  ExerciseProgression.swift
//  TrackApp-IOS
//
//  Objetivo de la próxima sesión de un ejercicio, calculado siempre desde el
//  historial (no se guarda nada: corregir una serie mal apuntada cambia el
//  objetivo al momento). Doble progresión por un rango visible: reps hasta el
//  tope del rango y entonces el siguiente peso que se puede cargar en el sitio.
//  Leer la sesión con honestidad: una serie por debajo del mínimo es un fallo y
//  nunca sube el peso. Tres sesiones sin mejorar con el mismo peso proponen bajar.
//  Si el siguiente peso es un salto grande (mancuernas de casa de 5 en 5 kg), se
//  sube serie a serie: una serie pesada más cada sesión. Con el RIR apuntado en
//  todas las series se autoajusta: reps de sobra suben antes (o dos escalones),
//  y muy lejos del mínimo aun al fallo baja ya. Cada objetivo explica por qué. Puro.
//

import Foundation

enum ExerciseProgression {
    struct SetRecord: Equatable {
        var weightKg: Double?
        var reps: Int?
        var holdSeconds: Int?
        var rir: Int?
        var style: SetStyle = .normal
    }

    /// Series de trabajo (sin calentamiento) de una sesión, en orden.
    struct Session: Equatable {
        var date: Date
        var sets: [SetRecord]
        /// Toma de marcas: vale para récords y 1RM, no para calcular el objetivo.
        var isTest = false
    }

    /// Rango de reps (o de segundos en isométricos) y series previstas.
    struct Rule: Equatable {
        var repMin: Int
        var repMax: Int
        var sets: Int
    }

    enum Kind: Equatable {
        case first, increase, hold, addHeavySet, deload, harder, deloadWeek
    }

    struct Target: Equatable {
        var kind: Kind
        /// Peso de las series (o de las pesadas en un salto por series). nil = corporal o por elegir.
        var weightKg: Double?
        /// Salto por series: el resto se hace con este peso.
        var lightWeightKg: Double? = nil
        var heavySets: Int? = nil
        var reps: ClosedRange<Int>? = nil
        var holdSeconds: Int? = nil
        var sets: Int
        var method: SetStyle = .normal
        var reason: String

        /// Peso de la serie `index` (0 = primera de trabajo).
        func weight(forSet index: Int) -> Double? {
            if let heavy = heavySets, let light = lightWeightKg { return index < heavy ? weightKg : light }
            return weightKg
        }
    }

    /// Salto relativo a partir del cual se sube serie a serie (5 → 10 kg sí, 10 → 12 kg no).
    static let bigJump = 0.2

    static func next(history: [Session], rule: Rule, grid: [Double]?, increment: Double,
                     deloadWeek: Bool = false) -> Target {
        let sessions = history.filter { !$0.sets.isEmpty }
        let range = rule.repMin...max(rule.repMin, rule.repMax)
        guard let last = sessions.last else {
            return Target(kind: .first, weightKg: nil, reps: range, sets: rule.sets,
                          reason: "Primera vez: elige un peso con el que llegues a \(rule.repMax) con 1-2 reps de reserva.")
        }

        // Isométricos: segundos en vez de reps.
        let holds = last.sets.compactMap(\.holdSeconds)
        if !holds.isEmpty, last.sets.allSatisfy({ ($0.reps ?? 0) == 0 }) {
            return holdTarget(holds, rule: rule, deloadWeek: deloadWeek)
        }

        // Escalera: se sube cuando se completan las dos sin fallar un tramo.
        let ladder = last.sets.filter { $0.style == .escalera }
        if !ladder.isEmpty { return ladderTarget(ladder, grid: grid, increment: increment, deloadWeek: deloadWeek) }

        // Pirámide: manda la serie de la cima (8 reps).
        let pyramid = last.sets.filter { $0.style == .piramide && ($0.reps ?? 0) > 0 }
        if let peak = pyramid.compactMap(\.weightKg).max() {
            let peakReps = pyramid.filter { abs(($0.weightKg ?? 0) - peak) < 0.001 }.compactMap(\.reps).max() ?? 0
            if deloadWeek {
                return Target(kind: .deloadWeek, weightKg: peak, sets: 2, method: .piramide,
                              reason: "Semana de descarga: quita la serie de la cima y quédate en RIR 3.")
            }
            if peakReps >= 8, let next = LoadGrid.step(peak, up: true, grid: grid, increment: increment) {
                return Target(kind: .increase, weightKg: next, sets: 3, method: .piramide,
                              reason: "Cima de la pirámide con \(peakReps) reps y \(kg(peak)) kg: sube la cima a \(kg(next)) kg.")
            }
            return Target(kind: .hold, weightKg: peak, sets: 3, method: .piramide,
                          reason: "Repite la pirámide hasta hacer 8 reps en la cima con \(kg(peak)) kg.")
        }

        // Rest-pause y drop set: manda la serie principal; cada una cuenta como una serie.
        let method: SetStyle = last.sets.contains { $0.style == .restPause } ? .restPause
            : last.sets.contains { $0.style == .drop } ? .drop : .normal
        if method != .normal {
            let main = last.sets.filter { $0.style == .normal && ($0.reps ?? 0) > 0 }
            var target = next(history: sessions.dropLast() + [Session(date: last.date, sets: main)],
                              rule: Rule(repMin: rule.repMin, repMax: rule.repMax, sets: max(1, main.count)),
                              grid: grid, increment: increment, deloadWeek: deloadWeek)
            target.method = method
            return target
        }

        let work = last.sets.filter { $0.style == .normal && ($0.reps ?? 0) > 0 }
        guard !work.isEmpty else {
            return Target(kind: .first, weightKg: nil, reps: range, sets: rule.sets,
                          reason: "La última vez no apuntaste reps: apunta reps y peso para que pueda calcular el siguiente paso.")
        }
        let top = work.compactMap(\.weightKg).max() ?? 0

        if deloadWeek {
            return Target(kind: .deloadWeek, weightKg: top > 0 ? top : nil, reps: range,
                          sets: max(1, (rule.sets + 1) / 2),
                          reason: "Semana de descarga: mismo peso, la mitad de series y lejos del fallo (RIR 3).")
        }

        if top <= 0 { return bodyweightTarget(work, rule: rule, range: range) }

        let heavy = work.filter { ($0.weightKg ?? 0) >= top - 0.001 }
        let light = work.filter { ($0.weightKg ?? 0) < top - 0.001 }
        let easyNote = work.allSatisfy({ ($0.rir ?? 0) >= 4 }) && work.contains { $0.rir != nil }
            ? " Te sobraban 4 o más reps: acércate más al fallo (RIR 1-2)." : ""

        // Subiendo serie a serie: algunas con el peso nuevo y el resto con el anterior.
        if !light.isEmpty, heavy.count < rule.sets {
            let lightKg = light.compactMap(\.weightKg).max() ?? top
            if heavy.allSatisfy({ ($0.reps ?? 0) >= rule.repMin }) {
                // Pesadas lejos del fallo (RIR 3 o más en todas): dos series pesadas más de golpe.
                let easy = heavy.allSatisfy { ($0.rir ?? 0) >= 3 }
                let spare = easy ? " y te sobraban 3 o más reps" : ""
                let n = heavy.count + (easy ? 2 : 1)
                if n >= rule.sets {
                    return Target(kind: .increase, weightKg: top, reps: range, sets: rule.sets,
                                  reason: "Ya aguantas \(heavy.count) serie\(heavy.count == 1 ? "" : "s") con \(kg(top)) kg\(spare): hoy todas con \(kg(top)) kg.")
                }
                return Target(kind: .addHeavySet, weightKg: top, lightWeightKg: lightKg, heavySets: n, reps: range,
                              sets: rule.sets,
                              reason: "Llevas \(heavy.count) serie\(heavy.count == 1 ? "" : "s") con \(kg(top)) kg\(spare): hoy \(n) con \(kg(top)) kg y el resto con \(kg(lightKg)) kg.")
            }
            return Target(kind: .hold, weightKg: top, lightWeightKg: lightKg, heavySets: heavy.count, reps: range,
                          sets: rule.sets,
                          reason: "Con \(kg(top)) kg no llegaste a \(rule.repMin) reps: repite el mismo reparto.")
        }

        let counted = Array(heavy.prefix(rule.sets))
        let complete = counted.count >= rule.sets
        let hitTop = complete && counted.allSatisfy { ($0.reps ?? 0) >= rule.repMax }
        // Autoajuste por RIR: solo cuando apuntaste el RIR de todas las series.
        let rated = complete && counted.allSatisfy { $0.rir != nil }
        let easyTop = hitTop && rated && counted.allSatisfy { ($0.rir ?? 0) >= 3 }
        // Sin llegar al tope, pero con tantas reps en reserva que el tope sobraba por 2.
        let roomLeft = !hitTop && rated && counted.allSatisfy {
            ($0.reps ?? 0) >= rule.repMin && capacity($0) >= rule.repMax + 2
        }
        if hitTop || roomLeft {
            guard let next = LoadGrid.step(top, up: true, grid: grid, increment: increment) else {
                return Target(kind: .harder, weightKg: top, reps: rule.repMax...(rule.repMax + 4), sets: rule.sets,
                              reason: "Ya no hay más peso aquí: sube reps hasta \(rule.repMax + 4), alarga la bajada a 3-4 s o pasa a una variante más difícil.")
            }
            let did = hitTop ? "Hiciste \(rule.sets) × \(rule.repMax) con \(kg(top)) kg"
                : "Con \(kg(top)) kg hiciste \(repsAndRIR(counted)): te daba para más de \(rule.repMax)"
            let jump = (next - top) / top
            if jump > bigJump, rule.sets > 1 {
                return Target(kind: .addHeavySet, weightKg: next, lightWeightKg: top, heavySets: 1, reps: range,
                              sets: rule.sets,
                              reason: "\(did). El siguiente peso, \(kg(next)) kg, es un salto del \(Int((jump * 100).rounded())) %: haz la 1.ª serie con \(kg(next)) kg y el resto con \(kg(top)) kg; una serie pesada más cada sesión.")
            }
            if easyTop, let twoUp = LoadGrid.step(next, up: true, grid: grid, increment: increment),
               (twoUp - top) / top <= bigJump {
                return Target(kind: .increase, weightKg: twoUp, reps: range, sets: rule.sets,
                              reason: "\(did) y te sobraban 3 o más reps en todas: sube dos escalones, a \(kg(twoUp)) kg, y empieza en \(rule.repMin).")
            }
            return Target(kind: .increase, weightKg: next, reps: range, sets: rule.sets,
                          reason: "\(did): sube a \(kg(next)) kg y empieza en \(rule.repMin).")
        }

        // Muy lejos del mínimo aun yendo al fallo en la 1.ª serie: el peso es demasiado.
        if let firstSet = counted.first, let rir = firstSet.rir, capacity(firstSet) <= rule.repMin - 3,
           let lower = LoadGrid.step(top, up: false, grid: grid, increment: increment) {
            return Target(kind: .deload, weightKg: lower, reps: range, sets: rule.sets,
                          reason: "En la 1.ª serie hiciste \(firstSet.reps ?? 0) con RIR \(rir), lejos de \(rule.repMin): baja a \(kg(lower)) kg y sube reps desde ahí.")
        }

        if counted.allSatisfy({ ($0.reps ?? 0) >= rule.repMin }), counted.count >= rule.sets {
            let below = counted.compactMap(\.reps).filter { $0 < rule.repMax }
            return Target(kind: .hold, weightKg: top, reps: range, sets: rule.sets,
                          reason: "Mismo peso, \(kg(top)) kg. Busca +1 rep en las series por debajo de \(rule.repMax) (la última vez: \(below.map(String.init).joined(separator: ", "))).\(easyNote)")
        }

        if stalled(sessions, top: top, rule: rule),
           let lower = LoadGrid.step(top, up: false, grid: grid, increment: increment) {
            return Target(kind: .deload, weightKg: lower, reps: range, sets: rule.sets,
                          reason: "3 sesiones con \(kg(top)) kg sin mejorar: baja a \(kg(lower)) kg, llega a \(rule.repMax) reps y vuelve a subir.")
        }
        return Target(kind: .hold, weightKg: top, reps: range, sets: rule.sets,
                      reason: "Alguna serie se quedó por debajo de \(rule.repMin) o faltaron series: repite \(kg(top)) kg.\(easyNote)")
    }

    /// Tres sesiones seguidas con el mismo peso máximo y sin más reps totales que la primera.
    static func stalled(_ sessions: [Session], top: Double, rule: Rule) -> Bool {
        let recent = sessions.suffix(3)
        guard recent.count == 3 else { return false }
        let totals: [Int] = recent.compactMap { s in
            let work = s.sets.filter { $0.style == .normal && ($0.reps ?? 0) > 0 }
            guard let t = work.compactMap(\.weightKg).max(), abs(t - top) < 0.001 else { return nil }
            return work.filter { abs(($0.weightKg ?? 0) - top) < 0.001 }.compactMap(\.reps).reduce(0, +)
        }
        guard totals.count == 3 else { return false }
        return totals[2] <= totals[0]
    }

    /// Reps que habrían salido hasta el fallo: hechas más las de reserva («4+» cuenta 4).
    static func capacity(_ s: SetRecord) -> Int { (s.reps ?? 0) + (s.rir ?? 0) }

    /// «10, 10, 9 con RIR 4, 4, 3».
    static func repsAndRIR(_ sets: [SetRecord]) -> String {
        sets.map { String($0.reps ?? 0) }.joined(separator: ", ") + " con RIR "
            + sets.map { $0.rir.map { $0 >= 4 ? "4+" : String($0) } ?? "?" }.joined(separator: ", ")
    }

    private static func bodyweightTarget(_ work: [SetRecord], rule: Rule, range: ClosedRange<Int>) -> Target {
        let reps = work.compactMap(\.reps)
        let counted = Array(work.prefix(rule.sets))
        if counted.count >= rule.sets, counted.allSatisfy({ ($0.reps ?? 0) >= rule.repMax }) {
            return Target(kind: .harder, weightKg: nil, reps: range, sets: rule.sets,
                          reason: "Hiciste \(rule.sets) × \(rule.repMax) o más sin peso: pasa a la versión con peso o a una variante más difícil.")
        }
        if counted.count >= rule.sets, counted.allSatisfy({
            $0.rir != nil && ($0.reps ?? 0) >= rule.repMin && capacity($0) >= rule.repMax + 2
        }) {
            return Target(kind: .harder, weightKg: nil, reps: range, sets: rule.sets,
                          reason: "Sin peso hiciste \(repsAndRIR(counted)): te daba para más de \(rule.repMax). Pasa a la versión con peso o a una variante más difícil.")
        }
        let floor = reps.min() ?? rule.repMin
        let goal = min(rule.repMax, floor + 1)
        return Target(kind: .hold, weightKg: nil, reps: max(rule.repMin, goal)...max(rule.repMin, rule.repMax, goal), sets: rule.sets,
                      reason: "Sin peso: busca \(goal) o más en cada serie (la última vez: \(reps.map(String.init).joined(separator: ", "))).")
    }

    private static func holdTarget(_ holds: [Int], rule: Rule, deloadWeek: Bool) -> Target {
        let shortest = holds.min() ?? rule.repMin
        if deloadWeek {
            return Target(kind: .deloadWeek, weightKg: nil, holdSeconds: shortest, sets: max(1, (rule.sets + 1) / 2),
                          reason: "Semana de descarga: mismos segundos, la mitad de series.")
        }
        if holds.count >= rule.sets, holds.allSatisfy({ $0 >= rule.repMax }) {
            return Target(kind: .harder, weightKg: nil, holdSeconds: rule.repMax, sets: rule.sets,
                          reason: "Aguantas \(rule.repMax) s en todas: añade peso o pasa a una variante más difícil.")
        }
        let goal = min(rule.repMax, shortest + 5)
        return Target(kind: .hold, weightKg: nil, holdSeconds: max(goal, rule.repMin), sets: rule.sets,
                      reason: "Suma 5 s: \(max(goal, rule.repMin)) s en cada serie (la más corta fue de \(shortest) s).")
    }

    private static func ladderTarget(_ ladder: [SetRecord], grid: [Double]?, increment: Double,
                                     deloadWeek: Bool) -> Target {
        let w = ladder.compactMap(\.weightKg).max()
        let rounds = max(1, ladder.count / SetMethods.ladderPattern.count)
        if deloadWeek {
            return Target(kind: .deloadWeek, weightKg: w, sets: 1, method: .escalera,
                          reason: "Semana de descarga: una sola escalera con el mismo peso.")
        }
        guard SetMethods.ladderComplete(ladder.map(\.reps), rounds: rounds) else {
            return Target(kind: .hold, weightKg: w, sets: rounds, method: .escalera,
                          reason: "No completaste las escaleras: repite \(w.map { "\(kg($0)) kg" } ?? "el peso") hasta hacerlas enteras.")
        }
        guard let w, let next = LoadGrid.step(w, up: true, grid: grid, increment: increment) else {
            return Target(kind: .harder, weightKg: w, sets: rounds, method: .escalera,
                          reason: "Escaleras completas y no hay más peso: añade una tercera escalera o baja más lento.")
        }
        return Target(kind: .increase, weightKg: next, sets: rounds, method: .escalera,
                      reason: "Escaleras completas con \(kg(w)) kg: sube a \(kg(next)) kg.")
    }

    static func kg(_ v: Double) -> String {
        v.formatted(.number.precision(.fractionLength(0...2)).grouping(.never).locale(Locale(identifier: "es_ES")))
    }
}
