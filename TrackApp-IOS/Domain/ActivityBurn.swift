//
//  ActivityBurn.swift
//  TrackApp-IOS
//
//  Estimación (aproximada) de caminata para compensar un exceso calórico.
//  Caminar ≈ 0,04 kcal/paso para 70 kg, escalado por el peso real.
//

import Foundation

enum ActivityBurn {
    /// Gasto neto aproximado de un paso, escalado por el peso real.
    static func kcalPerStep(weightKg: Double) -> Double {
        0.04 * (max(30, weightKg) / 70)
    }

    /// Pasos y minutos (a paso ligero, ~100 pasos/min) para gastar `excessKcal`.
    static func estimate(excessKcal: Int, weightKg: Double) -> (steps: Int, minutes: Int) {
        guard excessKcal > 0 else { return (0, 0) }
        let kcalPerStep = kcalPerStep(weightKg: weightKg)
        let rawSteps = Double(excessKcal) / kcalPerStep
        let steps = max(100, Int((rawSteps / 100).rounded()) * 100) // redondeo a centenas
        let minutes = max(1, Int((Double(steps) / 100).rounded()))
        return (steps, minutes)
    }
}
