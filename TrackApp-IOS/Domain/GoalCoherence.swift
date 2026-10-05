//
//  GoalCoherence.swift
//  TrackApp-IOS
//
//  Comprueba que peso objetivo y grasa objetivo encajen entre sí. El modo
//  (volumen/cut/recomposición) sale solo del peso, así que una grasa objetivo
//  incompatible con ese peso no cambia las kcal y pasaría desapercibida. Aquí se
//  descompone el objetivo en masa magra y grasa y se avisa de las combinaciones
//  que piden perder músculo, ganar músculo en déficit o subir grasa.
//

import Foundation

enum GoalCoherence {
    /// Por debajo de esto es ruido de la estimación de grasa (BIA/Navy).
    static let leanToleranceKg = 0.5
    static let fatToleranceKg = 0.5

    enum Issue: Equatable {
        /// El objetivo deja menos masa magra que la actual.
        case losesLean(kg: Double, minWeightKg: Double)
        /// Bajar de peso y ganar masa magra a la vez.
        case leanGainInDeficit(kg: Double)
        /// El objetivo tiene más kilos de grasa que ahora.
        case gainsFat(kg: Double)
    }

    /// Peso que tendrías con la grasa objetivo conservando tu masa magra actual,
    /// redondeado a 0,5 kg (el paso del selector de peso).
    static func weightKeepingLean(weightKg: Double, fatPct: Double, goalFatPct: Double) -> Double {
        let lean = RecommendationsMath.leanMass(weightKg: weightKg, fatPct: fatPct)
        let raw = lean / max(0.01, 1 - goalFatPct / 100)
        return (raw * 2).rounded() / 2
    }

    static func check(weightKg: Double, fatPct: Double,
                      goalWeightKg: Double, goalFatPct: Double) -> Issue? {
        let lean = RecommendationsMath.leanMass(weightKg: weightKg, fatPct: fatPct)
        let goalLean = RecommendationsMath.leanMass(weightKg: goalWeightKg, fatPct: goalFatPct)
        let leanDelta = goalLean - lean
        let fatDelta = goalWeightKg * goalFatPct / 100 - weightKg * fatPct / 100
        let weightDelta = goalWeightKg - weightKg

        // Perder músculo es lo más grave: en alguien con poca masa magra es
        // justo lo contrario de lo que se busca.
        if leanDelta < -leanToleranceKg {
            return .losesLean(kg: -leanDelta,
                              minWeightKg: weightKeepingLean(weightKg: weightKg, fatPct: fatPct,
                                                             goalFatPct: goalFatPct))
        }
        if weightDelta < -0.5, leanDelta > leanToleranceKg {
            return .leanGainInDeficit(kg: leanDelta)
        }
        if fatDelta > fatToleranceKg {
            return .gainsFat(kg: fatDelta)
        }
        return nil
    }

    static func message(_ issue: Issue, goalFatPct: Int) -> String {
        func kg(_ x: Double) -> String { String(format: "%.1f", x).replacingOccurrences(of: ".", with: ",") }
        switch issue {
        case let .losesLean(lost, minWeight):
            return "Ese peso con un \(goalFatPct)% de grasa implica perder \(kg(lost)) kg de masa magra (músculo). Para llegar al \(goalFatPct)% sin perder músculo, el peso mínimo sería ~\(kg(minWeight)) kg; si ganas músculo, la cifra sube."
        case let .leanGainInDeficit(gain):
            return "Pides bajar de peso y ganar \(kg(gain)) kg de masa magra a la vez. En déficit el músculo apenas crece. Pon un peso objetivo cercano al actual (recomposición) y deja que la grasa baje con el entreno."
        case let .gainsFat(gain):
            return "Ese objetivo tiene \(kg(gain)) kg más de grasa que ahora. Si buscas ganar músculo sin engordar, baja la grasa objetivo o el peso objetivo."
        }
    }
}
