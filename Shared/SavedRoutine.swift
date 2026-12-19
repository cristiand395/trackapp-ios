//
//  SavedRoutine.swift
//  TrackApp (iPhone y Apple Watch)
//
//  Rutina guardada por el usuario: bloques de un ejercicio o superseries
//  (ejercicios alternados por rondas, con el descanso al acabar la ronda).
//  Se compila en las dos apps: el iPhone la crea y la manda al reloj con el
//  objetivo de hoy de cada ejercicio (`plan`); el reloj la ejecuta y devuelve
//  las series hechas (`WatchSessionResult`).
//

import Foundation

nonisolated struct SavedRoutine: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var name: String
    var updatedAt = Date()
    var items: [Item]
    /// Sesión de un día (la que prepara el entrenador) mandada al reloj sin guardarla como rutina.
    var oneOff: Bool?

    struct Item: Codable, Identifiable, Equatable, Sendable {
        var id = UUID()
        /// Ejercicio del banco del iPhone.
        var exerciseID: UUID?
        var name: String
        /// Series de trabajo.
        var sets: Int
        /// Una serie de calentamiento delante.
        var warmup = false
        /// Superserie: los ejercicios con el mismo grupo se alternan por rondas.
        var group: UUID?
        /// Superserie: descanso al acabar cada ronda. Ejercicio suelto: entre series. nil = el de Ajustes.
        var restSeconds: Int?
        /// Objetivo de hoy; solo viaja al reloj (el iPhone lo calcula al enviar).
        var plan: Plan?
        /// Ejercicio de calentamiento de una rutina guiada: todas sus series son de calentamiento.
        var warmupOnly: Bool?

        var totalSets: Int { max(1, sets) + (warmup ? 1 : 0) }
        func isWarmup(round: Int) -> Bool { warmupOnly == true || (warmup && round == 0) }
    }

    struct Plan: Codable, Equatable, Sendable {
        /// Peso de cada serie de trabajo (nil = corporal o por elegir).
        var weights: [Double?] = []
        var repMin: Int
        var repMax: Int
        /// Isométrico: segundos en vez de reps.
        var holdSeconds: Int?
        /// Se apunta el peso (pesas o lastre).
        var usesWeight = true
        /// Pesos posibles en el sitio (la corona salta de uno a otro); nil = de `step` en `step`.
        var grid: [Double]?
        var step: Double = 2.5
        /// «Sube peso», «Mantén», «Primera vez»…
        var hint: String?
        /// Mejor serie de la última vez que se hizo.
        var lastBest: Best?
        /// RM de referencia para los porcentajes (ver RepMax).
        var oneRM: Double?
        /// Escalera: reps de cada serie de trabajo (3-4-5-6-7, 3-4-5-6-7…).
        var reps: [Int]?
        /// Escalera: descanso tras cada serie de trabajo (corto entre tramos, largo entre escaleras).
        var rests: [Int]?
        /// Escalera seguida: cada serie es una escalera entera sin descanso entre tramos, y
        /// estas son las reps de cada tramo (3-4-5-6-7). Al apuntarla se guarda tramo a tramo.
        var tramos: [Int]?

        /// La serie con más peso (a igual peso, más reps o segundos).
        struct Best: Codable, Equatable, Sendable {
            var kg: Double?
            var reps: Int?
            var holdSeconds: Int?
        }

        func weight(forSet index: Int) -> Double? {
            guard !weights.isEmpty else { return nil }
            return weights[min(max(0, index), weights.count - 1)]
        }
    }

    /// Bloque = un ejercicio suelto o una superserie (en el orden de la rutina).
    struct Block: Identifiable, Equatable, Sendable {
        let id: UUID
        let letter: String
        let items: [Item]
        var isSuperset: Bool { items.count > 1 }
        var rounds: Int { items.map(\.totalSets).max() ?? 0 }
        var workSets: Int { items.map(\.sets).reduce(0, +) }

        func rest(default fallback: Int) -> Int { items.first?.restSeconds ?? fallback }
        /// «A1», «A2» en una superserie; «B» en un ejercicio suelto.
        func tag(_ itemIndex: Int) -> String { isSuperset ? "\(letter)\(itemIndex + 1)" : letter }
    }

    var blocks: [Block] {
        var groups: [(id: UUID, items: [Item])] = []
        for item in items {
            if let g = item.group, let i = groups.firstIndex(where: { $0.id == g }) {
                groups[i].items.append(item)
            } else {
                groups.append((item.group ?? item.id, [item]))
            }
        }
        return groups.enumerated().map { i, g in Block(id: g.id, letter: Self.letter(i), items: g.items) }
    }

    static func letter(_ index: Int) -> String {
        let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        return index < letters.count ? String(letters[index]) : "\(index + 1)"
    }

    /// «Sentadilla goblet + Dominadas · Peso muerto rumano».
    var summary: String {
        blocks.map { $0.items.map(\.name).joined(separator: " + ") }.joined(separator: " · ")
    }

    var workSets: Int { items.map(\.sets).reduce(0, +) }
}

// MARK: - Recorrido de un bloque

/// Pasos de un bloque en el reloj: una superserie hace A1, A2 y descansa al
/// acabar la ronda; un ejercicio suelto descansa entre series. Tras la última
/// serie del bloque no hay descanso (se pasa al resumen del bloque).
nonisolated enum RoutineRun {
    enum Step: Equatable, Sendable {
        case set(item: Int, round: Int)
        case rest(seconds: Int)
    }

    static func steps(_ block: SavedRoutine.Block, defaultRest: Int) -> [Step] {
        var out: [Step] = []
        let rest = block.rest(default: defaultRest)
        // Un ejercicio suelto puede traer un descanso por serie (escalera).
        let item = block.items[0]
        let rests = block.isSuperset ? nil : item.plan?.rests
        for r in 0..<block.rounds {
            for (i, item) in block.items.enumerated() where r < item.totalSets {
                out.append(.set(item: i, round: r))
            }
            let work = r - (item.warmup ? 1 : 0)
            let after = rests.flatMap { work >= 0 && work < $0.count ? $0[work] : nil } ?? rest
            if r < block.rounds - 1 { out.append(.rest(seconds: after)) }
        }
        return out
    }
}

// MARK: - Escalera seguida

/// Reparte las reps de una escalera hecha de un tirón entre sus tramos, en orden:
/// cada tramo se llena antes de pasar al siguiente (si no sale entera, fallan los
/// últimos) y lo que sobre va al último. Así el historial sigue tramo a tramo.
nonisolated enum LadderSplit {
    static func split(_ total: Int, into tramos: [Int]) -> [Int] {
        guard !tramos.isEmpty else { return [] }
        var left = max(0, total)
        var out = tramos.map { t -> Int in
            let n = min(max(0, t), left)
            left -= n
            return n
        }
        out[out.count - 1] += left
        return out
    }
}

// MARK: - Mensajes entre el iPhone y el reloj

nonisolated enum WatchMessage {
    /// applicationContext del iPhone: `[SavedRoutine]` en JSON (con `plan`).
    static let routinesKey = "routines"
    /// Descanso por defecto de Ajustes (s).
    static let defaultRestKey = "defaultRest"
    /// userInfo del reloj: `WatchSessionResult` en JSON.
    static let resultKey = "result"
    /// applicationContext del reloj: su número de build (huella de su código, tools/watch-stamp.sh).
    static let buildKey = "build"
    /// Build sin huella: compilada desde Xcode en vez de con reinstall.sh o install-watch.sh.
    static let unstampedBuild = "1"

    /// El reloj trae otro código que el que va dentro de la app del iPhone. Sin respuesta
    /// del reloj, o con el iPhone compilado desde Xcode (sin huella), no se sabe: no se avisa.
    /// Un reloj sin huella frente a un iPhone con ella sí avisa: es de antes o de Xcode.
    static func watchIsOutdated(expected: String?, reported: String?) -> Bool {
        guard let expected, let reported, expected != unstampedBuild else { return false }
        return expected != reported
    }

    /// Fechas como número (exactas al volver; ISO 8601 pierde los milisegundos).
    static func encode<T: Encodable>(_ value: T) -> Data? {
        try? JSONEncoder().encode(value)
    }

    static func decode<T: Decodable>(_ type: T.Type, from data: Data?) -> T? {
        guard let data else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}

/// Sesión hecha en el reloj: llega al iPhone y se guarda como entreno con sus series.
nonisolated struct WatchSessionResult: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var routineID: UUID?
    var name: String
    var start: Date
    var end: Date
    /// UUID del HKWorkout que guardó el reloj en Salud.
    var healthKitID: UUID?
    var activeKcal: Int?
    var avgHeartRate: Int?
    var maxHeartRate: Int?
    /// En el orden en que se hicieron.
    var sets: [SetResult]

    struct SetResult: Codable, Equatable, Sendable {
        var exerciseID: UUID?
        var name: String
        var weightKg: Double?
        var reps: Int?
        var holdSeconds: Int?
        var rir: Int?
        var isWarmup = false
        var group: UUID?
        var plannedRest: Int?
        /// Descanso real tomado después de la serie (s).
        var restSeconds: Int?
        /// Serie de una escalera.
        var ladder: Bool?
    }

    var durationMin: Int { max(1, Int((end.timeIntervalSince(start) / 60).rounded())) }

    /// Series de un ejercicio de la sesión (una superserie conserva su grupo).
    struct ExerciseSets: Equatable, Sendable {
        var exerciseID: UUID?
        var name: String
        var group: UUID?
        var sets: [SetResult]
    }

    /// Series agrupadas por ejercicio en el orden en que aparecen. El mismo
    /// ejercicio en dos bloques distintos queda separado.
    var byExercise: [ExerciseSets] {
        var out: [ExerciseSets] = []
        for s in sets {
            if let i = out.firstIndex(where: { $0.exerciseID == s.exerciseID && $0.name == s.name && $0.group == s.group }) {
                out[i].sets.append(s)
            } else {
                out.append(ExerciseSets(exerciseID: s.exerciseID, name: s.name, group: s.group, sets: [s]))
            }
        }
        return out
    }

    /// Descanso previsto de cada superserie (s).
    var groupRest: [UUID: Int] {
        var out: [UUID: Int] = [:]
        for s in sets { if let g = s.group, let r = s.plannedRest { out[g] = r } }
        return out
    }
}
