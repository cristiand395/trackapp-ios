//
//  NutritionMatch.swift
//  TrackApp-IOS
//
//  Elegir los valores por 100 g de un alimento entre los candidatos de USDA.
//  La búsqueda por texto a veces devuelve otro alimento con números coherentes
//  entre sí (arroz glutinoso a 97 kcal en vez de arroz cocido a 130; pechuga
//  con 18 g de hidratos), que el aviso de Atwater no detecta. Por eso Gemini
//  da también una estimación típica por 100 g y solo se acepta un candidato
//  de USDA que se parezca; si ninguno se parece, vale la estimación.
//

import Foundation

/// Macros por 100 g de un alimento.
struct USDANutrition: Sendable, Equatable {
    var kcal: Double
    var proteinG: Double
    var carbsG: Double
    var fatG: Double
    var fiberG: Double = 0
}

enum NutritionMatch {
    /// Valores físicamente posibles por 100 g. Las kcal pueden superar a las de
    /// los macros (alcohol, polialcoholes), pero no quedarse muy por debajo.
    static func isPlausible(_ n: USDANutrition) -> Bool {
        let atwater = 4 * n.proteinG + 4 * n.carbsG + 9 * n.fatG
        return n.kcal >= 0 && n.kcal <= 905
            && n.proteinG + n.carbsG + n.fatG <= 105
            && n.kcal >= 0.75 * atwater - 20
    }

    /// El candidato se parece a la estimación en kcal, proteína e hidratos.
    static func agrees(_ c: USDANutrition, with e: USDANutrition) -> Bool {
        abs(c.kcal - e.kcal) <= max(25, 0.2 * e.kcal)
            && abs(c.proteinG - e.proteinG) <= max(4, 0.35 * e.proteinG)
            && abs(c.carbsG - e.carbsG) <= max(6, 0.35 * e.carbsG)
    }

    /// `candidates` va del mejor al peor según la búsqueda. Sin estimación,
    /// el primero que sea posible. Con estimación, el primero que además se
    /// le parezca; si no hay ninguno, la propia estimación.
    static func choose(candidates: [USDANutrition], expected: USDANutrition?) -> USDANutrition? {
        let possible = candidates.filter(isPlausible)
        guard let e = expected, isPlausible(e) else { return possible.first }
        return possible.first { agrees($0, with: e) } ?? e
    }
}
