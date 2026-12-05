//
//  FoodSanity.swift
//  TrackApp-IOS
//
//  Detección de perfiles nutricionales sospechosos antes de guardar (§10.4+):
//  caza fallos del pipeline (match USDA incorrecto, kcal a 0, densidades imposibles)
//  para que el usuario los revise en el preview. Lógica pura, sin UI.
//

import Foundation

/// Alimentos sin valor calórico (agua, hielo, café solo, té…). No se consultan a
/// USDA — su búsqueda devuelve falsos positivos ("water" → "water spinach") — y
/// tampoco generan avisos por estar a 0.
enum ZeroCalorieFoods {
    private static let names: Set<String> = [
        "water", "still water", "sparkling water", "mineral water", "tap water",
        "ice", "ice cubes", "agua", "agua con gas", "agua mineral", "hielo",
        "black coffee", "coffee black", "espresso", "cafe solo", "café solo",
        "tea", "green tea", "black tea", "té", "te", "té verde", "infusión", "infusion"
    ]
    static func matches(_ name: String) -> Bool {
        names.contains(name.lowercased().trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

/// Aviso sobre un ítem del desglose con datos que no cuadran.
struct FoodSanityWarning: Identifiable, Equatable {
    let id: UUID          // id del ítem afectado
    let itemName: String
    let message: String
    let isCritical: Bool  // true = casi seguro erróneo; false = revisar
}

enum FoodSanity {
    /// Máx. densidad energética físicamente posible (grasa pura ≈ 9 kcal/g).
    static let maxKcalPerGram = 9.5
    /// Tolerancia entre kcal declaradas y las derivadas de macros (4/4/9).
    static let atwaterTolerance = 0.30

    /// Evalúa el desglose y devuelve los avisos (vacío = todo coherente).
    static func check(_ items: [FoodBreakdownItem]) -> [FoodSanityWarning] {
        var warnings: [FoodSanityWarning] = []
        for item in items {
            // Agua/hielo/café solo…: estar a 0 es lo correcto, no un dato sospechoso.
            if ZeroCalorieFoods.matches(item.name) { continue }
            let name = item.name.isEmpty ? "Alimento sin nombre" : item.name
            let atwater = 4 * item.proteinG + 4 * item.carbsG + 9 * item.fatG

            // 1. Sin datos: USDA no encontró nada → quedó todo a 0.
            if item.weightG > 0 && item.kcal == 0 && atwater == 0 {
                warnings.append(.init(id: item.id, itemName: name,
                    message: "Sin datos nutricionales (no se encontró el alimento): rellénalo a mano.",
                    isCritical: true))
                continue
            }
            // 2. kcal a 0 pero hay macros (fallo de lectura de energía).
            if item.kcal == 0 && atwater > 20 {
                warnings.append(.init(id: item.id, itemName: name,
                    message: "Kcal a 0 pero con macros (~\(Int(atwater.rounded())) kcal esperadas): corrige las kcal.",
                    isCritical: true))
                continue
            }
            // 3. Densidad imposible: más kcal/g que la grasa pura.
            if item.weightG > 0, Double(item.kcal) / Double(item.weightG) > maxKcalPerGram {
                warnings.append(.init(id: item.id, itemName: name,
                    message: "\(item.kcal) kcal en \(item.weightG) g supera lo físicamente posible: revisa peso o kcal.",
                    isCritical: true))
                continue
            }
            // 3b. Más gramos de macros que de alimento: imposible.
            let macroGrams = item.proteinG + item.carbsG + item.fatG
            if item.weightG > 0, macroGrams > Double(item.weightG) * 1.05 {
                warnings.append(.init(id: item.id, itemName: name,
                    message: "\(Int(macroGrams.rounded())) g de proteína, hidratos y grasa en \(item.weightG) g de alimento es imposible: revisa peso o macros.",
                    isCritical: true))
                continue
            }
            // 4. kcal y macros no cuadran (Atwater 4/4/9) → posible match erróneo.
            if item.kcal > 50, atwater > 0 {
                let deviation = abs(Double(item.kcal) - atwater) / max(Double(item.kcal), atwater)
                if deviation > atwaterTolerance {
                    warnings.append(.init(id: item.id, itemName: name,
                        message: "Las kcal (\(item.kcal)) no cuadran con sus macros (~\(Int(atwater.rounded()))): puede ser el alimento equivocado.",
                        isCritical: false))
                    continue
                }
            }
            // 5. Perfil de grasa pura (0 prot, 0 carbs) en un ítem con peso: suele ser
            //    un match de aceite cuando se buscaba el alimento entero. Si el nombre
            //    YA es un aceite/grasa, es legítimo y no se avisa.
            let lower = item.name.lowercased()
            let isDeclaredFat = ["oil", "aceite", "butter", "mantequilla", "manteca",
                                 "lard", "ghee", "margarina", "margarine"].contains { lower.contains($0) }
            if item.weightG > 0, item.fatG > 10, item.proteinG == 0, item.carbsG == 0, !isDeclaredFat {
                warnings.append(.init(id: item.id, itemName: name,
                    message: "Perfil de grasa pura (0 proteína, 0 carbos): ¿se coló un aceite en vez del alimento?",
                    isCritical: false))
            }
        }
        return warnings
    }
}
