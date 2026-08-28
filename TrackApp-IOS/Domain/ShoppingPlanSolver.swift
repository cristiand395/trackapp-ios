//
//  ShoppingPlanSolver.swift
//  TrackApp-IOS
//
//  Reparte las raciones diarias de los alimentos elegidos para acercarse al
//  objetivo de kcal y proteína: eliges QUÉ comes, esto decide CUÁNTO de cada uno.
//
//  Descenso por coordenadas en pasos de media ración: con pocos alimentos el
//  espacio es diminuto, así que converge al instante y siempre da el mismo
//  resultado para la misma entrada (nada de aleatoriedad en una lista de compra).
//

import Foundation

enum ShoppingPlanSolver {
    struct Food: Identifiable {
        let id: UUID
        /// Valores de UNA ración.
        let kcal: Int
        let proteinG: Double
        /// Tope de raciones/día, si el usuario puso un límite de gramos.
        var fatG: Double = 0
        var cap: Double = ShoppingPlanSolver.maxServings
    }

    struct Result {
        var servings: [UUID: Double]
        var kcal: Double
        var proteinG: Double
        /// El reparto no llega a ±5% del objetivo: con estos alimentos y estos
        /// topes no se puede cuadrar por mucho que se muevan las raciones.
        var kcalOffTarget: Bool
        /// La proteína no llega al objetivo con esta selección.
        var proteinShort: Bool
        /// La grasa queda por debajo del suelo saludable.
        var fatShort: Bool
        /// Gramos de grasa del reparto y suelo con el que se compara.
        var fatG: Double
        var fatFloorG: Double
    }

    static let step = 0.5
    static let minServings = 0.5
    static let maxServings = 5.0
    /// Cuánto pesa que las raciones se parezcan entre sí frente a clavar el objetivo.
    static let balanceWeight = 0.015
    static let kcalWeight = 3.0
    static let fatWeight = 0.3
    /// Suelo de grasa como fracción de las kcal objetivo.
    static let minFatShareOfKcal = 0.20

    /// Reparto que minimiza el error relativo combinado de kcal y proteína.
    static func distribute(foods: [Food], targetKcal: Int, targetProteinG: Int) -> Result {
        guard !foods.isEmpty else {
            return Result(servings: [:], kcal: 0, proteinG: 0, kcalOffTarget: false,
                          proteinShort: false, fatShort: false, fatG: 0, fatFloorG: 0)
        }
        let tKcal = max(1, Double(targetKcal))
        let tProt = max(1, Double(targetProteinG))

        func totals(_ s: [UUID: Double]) -> (kcal: Double, prot: Double, fat: Double) {
            foods.reduce(into: (0.0, 0.0, 0.0)) { acc, f in
                let n = s[f.id] ?? 0
                acc.0 += Double(f.kcal) * n
                acc.1 += f.proteinG * n
                acc.2 += f.fatG * n
            }
        }
        func cost(_ s: [UUID: Double]) -> Double {
            let t = totals(s)
            let kErr = (t.kcal - tKcal) / tKcal
            let pErr = (t.prot - tProt) / tProt
            // La proteína es un MÍNIMO, no una diana: pasarse es inofensivo y
            // penalizarlo frenaba la subida de kcal en cuanto se alcanzaba.
            let pWeight = pErr < 0 ? 2.0 : 0.05
            // Empuje suave hacia raciones normales: sin esto el reparto cierra el
            // hueco cargando 4,5 raciones de arroz y media de yogur. Cuadra en el
            // papel, pero no es un plato que nadie se coma. Calibrado a 0,015:
            // reparte de forma realista sin alejarse más de ~3% del objetivo.
            let spread = foods.reduce(0.0) { acc, f in
                let d = (s[f.id] ?? 1) - 1
                return acc + d * d
            } / Double(foods.count)
            // Suelo de grasa: sin esto el reparto llega a las kcal a base de
            // carbohidrato y deja la grasa en el 14% (salud hormonal, saciedad).
            let fatMinG = minFatShareOfKcal * tKcal / 9
            let fShort = min(0, (t.fat - fatMinG) / fatMinG)
            return kcalWeight * kErr * kErr
                 + pWeight * pErr * pErr
                 + fatWeight * fShort * fShort
                 + balanceWeight * spread
        }

        // Arranque: una ración, o el tope si es más bajo.
        var servings = Dictionary(uniqueKeysWithValues: foods.map { ($0.id, min(1.0, $0.cap)) })
        // Cada pasada aplica el único cambio de media ración que más baja el coste.
        for _ in 0..<400 {
            let current = cost(servings)
            var best: (id: UUID, value: Double, cost: Double)?
            for food in foods {
                let now = servings[food.id] ?? 1
                // El tope entra como candidato: un límite de 230 g debe poder
                // alcanzarse aunque no caiga en el paso de media ración.
                let floor = min(minServings, food.cap)
                for candidate in [now - step, now + step, food.cap] {
                    guard candidate >= floor, candidate <= food.cap else { continue }
                    var trial = servings
                    trial[food.id] = candidate
                    let c = cost(trial)
                    if c < current - 1e-9, best == nil || c < best!.cost {
                        best = (food.id, candidate, c)
                    }
                }
            }
            guard let best else { break }
            servings[best.id] = best.value
        }

        let t = totals(servings)
        let fatFloor = minFatShareOfKcal * tKcal / 9
        return Result(servings: servings, kcal: t.kcal, proteinG: t.prot,
                      kcalOffTarget: abs(t.kcal - tKcal) / tKcal > 0.05,
                      proteinShort: t.prot < tProt * 0.95,
                      fatShort: t.fat < fatFloor,
                      fatG: t.fat, fatFloorG: fatFloor)
    }
}
