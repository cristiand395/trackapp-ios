//
//  StrengthStandards.swift
//  TrackApp-IOS
//
//  Nivel de fuerza por levantamiento y equilibrio estructural.
//
//  Nivel: mejor 1RM estimado ÷ peso corporal frente a las tablas de hombres de
//  Strength Level (strengthlevel.com, «Strength Standards», vista de ratio):
//  principiante supera al ~5 % de quienes registran ese ejercicio, novato al 20 %,
//  intermedio al 50 %, avanzado al 80 % y élite al 95 %. Las mancuernas, por
//  mancuerna. Sin ajuste por edad (por debajo de 40 años no hace falta).
//
//  Equilibrio: proporciones de Charles Poliquin entre levantamientos (press de
//  banca agarre cerrado = 100: inclinado 91, fondos con lastre 117, dominadas
//  supinas con lastre 87, curl con barra 40; sentadilla = 100: frontal 85, peso
//  muerto 125). En fondos y dominadas cuenta el peso corporal más el lastre.
//  Puro.
//

import Foundation

enum StrengthStandards {
    enum Level: Int, CaseIterable, Comparable {
        case principiante, novato, intermedio, avanzado, elite
        static func < (a: Level, b: Level) -> Bool { a.rawValue < b.rawValue }
        var label: String {
            switch self {
            case .principiante: "Principiante"
            case .novato: "Novato"
            case .intermedio: "Intermedio"
            case .avanzado: "Avanzado"
            case .elite: "Élite"
            }
        }
    }

    struct Lift: Identifiable {
        let id: String
        let name: String
        /// Ejercicios del banco que cuentan, el preferido primero.
        let seeds: [String]
        var perDumbbell = false
        /// Ratio 1RM ÷ peso corporal al empezar cada nivel (hombres).
        let ratios: [Double]
    }

    static let lifts: [Lift] = [
        Lift(id: "squat", name: "Sentadilla con barra", seeds: ["sentadilla-barra"], ratios: [0.75, 1.25, 1.5, 2.25, 2.75]),
        Lift(id: "bench", name: "Press de banca", seeds: ["press-banca-barra"], ratios: [0.5, 0.75, 1, 1.5, 2]),
        Lift(id: "deadlift", name: "Peso muerto", seeds: ["peso-muerto-convencional", "peso-muerto-sumo"], ratios: [1, 1.5, 2, 2.5, 3]),
        Lift(id: "press", name: "Press militar", seeds: ["press-militar-barra"], ratios: [0.35, 0.55, 0.8, 1.05, 1.35]),
        Lift(id: "row", name: "Remo con barra", seeds: ["remo-barra"], ratios: [0.5, 0.75, 1, 1.5, 1.75]),
        Lift(id: "frontSquat", name: "Sentadilla frontal", seeds: ["sentadilla-frontal"], ratios: [0.55, 0.8, 1.2, 1.6, 2]),
        Lift(id: "incline", name: "Press inclinado", seeds: ["press-inclinado-barra"], ratios: [0.4, 0.65, 0.85, 1.2, 1.5]),
        Lift(id: "rdl", name: "Peso muerto rumano", seeds: ["peso-muerto-rumano-barra"], ratios: [0.6, 1, 1.4, 1.9, 2.4]),
        Lift(id: "hipThrust", name: "Hip thrust", seeds: ["hip-thrust-barra"], ratios: [0.5, 1, 1.75, 2.5, 3.25]),
        Lift(id: "curl", name: "Curl con barra", seeds: ["curl-barra"], ratios: [0.2, 0.4, 0.6, 0.85, 1.15]),
        Lift(id: "dbBench", name: "Press de banca con mancuernas", seeds: ["press-banca-mancuernas"], perDumbbell: true,
             ratios: [0.2, 0.35, 0.5, 0.75, 1]),
        Lift(id: "dbPress", name: "Press de hombro con mancuernas", seeds: ["press-hombro-mancuernas"], perDumbbell: true,
             ratios: [0.15, 0.25, 0.4, 0.6, 0.8]),
        Lift(id: "dbCurl", name: "Curl con mancuernas", seeds: ["curl-mancuernas-alterno"], perDumbbell: true,
             ratios: [0.1, 0.2, 0.3, 0.45, 0.6]),
    ]

    struct Grade: Equatable {
        var ratio: Double
        /// nil = por debajo de principiante.
        var level: Level?
        /// 1RM que falta para el siguiente nivel (kg), nil en élite.
        var nextLevelKg: Double?
    }

    static func grade(oneRM: Double, bodyweight: Double, lift: Lift) -> Grade? {
        guard oneRM > 0, bodyweight > 0 else { return nil }
        let ratio = oneRM / bodyweight
        let reached = lift.ratios.lastIndex { ratio >= $0 - 0.0001 }
        let level = reached.flatMap { Level(rawValue: $0) }
        let nextIndex = (reached ?? -1) + 1
        let next = lift.ratios.indices.contains(nextIndex) ? lift.ratios[nextIndex] * bodyweight - oneRM : nil
        return Grade(ratio: ratio, level: level, nextLevelKg: next.map { max(0, $0) })
    }

    // MARK: - Equilibrio estructural

    struct Role: Identifiable {
        let id: String
        let name: String
        let seeds: [String]
        /// nil = es el ancla de su grupo (100 %).
        var anchor: String? = nil
        var targetPct: Double = 100
        /// Fondos y dominadas: el peso corporal se suma al lastre.
        var addsBodyweight = false
    }

    static let poliquin: [Role] = [
        Role(id: "closeBench", name: "Press banca agarre cerrado", seeds: ["press-banca-agarre-cerrado"]),
        Role(id: "incline", name: "Press inclinado", seeds: ["press-inclinado-barra"], anchor: "closeBench", targetPct: 91),
        Role(id: "dips", name: "Fondos con lastre", seeds: ["fondos-paralelas"], anchor: "closeBench", targetPct: 117, addsBodyweight: true),
        Role(id: "chinups", name: "Dominadas supinas con lastre", seeds: ["dominadas-supinas"], anchor: "closeBench", targetPct: 87, addsBodyweight: true),
        Role(id: "curl", name: "Curl con barra", seeds: ["curl-barra"], anchor: "closeBench", targetPct: 40),
        Role(id: "squat", name: "Sentadilla con barra", seeds: ["sentadilla-barra"]),
        Role(id: "frontSquat", name: "Sentadilla frontal", seeds: ["sentadilla-frontal"], anchor: "squat", targetPct: 85),
        Role(id: "deadlift", name: "Peso muerto", seeds: ["peso-muerto-convencional"], anchor: "squat", targetPct: 125),
    ]

    enum Status: Equatable { case balanced, borderline, weak, noData }

    struct BalanceRow: Identifiable, Equatable {
        var roleID: String
        var name: String
        var anchorName: String?
        var targetPct: Double
        /// % del 1RM del ancla. nil = falta este ejercicio o su ancla.
        var actualPct: Double?
        var status: Status
        var id: String { roleID }
    }

    /// `best1RM` por seed del banco (lastre aparte del peso corporal en fondos y dominadas).
    static func balance(best1RM: [String: Double], bodyweight: Double?) -> [BalanceRow] {
        func load(_ role: Role) -> Double? {
            guard let raw = role.seeds.lazy.compactMap({ best1RM[$0] }).first else { return nil }
            if role.addsBodyweight { return bodyweight.map { $0 + raw } }
            return raw
        }
        return poliquin.compactMap { role in
            guard let anchorID = role.anchor, let anchor = poliquin.first(where: { $0.id == anchorID }) else { return nil }
            guard let mine = load(role), let base = load(anchor), base > 0 else {
                return BalanceRow(roleID: role.id, name: role.name, anchorName: anchor.name, targetPct: role.targetPct,
                                  actualPct: nil, status: .noData)
            }
            let pct = mine / base * 100
            let status: Status = pct >= role.targetPct - 0.5 ? .balanced : pct >= role.targetPct - 5 ? .borderline : .weak
            return BalanceRow(roleID: role.id, name: role.name, anchorName: anchor.name, targetPct: role.targetPct,
                              actualPct: pct, status: status)
        }
    }
}
