//
//  GuidedRoutine.swift
//  TrackApp-IOS
//
//  Rutina guiada que el usuario edita en la app: ejercicios del banco, cada uno con
//  su método (escalera, series o tiempo), series, lados y carga. Se guarda en JSON
//  (ver GuidedRoutineStore) y se convierte en `PresetRoutine` para hacerla.
//  Puro (sin SwiftUI ni SwiftData) para poder probarlo desde Tests/.
//

import Foundation

struct GuidedRoutine: Codable, Identifiable, Equatable, Sendable {
    /// Las de serie conservan su id ("espalda-casa"): así siguen valiendo las sesiones a medias.
    var id = UUID().uuidString
    var name: String
    var icon = "figure.strengthtraining.traditional"
    /// Sitio de entreno (GymPlace) para el que está pensada. El nombre sirve si cambia el id.
    var placeID: UUID?
    var placeName: String?
    var summary = ""
    var frequency = ""
    /// Material, en texto, tal y como se enseña al abrirla.
    var equipment = ""
    var warmup: [Item] = []
    var items: [Item] = []
    /// Reglas o notas de la rutina, una por línea.
    var notes: [String] = []
    var updatedAt = Date()

    enum Method: String, Codable, CaseIterable, Sendable {
        case ladder, sets, time

        var label: String {
            switch self {
            case .ladder: "Escalera"
            case .sets: "Series"
            case .time: "Tiempo"
            }
        }
    }

    enum Load: String, Codable, CaseIterable, Sendable {
        /// Peso corporal.
        case none
        /// Una mancuerna en cada mano.
        case dumbbells
        /// Una sola mancuerna, disco o kettlebell.
        case oneHand
        /// Corporal, con lastre opcional (mochila, disco, tobillera).
        case extra

        var label: String {
            switch self {
            case .none: "Sin peso"
            case .dumbbells: "Mancuernas"
            case .oneHand: "Una mancuerna"
            case .extra: "Lastre opcional"
            }
        }
    }

    struct Item: Codable, Identifiable, Equatable, Sendable {
        var id = UUID()
        /// Nombre exacto del ejercicio del banco: ahí se guardan las series.
        var bankName: String
        /// Nombre en la rutina ("Pullover en el suelo").
        var name: String
        /// Zona que trabaja en esta rutina ("Dorsal").
        var zone: String?
        var method: Method = .sets
        /// Escaleras (método escalera) o series.
        var rounds = 3
        /// Repeticiones por serie; en escalera, las del peso a usar (10-12RM). En tiempo, segundos.
        var low = 10
        var high = 12
        var perSide = false
        var sideName = "lado"
        var load: Load = .none
        /// Cómo poner el lastre (solo con `.extra`).
        var loadHow: String?
        /// El lastre viene puesto al abrir la rutina.
        var startWeighted = false
        var maxKg: Double?
        /// Descanso entre series; nil = el habitual del método.
        var restSeconds: Int?
        /// Escalera seguida: los tramos sin descanso entre ellos (se marca la escalera entera de una vez).
        /// Opcional para leer las rutinas guardadas antes.
        var ladderNoRest: Bool?
        var why: String?
        var swap: String?
    }

    /// Duración estimada en minutos, calentamiento incluido.
    var minutes: Int {
        let all = warmup.map { $0.seconds(warmup: true) } + items.map { $0.seconds(warmup: false) }
        return max(1, Int((Double(all.reduce(0, +)) / 60).rounded(.up)))
    }

    var hasLadder: Bool { items.contains { $0.method == .ladder } }

    /// "19 min · 2 ejercicios · Pullover en el suelo, Remo a una mano".
    var subtitle: String {
        let n = items.count
        return "\(minutes) min · \(n) ejercicio\(n == 1 ? "" : "s")"
            + (items.isEmpty ? "" : " · " + items.map(\.name).joined(separator: ", "))
    }
}

extension GuidedRoutine.Item {
    /// Series que se marcan una a una: en escalera, cada tramo es una.
    var sets: Int { method == .ladder ? max(1, rounds) * SetMethods.ladderPattern.count : max(1, rounds) }

    /// Escalera con los tramos seguidos, sin descanso entre ellos.
    var isNonStopLadder: Bool { method == .ladder && ladderNoRest == true }

    /// Descanso tras cada serie.
    func rest(warmup: Bool) -> Int {
        if method == .ladder { return 15 }
        return restSeconds ?? (warmup ? 0 : method == .time ? 30 : 90)
    }

    var range: String { low >= high ? "\(low)" : "\(low)-\(high)" }

    /// "2 escaleras: 3-4-5-6-7 por pierna", "3 × 10-12", "2 × 30-40 s por lado".
    var dose: String {
        let side = perSide ? " por \(sideName)" : ""
        let n = max(1, rounds)
        switch method {
        case .ladder:
            let seguida = ladderNoRest == true ? (n == 1 ? " seguida" : " seguidas") : ""
            return "\(n) escalera\(n == 1 ? "" : "s")\(seguida): 3-4-5-6-7" + (perSide ? side : " reps")
        case .sets: return "\(n) × \(range)" + side
        case .time: return "\(n) × \(range) s" + side
        }
    }

    /// Segundos que lleva: unos 3 s por repetición (el doble si es por lado), los descansos
    /// y 1 minuto para prepararlo.
    func seconds(warmup: Bool) -> Int {
        let sides = perSide ? 2 : 1
        let n = max(1, rounds)
        let mid = (max(1, low) + max(low, high)) / 2
        switch method {
        case .ladder:
            let reps = SetMethods.ladderPattern.reduce(0, +)
            let between = ladderNoRest == true ? 0 : 15
            return reps * 3 * sides * n + (SetMethods.ladderPattern.count - 1) * between * n + 150 * (n - 1) + 60
        case .sets:
            return mid * 3 * sides * n + rest(warmup: warmup) * (n - 1) + 60
        case .time:
            return (mid * sides + (perSide ? 5 : 0)) * n + rest(warmup: warmup) * (n - 1) + 60
        }
    }
}
