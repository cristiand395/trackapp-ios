//
//  FoodMath.swift
//  TrackApp-IOS
//
//  Matemática de comidas (§6.6) — lógica pura, portada 1:1 de la web. El desglose
//  (breakdown) es la ÚNICA fuente de verdad; los totales SIEMPRE se recalculan de él.
//

import Foundation

/// Totales de una comida, recalculados desde el desglose.
struct FoodTotals: Equatable {
    var kcal: Int = 0
    var proteinG: Double = 0
    var carbsG: Double = 0
    var fatG: Double = 0
    var fiberG: Double = 0
}

enum FoodMath {
    /// Redondeo a 1 decimal.
    static func round1(_ x: Double) -> Double {
        (x * 10).rounded() / 10
    }

    /// Totales desde el desglose: kcal como suma entera; macros acumulando con
    /// `round1` en CADA paso (paridad exacta con la web).
    static func computeTotals(_ breakdown: [FoodBreakdownItem]) -> FoodTotals {
        var totals = FoodTotals()
        for item in breakdown {
            totals.kcal += item.kcal
            totals.proteinG = round1(totals.proteinG + item.proteinG)
            totals.carbsG = round1(totals.carbsG + item.carbsG)
            totals.fatG = round1(totals.fatG + item.fatG)
            totals.fiberG = round1(totals.fiberG + item.fiberG)
        }
        return totals
    }

    /// Escala un desglose base por un factor. Por ítem: `weightG`/`kcal` → `round`,
    /// macros → `round1`. Escalar SIEMPRE desde la base guardada.
    static func scaleBreakdown(_ base: [FoodBreakdownItem], factor: Double) -> [FoodBreakdownItem] {
        base.map { item in
            FoodBreakdownItem(
                id: item.id,
                name: item.name,
                weightG: Int((Double(item.weightG) * factor).rounded()),
                kcal: Int((Double(item.kcal) * factor).rounded()),
                proteinG: round1(item.proteinG * factor),
                carbsG: round1(item.carbsG * factor),
                fatG: round1(item.fatG * factor),
                fiberG: round1(item.fiberG * factor)
            )
        }
    }

    /// Raciones disponibles (§6.6).
    static let rations: [Double] = [0.5, 1, 2]
    /// Presets de gramos para suplementos.
    static let gramPresets: [Int] = [15, 30, 50]
    static let supplementRefG = 100
    static let maxFoodItems = 25
}
