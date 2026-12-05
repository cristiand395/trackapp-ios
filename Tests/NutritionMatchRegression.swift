// Ejecuta: ./verify-nutrition-match.sh
import Foundation
// Casos reales de búsquedas de USDA que dieron el alimento equivocado (historial
// de julio a noviembre de 2026, corregido el 2026-11-29).

@main
struct NutritionMatchRegression {
    static func n(_ k: Double, _ p: Double, _ c: Double, _ f: Double) -> USDANutrition {
        USDANutrition(kcal: k, proteinG: p, carbsG: c, fatG: f)
    }

    static func main() {
        var failed = 0
        func expect(_ label: String, _ got: USDANutrition?, _ want: USDANutrition?) {
            if got != want { failed += 1; print("FALLA \(label): \(String(describing: got)) ≠ \(String(describing: want))") }
        }

        let riceCooked = n(130, 2.7, 28.2, 0.3)
        // Arroz glutinoso (97) y arroz crudo (360) descartados; el cocido sí vale.
        expect("arroz", NutritionMatch.choose(candidates: [n(97, 2, 21, 0.2), n(360, 7, 80, 1), n(130, 2.7, 28, 0.3)],
                                              expected: riceCooked), n(130, 2.7, 28, 0.3))
        // Ningún candidato se parece: vale la estimación.
        expect("arroz sin candidato bueno", NutritionMatch.choose(candidates: [n(97, 2, 21, 0.2)], expected: riceCooked), riceCooked)
        // Pechuga con 18 g de hidratos frente a la pechuga real.
        let breast = n(165, 31, 0, 3.6)
        expect("pechuga", NutritionMatch.choose(candidates: [n(252, 16, 18, 13)], expected: breast), breast)
        // Kcal a 0 con macros: imposible, se salta.
        expect("plátano a 0", NutritionMatch.choose(candidates: [n(0, 1.1, 23, 0.3), n(89, 1.1, 22.8, 0.3)],
                                                    expected: n(89, 1.1, 23, 0.3)), n(89, 1.1, 22.8, 0.3))
        // Sin estimación: el primero posible (la avena a 123 kcal con 18 g de proteína no lo es).
        expect("avena sin estimación", NutritionMatch.choose(candidates: [n(123, 18, 46, 5), n(379, 13, 68, 6.5)], expected: nil),
               n(379, 13, 68, 6.5))
        // La cerveza tiene más kcal que sus macros (alcohol): es posible.
        expect("cerveza", NutritionMatch.choose(candidates: [n(43, 0.5, 3.6, 0)], expected: n(43, 0.5, 3.5, 0)), n(43, 0.5, 3.6, 0))
        // Diferencias pequeñas se aceptan (USDA 58 frente a estimación 52).
        expect("manzana", NutritionMatch.choose(candidates: [n(58, 0.4, 13.6, 0.2)], expected: n(52, 0.3, 14, 0.2)), n(58, 0.4, 13.6, 0.2))
        // Nada encontrado y sin estimación.
        expect("vacío", NutritionMatch.choose(candidates: [], expected: nil), nil)

        if failed > 0 { print("\(failed) casos fallidos"); exit(1) }
        print("NutritionMatch: 8 casos OK")
    }
}
