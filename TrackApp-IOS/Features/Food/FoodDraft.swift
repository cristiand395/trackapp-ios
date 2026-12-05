//
//  FoodDraft.swift
//  TrackApp-IOS
//
//  Borrador editable de comida (§10.3): estado común al que convergen los 4 modos
//  de entrada. El desglose es la fuente de verdad; los totales se recalculan de él.
//

import Foundation
import Observation

@Observable
final class FoodDraft: Identifiable {
    let id = UUID()
    var name: String
    var items: [FoodBreakdownItem]
    var source: FoodSource

    /// Base para escalar cuando viene de un guardado. nil = borrador "desanclado"
    /// (entrada manual o editado a mano): desaparece el selector de ración/gramos.
    var savedBase: [FoodBreakdownItem]?
    var savedKind: SavedMealKind?
    /// SavedMeal de origen (para incrementar `timesUsed` al guardar).
    var originSavedMealID: UUID?

    var ration: Double = 1        // ×0.5 / ×1 / ×2 (meal)
    var grams: Int = 100          // gramos (supplement), factor = grams/100

    var saveAsFavorite = false
    var favoriteName = ""
    /// El nombre lo puso la app (el análisis, "Plato combinado"…), no el usuario.
    /// Mientras siga siendo automático, el nombre que se escriba para el favorito
    /// vale también para el registro del día: nadie espera bautizar dos veces.
    var nameIsAutomatic = true
    /// Aviso del análisis (p. ej. divergencia con el total declarado por la receta).
    var analysisNote: String?
    /// Preparación, si el guardado de origen es una receta.
    var steps = ""
    /// Unidades del guardado de origen (rebanada, almendra…) para elegir cantidad.
    var portions: [FoodPortion] = []
    /// Ficha del producto (código de barras o etiqueta leída) para el favorito.
    var brand = ""
    var ingredients = ""
    /// La app añadió «(lácteo)» al nombre (prueba sin lácteos).
    var dairyMarked = false
    /// Preparaciones posibles por ítem (pechuga a la plancha / empanada…), para
    /// preguntar cuál es; `chosenVariant` = la aplicada (0 = la que eligió Gemini).
    var variants: [UUID: [FoodVariant]] = [:]
    var chosenVariant: [UUID: Int] = [:]

    init(name: String = "", items: [FoodBreakdownItem] = [], source: FoodSource = .manual,
         savedBase: [FoodBreakdownItem]? = nil, savedKind: SavedMealKind? = nil,
         originSavedMealID: UUID? = nil) {
        self.name = name
        self.items = items
        self.source = source
        self.savedBase = savedBase
        self.savedKind = savedKind
        self.originSavedMealID = originSavedMealID
    }

    // MARK: - Derivados

    var totals: FoodTotals { FoodMath.computeTotals(items) }
    var isFromSaved: Bool { savedBase != nil }
    var canSave: Bool { !items.isEmpty }

    /// Peso total (g) de la base guardada; nil si la base no tiene pesos (comidas
    /// creadas a mano solo con macros). Es la referencia del escalado por gramos.
    var baseTotalWeightG: Int? {
        guard let base = savedBase else { return nil }
        let total = base.reduce(0) { $0 + $1.weightG }
        return total > 0 ? total : nil
    }

    /// Kcal por 100 g de la comida base (para mostrar "≈ X kcal / 100 g").
    var baseKcalPer100: Int? {
        guard let base = savedBase, let w = baseTotalWeightG, w > 0 else { return nil }
        let kcal = base.reduce(0) { $0 + $1.kcal }
        return Int((Double(kcal) * 100 / Double(w)).rounded())
    }

    // MARK: - Escalado (solo si sigue anclado a un guardado)

    func applyRation(_ r: Double) {
        ration = r
        rescaleFromBase()
    }

    func applyGrams(_ g: Int) {
        grams = max(1, g)
        rescaleFromBase()
    }

    private func rescaleFromBase() {
        guard let base = savedBase else { return }
        let factor: Double
        if savedKind == .supplement {
            factor = Double(grams) / 100.0            // suplementos: base por 100 g
        } else if let baseW = baseTotalWeightG {
            factor = Double(grams) / Double(baseW)    // comidas: gramos vs peso total base
        } else {
            factor = ration                            // sin pesos: ración clásica
        }
        items = FoodMath.scaleBreakdown(base, factor: factor)
    }

    // MARK: - Edición manual (desancla del guardado)

    private func detachIfNeeded() {
        guard savedBase != nil else { return }
        savedBase = nil
        savedKind = nil
        ration = 1
    }

    func updateItem(_ index: Int, _ transform: (inout FoodBreakdownItem) -> Void) {
        guard items.indices.contains(index) else { return }
        detachIfNeeded()
        transform(&items[index])
    }

    func addEmptyItem() {
        detachIfNeeded()
        items.append(FoodBreakdownItem(name: "", weightG: 0, kcal: 0, proteinG: 0, carbsG: 0, fatG: 0, fiberG: 0))
    }

    /// Añade una comida/suplemento guardado como INGREDIENTE del plato ("armar
    /// plato"). Luego sus gramos se ajustan en el desglose y reescalan solos.
    func addIngredient(from meal: SavedMeal, grams: Double? = nil) {
        detachIfNeeded()
        items.append(FoodDraft.ingredient(from: meal, grams: grams))
    }

    /// Ítem de desglose desde un guardado, escalado a los gramos pedidos.
    /// grams nil/<=0 → ración completa (comidas) o 30 g (suplementos).
    static func ingredient(from meal: SavedMeal, grams: Double?) -> FoodBreakdownItem {
        let baseW = (meal.breakdown ?? []).reduce(0) { $0 + $1.weightG }
        let requested = grams ?? 0
        let factor: Double
        let shownWeight: Int
        if meal.kind == .supplement {
            let g = requested > 0 ? requested : 30   // dosis típica por defecto
            factor = g / 100                          // suplementos: base por 100 g
            shownWeight = Int(g.rounded())
        } else if baseW > 0, requested > 0 {
            factor = requested / Double(baseW)
            shownWeight = Int(requested.rounded())
        } else {
            factor = 1                                // ración completa
            shownWeight = baseW
        }
        return FoodBreakdownItem(
            name: meal.name, weightG: shownWeight,
            kcal: Int((Double(meal.kcal) * factor).rounded()),
            proteinG: FoodMath.round1(meal.proteinG * factor),
            carbsG: FoodMath.round1(meal.carbsG * factor),
            fatG: FoodMath.round1(meal.fatG * factor),
            fiberG: FoodMath.round1(meal.fiberG * factor))
    }

    func deleteItem(_ index: Int) {
        guard items.indices.contains(index) else { return }
        detachIfNeeded()
        items.remove(at: index)
    }

    // MARK: - Constructores desde un guardado

    static func fromSavedMeal(_ meal: SavedMeal) -> FoodDraft {
        let base: [FoodBreakdownItem]
        if let bd = meal.breakdown, !bd.isEmpty {
            base = bd
        } else {
            // Sintetizar 1 ítem con weightG = 0 desde los macros (§10.2).
            base = [FoodBreakdownItem(name: meal.name, weightG: 0, kcal: meal.kcal,
                                      proteinG: meal.proteinG, carbsG: meal.carbsG, fatG: meal.fatG,
                                      fiberG: meal.fiberG)]
        }
        let draft = FoodDraft(name: meal.name, items: base, source: .saved,
                              savedBase: base, savedKind: .meal, originSavedMealID: meal.id)
        draft.grams = draft.baseTotalWeightG ?? 100   // ×1 = el peso total de la base
        draft.steps = meal.steps
        draft.ingredients = meal.ingredients
        draft.startWithPortion(meal.portions)
        draft.markDairy(draft.detectsDairy)
        return draft
    }

    /// Desde un producto escaneado (Open Food Facts). Base = macros por 100 g;
    /// cantidad inicial = ración del producto o 100 g. Reutiliza el selector de
    /// gramos del preview para reescalar.
    static func fromProduct(_ product: FoodProduct) -> FoodDraft {
        let base = [FoodBreakdownItem(
            name: product.name, weightG: 100,
            kcal: Int(product.kcal100.rounded()),
            proteinG: FoodMath.round1(product.protein100),
            carbsG: FoodMath.round1(product.carbs100),
            fatG: FoodMath.round1(product.fat100),
            fiberG: FoodMath.round1(product.fiber100)
        )]
        // Clamp ANTES de escalar: una ración sub-gramo ("0.33 l" mal parseada)
        // pondría factor 0 y dejaría el desglose a ceros con la UI mostrando 1 g.
        let grams = max(1, Int((product.servingGrams ?? 100).rounded()))
        let draft = FoodDraft(name: product.name, items: FoodMath.scaleBreakdown(base, factor: Double(grams) / 100),
                              source: .barcode, savedBase: base, savedKind: .supplement)
        draft.grams = grams
        draft.brand = product.brand ?? ""
        draft.ingredients = product.ingredients ?? ""
        draft.markDairy(product.containsMilk ?? draft.detectsDairy)
        return draft
    }

    /// Desde una comida ya registrada (para editarla). Desglose editable a mano y
    /// anclado a sí mismo como base: así el selector de ración (×0.5/×1/×2) también
    /// está disponible al editar ("solo me comí la mitad").
    static func fromLog(_ log: FoodLog) -> FoodDraft {
        let items: [FoodBreakdownItem]
        if let bd = log.breakdown, !bd.isEmpty {
            items = bd
        } else {
            items = [FoodBreakdownItem(name: log.foodDescription, weightG: 0, kcal: log.kcal,
                                       proteinG: log.proteinG, carbsG: log.carbsG, fatG: log.fatG,
                                       fiberG: log.fiberG)]
        }
        let draft = FoodDraft(name: log.foodDescription, items: items, source: log.source,
                              savedBase: items, savedKind: .meal)
        draft.grams = draft.baseTotalWeightG ?? 100
        return draft
    }

    static func fromSupplement(_ meal: SavedMeal) -> FoodDraft {
        // Base = 1 ítem por 100 g; grams inicial 100 (factor 1).
        let base: [FoodBreakdownItem]
        if let bd = meal.breakdown, let first = bd.first {
            base = [first]
        } else {
            base = [FoodBreakdownItem(name: meal.name, weightG: 100, kcal: meal.kcal,
                                      proteinG: meal.proteinG, carbsG: meal.carbsG, fatG: meal.fatG,
                                      fiberG: meal.fiberG)]
        }
        let d = FoodDraft(name: meal.name, items: base, source: .saved,
                          savedBase: base, savedKind: .supplement, originSavedMealID: meal.id)
        d.grams = 100
        d.ingredients = meal.ingredients
        d.startWithPortion(meal.portions)
        d.markDairy(d.detectsDairy)
        return d
    }

    /// Aplica una preparación al ítem conservando sus gramos.
    func applyVariant(_ index: Int, to id: UUID) {
        guard let list = variants[id], list.indices.contains(index),
              let i = items.firstIndex(where: { $0.id == id }) else { return }
        let v = list[index].per100
        let ratio = Double(items[i].weightG) / 100
        updateItem(i) {
            $0.kcal = Int((v.kcal * ratio).rounded())
            $0.proteinG = FoodMath.round1(v.proteinG * ratio)
            $0.carbsG = FoodMath.round1(v.carbsG * ratio)
            $0.fatG = FoodMath.round1(v.fatG * ratio)
            $0.fiberG = FoodMath.round1(v.fiberG * ratio)
        }
        chosenVariant[id] = index
    }

    /// Variantes de Gemini por posición del ítem (el desglose sigue el orden del parse).
    fileprivate func attachVariants(_ parse: MealParse) {
        for (item, parsed) in zip(items, parse.items) {
            guard let list = parsed.variants, list.count > 1 else { continue }
            variants[item.id] = list.map { FoodVariant(label: $0.label, per100: $0.per100.nutrition) }
            chosenVariant[item.id] = 0
        }
    }

    // MARK: - Lácteos (prueba sin lácteos del acné)

    /// Nombre, ingredientes y componentes mencionan leche como ingrediente.
    var detectsDairy: Bool {
        DairyCheck.containsMilk(([name, ingredients] + items.map(\.name)).joined(separator: ".\n"))
    }

    /// Convención acordada: «(lácteo)» en el nombre; Supabase lo lee como
    /// contains_dairy. Va en el borrador, así que se puede quitar si es un error.
    func markDairy(_ hasDairy: Bool) {
        guard hasDairy, !name.localizedCaseInsensitiveContains("lácteo") else { return }
        name += " (lácteo)"
        dairyMarked = true
        if analysisNote == nil { analysisNote = "Lleva lácteos: rompe la prueba sin lácteos. Quita «(lácteo)» del nombre si no es así." }
    }

    /// Con unidades definidas, se empieza por 1 unidad en vez de la ración base.
    private func startWithPortion(_ list: [FoodPortion]?) {
        portions = (list ?? []).filter { $0.grams > 0 }
        guard let first = portions.first, savedKind == .supplement || baseTotalWeightG != nil else { return }
        applyGrams(Int(first.grams.rounded()))
    }
}

// MARK: - Recálculo de nutrición (para ítems sospechosos)

enum NutritionRecalc {
    /// Vuelve a pedir a USDA los macros del ítem (por su nombre) y los reescala a su
    /// peso. nil si no hay API key, el ítem no tiene peso/nombre o USDA no lo encuentra.
    static func recalc(_ item: FoodBreakdownItem) async -> FoodBreakdownItem? {
        // Agua/hielo/café solo…: lo correcto es 0, sin consultar USDA.
        if ZeroCalorieFoods.matches(item.name) {
            var zeroed = item
            zeroed.kcal = 0; zeroed.proteinG = 0; zeroed.carbsG = 0; zeroed.fatG = 0; zeroed.fiberG = 0
            return zeroed
        }
        guard item.weightG > 0,
              !item.name.trimmingCharacters(in: .whitespaces).isEmpty,
              let usda = USDAClient.fromKeychain(),
              let n = await usda.nutrition(for: item.name) else { return nil }
        let ratio = Double(item.weightG) / 100
        var updated = item
        updated.kcal = Int((n.kcal * ratio).rounded())
        updated.proteinG = FoodMath.round1(n.proteinG * ratio)
        updated.carbsG = FoodMath.round1(n.carbsG * ratio)
        updated.fatG = FoodMath.round1(n.fatG * ratio)
        updated.fiberG = FoodMath.round1(n.fiberG * ratio)
        return updated
    }
}

/// Una preparación posible de un ítem, con sus valores por 100 g.
struct FoodVariant {
    let label: String
    let per100: USDANutrition
}

// MARK: - Analizador real (Gemini + USDA, §10.4)

enum MealAnalyzer {
    /// Analiza texto: Gemini parsea ítems → comidas GUARDADAS del usuario (valores
    /// propios, escalados a los gramos pedidos) o USDA para el resto.
    static func analyze(text: String, savedMeals: [SavedMeal] = []) async throws -> FoodDraft {
        guard let gemini = GeminiClient.fromKeychain() else { throw GeminiError.missingKey }
        let descriptors = savedMeals.map { meal -> String in
            let baseW = (meal.breakdown ?? []).reduce(0) { $0 + $1.weightG }
            switch (meal.kind, baseW > 0) {
            case (.supplement, _): return "«\(meal.name)» (suplemento, valores por 100 g)"
            case (.meal, true): return "«\(meal.name)» (comida, ración completa \(baseW) g)"
            case (.meal, false): return "«\(meal.name)» (comida, 1 ración, sin peso de referencia)"
            }
        }
        let parse = try await gemini.analyzeText(text, savedMeals: descriptors)
        let items = await breakdown(from: parse, savedMeals: savedMeals)
        let draft = FoodDraft(name: parse.name, items: items, source: .text)
        draft.attachVariants(parse)
        // Componentes guardados: sus ingredientes también cuentan.
        let savedIngredients = parse.items.compactMap { p in
            savedMeals.first { $0.name == p.saved_name }?.ingredients
        }.joined(separator: ".\n")
        draft.markDairy(parse.contains_dairy == true || draft.detectsDairy
                        || DairyCheck.containsMilk(text + ".\n" + savedIngredients))
        return draft
    }


    /// Analiza foto (+hint opcional).
    static func analyze(imageData: Data, mimeType: String = "image/jpeg", hint: String?) async throws -> FoodDraft {
        guard let gemini = GeminiClient.fromKeychain() else { throw GeminiError.missingKey }
        let parse = try await gemini.analyzePhoto(imageData: imageData, mimeType: mimeType, hint: hint)
        let items = await breakdown(from: parse)
        let draft = FoodDraft(name: parse.name, items: items, source: .photo)
        draft.attachVariants(parse)
        draft.markDairy(parse.contains_dairy == true || draft.detectsDairy
                        || DairyCheck.containsMilk(hint ?? ""))
        return draft
    }

    /// Receta con valores YA declarados (p. ej. del Coach): conserva SUS números y
    /// solo consulta USDA para los que falten. Así lo que promete la receta es lo
    /// que se registra (una sola fuente de verdad).
    static func analyzeRecipe(text: String) async throws -> FoodDraft {
        guard let gemini = GeminiClient.fromKeychain() else { throw GeminiError.missingKey }
        let parse = try await gemini.analyzeRecipe(text)
        let usda = USDAClient.fromKeychain()

        var items: [FoodBreakdownItem] = []
        for item in parse.items.prefix(FoodMath.maxFoodItems) {
            let weight = Int(item.weight_g.rounded())
            // Valores declarados → directos. Los que falten → USDA (o Atwater).
            var kcal = item.kcal
            var p = item.protein_g
            var c = item.carbs_g
            var f = item.fat_g
            var fib: Double? = nil
            if kcal == nil || p == nil || c == nil || f == nil,
               !ZeroCalorieFoods.matches(item.search_query),
               let n = await usda?.nutrition(for: item.search_query) {
                let ratio = item.weight_g / 100
                if p == nil { p = n.proteinG * ratio }
                if c == nil { c = n.carbsG * ratio }
                if f == nil { f = n.fatG * ratio }
                if kcal == nil { kcal = n.kcal * ratio }
                fib = n.fiberG * ratio
            }
            // Último recurso: derivar kcal de los macros declarados (4/4/9).
            if kcal == nil, (p ?? 0) + (c ?? 0) + (f ?? 0) > 0 {
                kcal = 4 * (p ?? 0) + 4 * (c ?? 0) + 9 * (f ?? 0)
            }
            items.append(FoodBreakdownItem(
                name: item.name, weightG: weight,
                kcal: Int((kcal ?? 0).rounded()),
                proteinG: FoodMath.round1(p ?? 0),
                carbsG: FoodMath.round1(c ?? 0),
                fatG: FoodMath.round1(f ?? 0),
                fiberG: FoodMath.round1(fib ?? 0)))
        }

        let draft = FoodDraft(name: parse.name, items: items, source: .text)
        draft.markDairy(draft.detectsDairy)
        // Verificación cruzada con el total que declara la receta.
        if let stated = parse.total_kcal_stated, stated > 0 {
            let total = Double(FoodMath.computeTotals(items).kcal)
            let deviation = abs(total - stated) / stated
            if deviation > 0.15 {
                draft.analysisNote = "La receta declaraba ~\(Int(stated.rounded())) kcal y el desglose suma \(Int(total.rounded())). Revisa los ingredientes antes de guardar."
            }
        }
        return draft
    }

    /// Por cada ítem (máx 25): comida guardada → escalar sus valores propios;
    /// resto → USDA en paralelo. USDA sin resultado → ítem a 0 (se corrige a mano).
    private static func breakdown(from parse: MealParse, savedMeals: [SavedMeal] = []) async -> [FoodBreakdownItem] {
        let items = Array(parse.items.prefix(FoodMath.maxFoodItems))
        let usda = USDAClient.fromKeychain()

        func findSaved(_ name: String) -> SavedMeal? {
            let norm = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            return savedMeals.first {
                $0.name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current) == norm
            }
        }

        return await withTaskGroup(of: (Int, FoodBreakdownItem).self) { group in
            for (index, parsed) in items.enumerated() {
                // Comida guardada: valores del usuario, sin USDA.
                if let savedName = parsed.saved_name, let meal = findSaved(savedName) {
                    let bd = FoodDraft.ingredient(from: meal, grams: parsed.weight_g)
                    group.addTask { (index, bd) }
                    continue
                }
                let query = parsed.search_query ?? parsed.saved_name ?? ""
                let weight = parsed.weight_g
                let expected = parsed.per100?.nutrition
                // MainActor: los tipos y helpers del módulo lo son por defecto; la
                // consulta USDA suspende, así que las búsquedas siguen en paralelo.
                group.addTask { @MainActor in
                    guard !query.isEmpty else {
                        return (index, FoodBreakdownItem(name: "Alimento", weightG: Int(weight.rounded()),
                                                         kcal: 0, proteinG: 0, carbsG: 0, fatG: 0, fiberG: 0))
                    }
                    // Agua/hielo…: 0 kcal por definición; buscarlos en USDA da falsos
                    // positivos ("water" → "water spinach").
                    if ZeroCalorieFoods.matches(query) {
                        return (index, FoodBreakdownItem(
                            name: query, weightG: Int(weight.rounded()),
                            kcal: 0, proteinG: 0, carbsG: 0, fatG: 0, fiberG: 0))
                    }
                    // USDA solo si se parece a la estimación de Gemini; sin clave
                    // o sin red, la estimación (mejor que dejar el ítem a 0).
                    let nutrition = await usda?.nutrition(for: query, expected: expected) ?? expected
                    let ratio = weight / 100
                    let bd = FoodBreakdownItem(
                        name: query,
                        weightG: Int(weight.rounded()),
                        kcal: Int(((nutrition?.kcal ?? 0) * ratio).rounded()),
                        proteinG: FoodMath.round1((nutrition?.proteinG ?? 0) * ratio),
                        carbsG: FoodMath.round1((nutrition?.carbsG ?? 0) * ratio),
                        fatG: FoodMath.round1((nutrition?.fatG ?? 0) * ratio),
                        fiberG: FoodMath.round1((nutrition?.fiberG ?? 0) * ratio)
                    )
                    return (index, bd)
                }
            }
            var results: [(Int, FoodBreakdownItem)] = []
            for await pair in group { results.append(pair) }
            return results.sorted { $0.0 < $1.0 }.map { $0.1 }
        }
    }
}
