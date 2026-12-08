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
                fiberG: round1(item.fiberG * factor),
                savedFoodID: item.savedFoodID
            )
        }
    }

    /// Ajusta un desglose para que sume EXACTAMENTE los totales indicados,
    /// repartiendo cada nutriente en proporción a lo que ya aportaba cada ítem (o al
    /// peso, si ese nutriente estaba a 0 en todos). Así, al corregir los totales de
    /// un guardado a mano, el desglose sigue siendo coherente y no se pierde el
    /// detalle de ingredientes (que alimenta la lista de la compra).
    static func syncBreakdown(_ items: [FoodBreakdownItem], to target: FoodTotals) -> [FoodBreakdownItem] {
        guard !items.isEmpty else { return items }
        let current = computeTotals(items)
        let weights = items.map { max(0, Double($0.weightG)) }
        let weightSum = weights.reduce(0, +)

        /// Reparte `newTotal` entre los ítems según sus valores actuales.
        func share(_ values: [Double], _ oldTotal: Double, _ newTotal: Double) -> [Double] {
            if oldTotal > 0 { return values.map { $0 * newTotal / oldTotal } }
            // Sin base previa (p. ej. fibra a 0): repartir por peso, o a partes iguales.
            if weightSum > 0 { return weights.map { newTotal * $0 / weightSum } }
            return values.map { _ in newTotal / Double(items.count) }
        }

        let kcals = share(items.map { Double($0.kcal) }, Double(current.kcal), Double(target.kcal))
        let prots = share(items.map(\.proteinG), current.proteinG, target.proteinG)
        let carbs = share(items.map(\.carbsG), current.carbsG, target.carbsG)
        let fats  = share(items.map(\.fatG), current.fatG, target.fatG)
        let fibs  = share(items.map(\.fiberG), current.fiberG, target.fiberG)

        var out = items
        for i in out.indices {
            out[i].kcal = Int(kcals[i].rounded())
            out[i].proteinG = round1(prots[i])
            out[i].carbsG = round1(carbs[i])
            out[i].fatG = round1(fats[i])
            out[i].fiberG = round1(fibs[i])
        }
        // El redondeo por ítem puede desviar 1-2 kcal: se corrige en el mayor.
        let drift = target.kcal - computeTotals(out).kcal
        if drift != 0, let biggest = out.indices.max(by: { out[$0].kcal < out[$1].kcal }) {
            out[biggest].kcal = max(0, out[biggest].kcal + drift)
        }
        return out
    }

    /// Reparte un peso total nuevo entre los ítems, conservando sus proporciones.
    static func redistributeWeight(_ items: [FoodBreakdownItem], totalG: Int) -> [FoodBreakdownItem] {
        guard !items.isEmpty, totalG > 0 else { return items }
        let currentTotal = items.reduce(0) { $0 + $1.weightG }
        var out = items
        if currentTotal > 0 {
            for i in out.indices {
                out[i].weightG = Int((Double(out[i].weightG) * Double(totalG) / Double(currentTotal)).rounded())
            }
        } else {
            let each = totalG / items.count
            for i in out.indices { out[i].weightG = each }
        }
        return out
    }

    /// Raciones disponibles (§6.6).
    static let rations: [Double] = [0.5, 1, 2]
    /// Presets de gramos para suplementos.
    static let gramPresets: [Int] = [15, 30, 50]
    static let maxFoodItems = 25
}
