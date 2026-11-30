//
//  RepMax.swift
//  TrackApp (iPhone y Apple Watch)
//
//  Pesos por porcentaje del RM, con la misma fórmula que WodBuster (la app del
//  box): Lombardi, 1RM = peso × reps^0,10. Comprobado con sus tablas: 5 × 80 kg
//  da 93,97 kg; desde un 1RM de 90 kg, el 3RM es 80,64 kg y el 85 % son 76,5 kg.
//

import Foundation

nonisolated enum RepMax {
    /// Porcentajes de la tabla (como en la pizarra: 70, 85, 90, 95, 100…).
    static let percents = [100, 95, 90, 85, 80, 75, 70, 65, 60, 55, 50]

    /// 1RM estimado de una serie.
    static func oneRM(weightKg: Double, reps: Int) -> Double? {
        guard weightKg > 0, reps > 0 else { return nil }
        return weightKg * pow(Double(reps), 0.1)
    }

    /// Peso máximo para `reps` repeticiones a partir del 1RM (3RM, 5RM…).
    static func weight(reps: Int, oneRM: Double) -> Double {
        oneRM / pow(Double(max(1, reps)), 0.1)
    }

    /// Peso montable más cercano (la rejilla del sitio); sin rejilla, a 0,5 kg.
    static func nearest(_ kg: Double, grid: [Double]?) -> Double {
        guard let grid, !grid.isEmpty else { return (kg * 2).rounded() / 2 }
        return grid.min { abs($0 - kg) < abs($1 - kg) } ?? kg
    }

    /// Porcentaje del RM que supone un peso (redondeado).
    static func percent(of kg: Double, oneRM: Double) -> Int {
        guard oneRM > 0 else { return 0 }
        return Int((kg / oneRM * 100).rounded())
    }
}
