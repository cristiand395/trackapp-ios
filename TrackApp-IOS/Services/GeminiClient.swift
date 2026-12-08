//
//  GeminiClient.swift
//  TrackApp-IOS
//
//  Cliente de IA (§13.1): análisis de comida (texto/foto), entreno y chat.
//  Proveedor principal Claude Haiku 5.5 (ClaudeTransport) y Gemini como respaldo.
//  Las API keys se leen del Keychain (§12.6).
//

import Foundation

/// Resultado del parseo de comida por Gemini (§10.4).
struct MealParse: Decodable {
    let name: String
    let items: [Item]
    /// Lleva leche o derivados como ingrediente (prueba sin lácteos del acné).
    let contains_dairy: Bool?
    struct Item: Decodable {
        let search_query: String?   // término USDA (componentes sueltos)
        let saved_name: String?     // nombre EXACTO de una comida guardada del usuario
        let weight_g: Double
        /// Valores típicos por 100 g según Gemini: filtro del resultado de USDA.
        let per100: Per100?
        /// Preparaciones posibles cuando no está claro cuál es (la primera = la elegida).
        let variants: [Variant]?
    }
    struct Variant: Decodable {
        let label: String
        let per100: Per100
    }
    struct Per100: Decodable {
        let kcal: Double, protein: Double, carbs: Double, fat: Double
        let fiber: Double?
        var nutrition: USDANutrition {
            USDANutrition(kcal: kcal, proteinG: protein, carbsG: carbs, fatG: fat, fiberG: fiber ?? 0)
        }
    }
}

enum GeminiError: LocalizedError {
    case missingKey
    case rateLimited(retrySeconds: Int?)
    case api(message: String)
    case badResponse

    var errorDescription: String? {
        switch self {
        case .missingKey:
            "Configura una API key de Anthropic o de Gemini en Ajustes."
        case .rateLimited(let secs):
            secs != nil ? "Límite de la IA alcanzado. Espera \(secs!)s."
                        : "Límite de la IA alcanzado. Inténtalo en un momento."
        case .api(let message):
            "No se pudo analizar: \(String(message.prefix(220)))"
        case .badResponse:
            "No se pudo analizar: respuesta inesperada de la IA."
        }
    }
}

struct GeminiClient {
    /// Key de Google AI Studio (respaldo); nil si no está configurada.
    let apiKey: String?
    /// Key de Anthropic (proveedor principal, Claude Haiku 5.5); nil si no está configurada.
    let anthropicKey: String?
    // 3.8 Flash (GA sep 2026) para texto, chat del Coach y fotos: el Flash más listo,
    // mismo precio que 3.6 Flash y mejor en visión. Con billing activo el coste con
    // el uso real (1 foto + 3 consultas/día) ronda $1/mes.
    private let model = "gemini-3.8-flash"
    // Fotos (plato y tabla nutricional). Separado por si conviene divergir más adelante.
    private let visionModel = "gemini-3.8-flash"
    // Si el modelo principal está saturado (503) o sin cuota (429), se reintenta una vez
    // y luego se prueban estos en orden: calidad parecida y cuota/carga independientes.
    private let fallbackModels = ["gemini-3.7-flash", "gemini-3.6-flash"]
    // Estados que indican saturación o cuota agotada, no un error de la petición.
    private static let retryableStatuses: Set<Int> = [429, 500, 503, 504]
    // Las fotos con thinking MEDIUM pueden pasar de los 60 s por defecto de
    // URLSession.shared; con 90 s por intento hay margen sin colgar la UI.
    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 90
        config.timeoutIntervalForResource = 180
        return URLSession(configuration: config)
    }()

    /// nil solo si no hay ninguna de las dos keys.
    static func fromKeychain() -> GeminiClient? {
        func key(_ k: KeychainStore.Key) -> String? {
            guard let value = KeychainStore.get(k)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !value.isEmpty else { return nil }
            return value
        }
        let gemini = key(.gemini), anthropic = key(.anthropic)
        guard gemini != nil || anthropic != nil else { return nil }
        return GeminiClient(apiKey: gemini, anthropicKey: anthropic)
    }

    private func endpoint(model: String) -> URL {
        URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent")!
    }

    // MARK: - Análisis de comida

    func analyzeText(_ description: String, savedMeals: [String] = []) async throws -> MealParse {
        let savedBlock = savedMeals.isEmpty ? "" : """

        USER'S SAVED MEALS (when the text clearly references one, use saved_name with its EXACT name and do NOT decompose it):
        \(savedMeals.map { "- \($0)" }.joined(separator: "\n"))
        """
        let prompt = """
        You are a nutrition expert. Given a meal description in any language, identify each food component and estimate its weight in grams.
        Return ONLY valid JSON:
        {"name":"nombre corto del plato en español (máx 40 caracteres)","items":[{"search_query":"english term for USDA search","saved_name":null,"weight_g":100,"per100":{"kcal":130,"protein":2.7,"carbs":28.2,"fat":0.3,"fiber":0.4},"variants":null}],"contains_dairy":false}
        \(savedBlock)
        Rules:
        - per100: typical values per 100 g of that item AS EATEN (cooked rice ≈ 130 kcal, cooked chicken breast ≈ 165 kcal with 31 g protein and 0 carbs), from standard food tables (BEDCA, USDA). Omit it (null) for saved_name items.
        - Rice, pasta, noodles, legumes, quinoa, couscous and oats in a dish are ALWAYS cooked as eaten (cooked white rice ≈ 130 kcal/100 g), never raw or dry, unless the text says "crudo", "en seco" or "sin cocinar" (porridge oats in the text = cooked weight unless grams of dry oats are given).
        - variants: only when an item has common preparations whose kcal differ by more than ~15% and the text or photo does not make clear which one (e.g. chicken breast: "A la plancha" / "Empanada" / "Con piel"; egg: "Cocido" / "Frito"; potatoes: "Cocidas" / "Fritas"). 2-3 options with short Spanish labels and their per100; the FIRST is your pick and must match the item's per100. Never offer raw or dry variants for the cooked foods above. Otherwise null.
        - contains_dairy: true if any component has cow/goat/sheep milk or a milk derivative as an ingredient (milk, cheese, yogurt, kefir, cream, butter, whey, milk-based shakes or sauces like béchamel). Plant drinks and mere traces are false.
        - name: short Spanish meal name (e.g. "Huevos fritos con tostada", "Pollo a la plancha con arroz")
        - If a component matches a SAVED MEAL (any wording), output {"saved_name":"<exact name>","search_query":null,"weight_g":<grams eaten>}. "una ración"/"un <nombre>" → its full-portion grams from the list; "medio/media" → half; explicit grams → those. If the saved meal has no gram reference, use weight_g 0 for one full portion.
        - Everything else: {"search_query":"english term for USDA","saved_name":null,"weight_g":...} with realistic weights and cooking method in the query.
        - Split mixed NON-saved dishes into components
        - Do NOT include plain water, ice, black coffee or other zero-calorie liquids as items

        Meal: "\(description)"
        """
        let body: [String: Any] = [
            "contents": [["parts": [["text": prompt]]]],
            "generationConfig": ["responseMimeType": "application/json"]
        ]
        return try decodeMeal(from: try await send(body))
    }

    func analyzePhoto(imageData: Data, mimeType: String, hint: String?) async throws -> MealParse {
        let hintLine = (hint?.isEmpty == false)
            ? "The user says this is: \"\(hint!)\". Use this to identify the food items, but estimate weights and portions from the photo."
            : "Identify all food items from the photo."
        let prompt = """
        You are a nutrition expert analyzing a meal photo. \(hintLine)
        First make a complete inventory: every distinct edible item visible — mains, sides, bread, sauces, dressings, visible cooking fat (oil/butter), toppings and caloric drinks. Then estimate each item's weight in grams from the photo, using visible size references for scale (a standard dinner plate is ~26 cm across, a fork ~19 cm, a spoon bowl ~4 cm wide) and the food's height/depth, not just the area it covers.
        Return ONLY valid JSON:
        {"name":"nombre corto del plato en español (máx 40 caracteres)","items":[{"search_query":"english term for USDA search","weight_g":100,"per100":{"kcal":130,"protein":2.7,"carbs":28.2,"fat":0.3,"fiber":0.4},"variants":null}],"contains_dairy":false}

        Rules:
        - per100: typical values per 100 g of that item AS EATEN (cooked rice ≈ 130 kcal, cooked chicken breast ≈ 165 kcal with 31 g protein and 0 carbs), from standard food tables (BEDCA, USDA). Omit it (null) for saved_name items.
        - Rice, pasta, noodles, legumes, quinoa, couscous and oats in a dish are ALWAYS cooked as eaten (cooked white rice ≈ 130 kcal/100 g), never raw or dry, unless the text says "crudo", "en seco" or "sin cocinar" (porridge oats in the text = cooked weight unless grams of dry oats are given).
        - variants: only when an item has common preparations whose kcal differ by more than ~15% and the text or photo does not make clear which one (e.g. chicken breast: "A la plancha" / "Empanada" / "Con piel"; egg: "Cocido" / "Frito"; potatoes: "Cocidas" / "Fritas"). 2-3 options with short Spanish labels and their per100; the FIRST is your pick and must match the item's per100. Never offer raw or dry variants for the cooked foods above. Otherwise null.
        - contains_dairy: true if any visible item (or the hint) has milk or a milk derivative as an ingredient (cheese, yogurt, cream, butter, milk-based sauce). Plant drinks are false.
        - name: short Spanish meal name (e.g. "Tortilla con ensalada", "Salmón con verduras")
        - Use English search terms for USDA FoodData Central
        - weight_g: realistic COOKED weight as served, judged against the scale references
        - Include cooking method in the query if visible (grilled, fried, breaded...)
        - Split mixed dishes into components; do not merge distinct foods into one item
        - Sauces/dressings/visible oil count as their own items with small realistic weights
        - Do NOT include plain water, ice, black coffee or other zero-calorie liquids as items
        """
        let body: [String: Any] = [
            "contents": [["parts": [
                ["inlineData": ["mimeType": mimeType, "data": imageData.base64EncodedString()]],
                ["text": prompt]
            ]]],
            // Resolución alta = reencuadre con zoom (más detalle para porciones);
            // thinking MEDIUM mejora la estimación a cambio de un par de segundos.
            "generationConfig": [
                "responseMimeType": "application/json",
                "mediaResolution": "MEDIA_RESOLUTION_HIGH",
                "thinkingConfig": ["thinkingLevel": "MEDIUM"]
            ]
        ]
        return try decodeMeal(from: try await send(body, model: visionModel))
    }

    // MARK: - Plan semanal de comidas

    struct WeekPlanParse: Decodable {
        struct Meal: Decodable {
            struct Item: Decodable {
                let name: String
                let grams: Double
                let kcal: Double
                let protein_g: Double?
                let carbs_g: Double?
                let fat_g: Double?
            }
            let id: String
            let slot: String
            let title: String
            let items: [Item]
        }
        struct ShoppingCategory: Decodable {
            let category: String
            let entries: [String]
        }
        let meals: [Meal]
        let schedule: [String: [String]]
        let shopping_list: [ShoppingCategory]?
        let note: String?
    }

    /// Genera un plan semanal por rotación de comidas (compacto) + lista de compra.
    func generateWeekPlan(targetKcal: Int, targetProteinG: Int, slots: [String],
                          savedFoods: [String], baseIngredients: [String],
                          avoid: String?) async throws -> WeekPlanParse {
        let slotsLine = slots.joined(separator: ", ")
        let savedBlock = savedFoods.isEmpty ? "none" : savedFoods.joined(separator: "\n- ")
        let baseBlock = baseIngredients.isEmpty ? "none" : baseIngredients.joined(separator: ", ")
        let prompt = """
        You are a nutrition meal-planner. Build a 7-day rotation meal plan in SPANISH.
        DAILY TARGET: \(targetKcal) kcal and \(targetProteinG) g protein (aim each day within ±5%).
        DAILY MEAL SLOTS (in order): \(slotsLine).
        USER'S SAVED FOODS (STRONGLY prefer these; use their EXACT stated values, scaled by grams):
        - \(savedBlock)
        BASE INGREDIENTS he likes/keeps at home: \(baseBlock)
        FOODS TO AVOID: \(avoid ?? "none")

        Return ONLY valid JSON:
        {"meals":[{"id":"M1","slot":"desayuno","title":"Avena con plátano","items":[{"name":"Avena","grams":100,"kcal":389,"protein_g":16.9,"carbs_g":66.3,"fat_g":6.9}]}],
         "schedule":{"lunes":["M1","M2"],"martes":["M1","M3"],"miercoles":[],"jueves":[],"viernes":[],"sabado":[],"domingo":[]},
         "shopping_list":[{"category":"Proteínas","entries":["Pollo entero 1,4 kg"]}],
         "note":"consejo breve"}

        Rules:
        - Create 8-14 DISTINCT meals total (meal-prep friendly: meals repeat across the week via the schedule). Each day's schedule lists one meal id per slot, in slot order, and its meals must sum close to the daily target.
        - Every item: realistic grams + kcal/protein_g/carbs_g/fat_g for THAT amount. For saved foods use the stated values scaled exactly.
        - shopping_list: aggregate ALL ingredients for the FULL WEEK (multiply by number of appearances) into categories (Proteínas, Carbohidratos, Verduras y fruta, Lácteos, Grasas y otros) with total quantities. Do not include water/salt/spices.
        - Spanish names throughout. Keys of schedule EXACTLY: lunes, martes, miercoles, jueves, viernes, sabado, domingo.
        """
        let body: [String: Any] = [
            "contents": [["parts": [["text": prompt]]]],
            "generationConfig": ["responseMimeType": "application/json", "maxOutputTokens": 8192]
        ]
        let reply = try await send(body)
        guard let out = cleanedText(reply), let json = out.data(using: .utf8),
              let parse = try? JSONDecoder().decode(WeekPlanParse.self, from: json) else {
            throw GeminiError.badResponse
        }
        return parse
    }

    // MARK: - Receta del Coach (conserva SUS números, no re-estima)

    struct RecipeParse: Decodable {
        struct Item: Decodable {
            let name: String            // nombre en español para mostrar
            let search_query: String    // término inglés para USDA (solo si faltan valores)
            let weight_g: Double
            let kcal: Double?
            let protein_g: Double?
            let carbs_g: Double?
            let fat_g: Double?
            let fiber_g: Double?
        }
        let name: String
        let total_kcal_stated: Double?  // total que la receta declara, si lo dice
        let items: [Item]
    }

    /// Parsea una RECETA que ya trae valores nutricionales (p. ej. del Coach):
    /// conserva los números DECLARADOS en el texto en vez de re-estimarlos.
    func analyzeRecipe(_ text: String) async throws -> RecipeParse {
        let prompt = """
        You are a nutrition expert. The text below is a recipe that ALREADY STATES nutrition values for its ingredients. Extract the ingredients PRESERVING the stated numbers — do NOT re-estimate anything that is stated.
        Return ONLY valid JSON:
        {"name":"nombre corto de la receta en español","total_kcal_stated":1365,"items":[{"name":"Arroz blanco (seco)","search_query":"white rice dry","weight_g":150,"kcal":540,"protein_g":null,"carbs_g":120,"fat_g":null,"fiber_g":null}]}

        Rules:
        - One item per ingredient, with its weight in grams (convert units: "1 lata de atún" ≈ 100 g drained, "1 plátano grande" ≈ 120 g).
        - kcal/protein_g/carbs_g/fat_g: copy the values EXACTLY as stated in the text for that ingredient. Use null ONLY for values the text does not state.
        - Note whether weights are DRY or COOKED and keep the stated kcal consistent with them (e.g. "150g arroz (seco): 540 kcal" → weight_g 150, kcal 540).
        - total_kcal_stated: the total kcal the recipe claims, or null.
        - search_query: English USDA search term (used only to fill missing values).
        """
        let body: [String: Any] = [
            "contents": [["parts": [["text": prompt + "\n\nRECIPE:\n\"\"\"\(String(text.prefix(4000)))\"\"\""]]]],
            "generationConfig": ["responseMimeType": "application/json"]
        ]
        let reply = try await send(body)
        guard let out = cleanedText(reply), let json = out.data(using: .utf8),
              let parse = try? JSONDecoder().decode(RecipeParse.self, from: json) else {
            throw GeminiError.badResponse
        }
        return parse
    }

    // MARK: - Tabla nutricional (lectura exacta, sin USDA)

    /// Valores de una tabla nutricional leída de una foto, por 100 g/ml.
    struct NutritionLabel {
        let name: String
        let kcal100: Double
        let protein100: Double
        let carbs100: Double
        let fat100: Double
        let fiber100: Double
        let servingG: Double?
        let brand: String
        /// Lista de ingredientes tal como viene en el envase ("" si no sale en las fotos).
        let ingredients: String
        /// Leche como ingrediente (no trazas), según la etiqueta.
        let containsMilk: Bool
    }

    /// Lee una tabla nutricional fotografiada y devuelve sus valores EXACTOS
    /// (no estimados). Lanza error claro si la foto no es una tabla.
    func analyzeLabel(images: [Data], mimeType: String) async throws -> NutritionLabel {
        let prompt = """
        You are reading a food package from one or two photos: the NUTRITION FACTS table (tabla nutricional) and, if shown, the ingredient list and the front. Extract the printed values EXACTLY — do NOT estimate or invent anything.
        Return ONLY valid JSON:
        {"name":"nombre corto del producto en español (máx 40 caracteres), sin la marca","brand":"marca si se ve, si no \"\"","kcal_100g":0,"protein_100g":0,"carbs_100g":0,"fat_100g":0,"fiber_100g":0,"serving_g":null,"ingredients":"","contains_milk":false}

        Rules:
        - Prefer the per-100g (or per-100ml) column if present; copy its values exactly.
        - If only per-serving values are printed, convert to per-100g using the serving size.
        - kcal_100g: use kcal; if the label only shows kJ, divide by 4.184.
        - protein/carbs/fat: TOTAL values ("hidratos de carbono" totales, "grasas" totales — not just sugars/saturated).
        - fiber_100g: "fibra alimentaria" if printed; 0 if the label doesn't list it.
        - serving_g: serving size in grams or ml if printed ("ración de 30 g" → 30), else null.
        - ingredients: copy the ingredient list exactly as printed (Spanish if available), including the "puede contener" line; "" if no photo shows it.
        - contains_milk: true only if milk or a milk derivative (leche, nata, mantequilla, queso, yogur, suero, lactosa, caseína…) is an INGREDIENT. Traces ("puede contener leche") and plant drinks ("leche de coco") are false.
        - If no photo shows a nutrition table, return exactly {"error":"not_a_label"}.
        """
        let body: [String: Any] = [
            "contents": [["parts":
                images.prefix(2).map { ["inlineData": ["mimeType": mimeType, "data": $0.base64EncodedString()]] as [String: Any] }
                + [["text": prompt]]
            ]],
            // Resolución alta para leer la letra pequeña de la tabla.
            "generationConfig": [
                "responseMimeType": "application/json",
                "mediaResolution": "MEDIA_RESOLUTION_HIGH"
            ]
        ]
        let reply = try await send(body, model: visionModel)
        guard let text = cleanedText(reply), let jsonData = text.data(using: .utf8) else {
            throw GeminiError.badResponse
        }
        struct Raw: Decodable {
            let name: String?
            let kcal_100g: Double?
            let protein_100g: Double?
            let carbs_100g: Double?
            let fat_100g: Double?
            let fiber_100g: Double?
            let serving_g: Double?
            let brand: String?
            let ingredients: String?
            let contains_milk: Bool?
            let error: String?
        }
        guard let raw = try? JSONDecoder().decode(Raw.self, from: jsonData) else {
            throw GeminiError.badResponse
        }
        if raw.error != nil {
            throw GeminiError.api(message: "la foto no parece una tabla nutricional. Enfoca la tabla de valores y repite.")
        }
        guard let kcal = raw.kcal_100g, kcal >= 0 else { throw GeminiError.badResponse }
        let name = (raw.name?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
        return NutritionLabel(
            name: name ?? "Producto",
            kcal100: kcal,
            protein100: max(0, raw.protein_100g ?? 0),
            carbs100: max(0, raw.carbs_100g ?? 0),
            fat100: max(0, raw.fat_100g ?? 0),
            fiber100: max(0, raw.fiber_100g ?? 0),
            servingG: raw.serving_g.flatMap { $0 > 0 ? $0 : nil },
            brand: raw.brand?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            ingredients: raw.ingredients?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            containsMilk: raw.contains_milk ?? false
        )
    }

    // MARK: - Entreno: reconocer ejercicio y parsear resumen de sesión

    /// Implicación de un músculo tal como la devuelve la IA.
    struct MuscleJSON: Decodable {
        let muscle: String
        let pct: Int
    }

    struct ExerciseMatch: Decodable {
        /// Nombre EXACTO del banco si el ejercicio ya existe (con otro nombre); nil si es nuevo.
        let existing: String?
        let canonical: String
        let aliases: [String]?
        let kind: String?
        let equipment: String?
        let family: String?
        let compound: Bool?
        let muscles: [MuscleJSON]?
        let instructions: [String]?
        let tips: [String]?
    }

    /// Tokens de músculo fino válidos (raw values de `Muscle`).
    private static let muscleList = Muscle.allCases.map(\.rawValue).joined(separator: ", ")
    private static let equipmentList = Equipment.allCases.map(\.rawValue).joined(separator: ", ")

    /// Esquema y reglas comunes para describir un ejercicio nuevo.
    private static let exerciseRules = """
    - kind: "pesas" (external load), "calistenia" (bodyweight/rings/bar), or "movilidad" (stretching/mobility drills).
    - equipment: main equipment, EXACTLY one of: \(equipmentList).
    - family: short Spanish name grouping variants (e.g. "Press banca" for barbell and dumbbell bench press).
    - compound: true if multi-joint.
    - muscles: every muscle that contributes, with pct = share of the work, summing 100. Use EXACTLY these tokens: \(muscleList).
      Example bench press with barbell: pechoMedio 45, pechoInferior 10, pechoSuperior 10, triceps 20, deltoideAnterior 15.
    - instructions: 4-6 short technique steps in Spanish (imperative). tips: 2-3 common mistakes or cues in Spanish.
    """

    /// Convierte la implicación de la IA en `MuscleShare` (tokens desconocidos se descartan).
    static func shares(from muscles: [MuscleJSON]?) -> [MuscleShare] {
        (muscles ?? [])
            .compactMap { m in Muscle.fromLoose(m.muscle).map { MuscleShare(muscle: $0, pct: m.pct) } }
            .normalized()
    }

    /// Reconoce un nombre de ejercicio escrito por el usuario (cualquier idioma o
    /// nombre de máquina) → nombre canónico + alias + equipo + implicación + técnica.
    func matchExercise(name: String, bank: [String] = []) async throws -> ExerciseMatch {
        let known = bank.isEmpty ? "(empty)" : bank.joined(separator: " | ")
        let prompt = """
        You are a strength-training expert. The user typed an exercise name (any language, possibly a gym/machine-specific name, possibly with typos): "\(name)"
        USER'S EXERCISE BANK (canonical — aliases): \(known)
        Identify the exercise and return ONLY valid JSON:
        {"existing":null,"canonical":"nombre canónico corto en español","aliases":["otros nombres"],"kind":"pesas","equipment":"polea","family":"Jalón","compound":true,"muscles":[{"muscle":"dorsal","pct":55}],"instructions":["..."],"tips":["..."]}

        Rules:
        - existing: if it is the SAME exercise as one in the BANK (same movement AND same equipment, any wording/alias/typo), put that bank canonical name EXACTLY; else null. Different equipment = different exercise (barbell vs dumbbell bench press are different).
        - canonical: the most common Spanish name (short, capitalized first letter). Variants with different equipment are different exercises: include the equipment when it matters ("Press banca con mancuernas").
        - aliases: 3-8 alternative names people use (Spanish AND English, gym slang, machine names), NOT repeating the canonical.
        \(Self.exerciseRules)
        """
        let body: [String: Any] = [
            "contents": [["parts": [["text": prompt]]]],
            "generationConfig": ["responseMimeType": "application/json"]
        ]
        let reply = try await send(body)
        guard let text = cleanedText(reply), let json = text.data(using: .utf8),
              let match = try? JSONDecoder().decode(ExerciseMatch.self, from: json) else {
            throw GeminiError.badResponse
        }
        return match
    }

    struct WorkoutParse: Decodable {
        struct Ex: Decodable {
            struct S: Decodable {
                let reps: Int?
                let weight_kg: Double?
                let hold_seconds: Int?
                let warmup: Bool?
                let tempo: String?         // "3-1-1-0"
                let eccentric: String?     // raw de EccentricMode
            }
            let name: String
            let matched: String?       // nombre canónico del banco si coincide; null si es nuevo
            let kind: String?
            let equipment: String?
            let family: String?
            let compound: Bool?
            let aliases: [String]?
            let muscles: [MuscleJSON]?
            let instructions: [String]?
            let tips: [String]?
            let sets: [S]
            /// Nº de superserie (mismo número = se alternan por rondas); null = ejercicio único.
            let superset: Int?
            /// Descanso tras cada ronda de la superserie (s).
            let rest_seconds: Int?
        }
        let name: String?
        let kind: String?
        let duration_min: Int?
        let intensity: String?
        let areas: [String]?
        let exercises: [Ex]?
    }

    /// Convierte un resumen libre de entrenamiento ("4 fondos de 8, colgadas 3x30s,
    /// press banca 4x10 con 40kg…") en sesión estructurada, cruzando con el banco.
    func parseWorkout(text: String, knownExercises: [String]) async throws -> WorkoutParse {
        let known = knownExercises.isEmpty ? "(empty)" : knownExercises.joined(separator: " | ")
        let prompt = """
        You are a strength-training expert. Convert the user's free-text workout summary (Spanish, possibly dictated) into structured JSON.
        USER'S EXERCISE BANK (canonical — aliases): \(known)
        Return ONLY valid JSON:
        {"name":"nombre corto de la sesión en español","kind":"fuerza|calistenia|movilidad|mixto","duration_min":null,"intensity":null,"areas":[],"exercises":[{"name":"Nombre del ejercicio","matched":"canónico del banco o null","kind":"pesas|calistenia|movilidad","equipment":null,"family":null,"compound":null,"aliases":[],"muscles":[],"instructions":[],"tips":[],"superset":null,"rest_seconds":null,"sets":[{"reps":8,"weight_kg":40,"hold_seconds":null,"warmup":false,"tempo":null,"eccentric":"normal"}]}]}

        Rules:
        - Expand schemes: "4x10 con 40kg" → 4 sets of {reps:10, weight_kg:40}. "3 de 30 seg" → 3 sets of {hold_seconds:30}.
        - Bodyweight exercises: weight_kg = added load (lastre) if mentioned, else null. Holds/isometrics (colgadas, plancha, L-sit, vertical) → hold_seconds.
        - matched: if the exercise is clearly one from the BANK (by any alias, typo or wording), put its canonical name EXACTLY and leave equipment/family/compound/aliases/muscles/instructions/tips null. Else null and fill them for the new exercise:
        \(Self.exerciseRules)
        - Tempo ("tempo 3-1-1", "bajando en 3 segundos", "3-1-X-0") → tempo as "bajada-pausa-subida-pausa" with 4 numbers (X = explosive). Missing numbers → 0 pause, 1 s concentric. Not mentioned → null.
        - Supersets ("superserie", "biserie", "circuito", "alternando X y Y", "X + Y"): give every exercise of the same superset the same "superset" number (1, 2…), each with one set per round, and "rest_seconds" = rest after each round if mentioned. Single exercises: superset null.
        - eccentric: "controlled" if the set lowers slowly on purpose ("bajada lenta", "excéntricas controladas"), "negativesOnly" if only negatives/assisted on the way up ("negativas", "solo bajada", "con ayuda para subir"), else "normal".
        - Mobility-only sessions (no sets): exercises may be empty; fill duration_min if mentioned, intensity ("suave"|"media"|"fuerte") and areas (zonas trabajadas, in Spanish).
        - Warm-up sets ("calentamiento", "aproximación") → warmup: true.
        - kcal/steps/cardio comments: ignore.
        """
        let body: [String: Any] = [
            "contents": [["parts": [["text": prompt + "\n\nSUMMARY:\n\"\"\"\(String(text.prefix(2000)))\"\"\""]]]],
            "generationConfig": ["responseMimeType": "application/json"]
        ]
        let reply = try await send(body)
        guard let out = cleanedText(reply), let json = out.data(using: .utf8),
              let parse = try? JSONDecoder().decode(WorkoutParse.self, from: json) else {
            throw GeminiError.badResponse
        }
        return parse
    }

    // MARK: - Foto de receta (Nano Banana)

    /// Modelos de imagen de Gemini, en orden: Nano Banana 2 (calidad/precio) y el
    /// Nano Banana original de respaldo. Solo Gemini: Claude no genera imágenes.
    private static let imageModels = ["gemini-3.1-flash-image", "gemini-2.5-flash-image"]

    /// Foto cenital realista de una porción de la receta. Devuelve los bytes de la
    /// imagen tal como llegan (PNG o JPEG); quien llama la comprime.
    func generateRecipePhoto(name: String, ingredients: [FoodBreakdownItem]) async throws -> Data {
        guard let apiKey else { throw GeminiError.api(message: "Para la foto hace falta una API key de Gemini en Ajustes.") }
        let list = ingredients.map { "\($0.name): \($0.weightG) g" }.joined(separator: ", ")
        let prompt = """
        Fotografía cenital realista de comida, sobre una encimera de mármol blanco, con luz natural \
        suave de ventana. Una sola porción servida en un plato blanco: «\(name)». \
        Ingredientes y cantidades de la porción: \(list). Las bebidas, en vaso o taza al lado del plato. \
        Aspecto casero y apetecible, proporciones fieles a los gramos. Sin texto, sin letras, sin marcas ni manos.
        """
        let body: [String: Any] = [
            "contents": [["role": "user", "parts": [["text": prompt]]]],
            "generationConfig": [
                "responseModalities": ["IMAGE"],
                "imageConfig": ["aspectRatio": "4:3"],
            ],
        ]
        let payload = try JSONSerialization.data(withJSONObject: body)
        var lastError: Error = GeminiError.badResponse
        for model in Self.imageModels {
            var req = URLRequest(url: endpoint(model: model))
            req.httpMethod = "POST"
            req.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = payload
            let (data, response) = try await Self.session.data(for: req)
            guard let http = response as? HTTPURLResponse else { throw GeminiError.badResponse }
            guard (200..<300).contains(http.statusCode) else {
                lastError = mapError(status: http.statusCode, data: data)
                // 404/400 = modelo no disponible para esta key: se prueba el siguiente.
                guard Self.retryableStatuses.contains(http.statusCode) || [400, 404].contains(http.statusCode)
                else { throw lastError }
                continue
            }
            guard let env = try? JSONDecoder().decode(GeminiImageEnvelope.self, from: data),
                  let b64 = env.candidates?.first?.content?.parts?.compactMap({ ($0.inlineData ?? $0.inline_data)?.data }).first,
                  let image = Data(base64Encoded: b64) else {
                lastError = GeminiError.api(message: "La IA no devolvió ninguna imagen.")
                continue
            }
            return image
        }
        throw lastError
    }

    // MARK: - Chat (Coach §11)

    struct ChatMessage { let role: String; let text: String } // role: "user" | "model"

    func chat(systemPrompt: String, messages: [ChatMessage]) async throws -> String {
        let body: [String: Any] = [
            "systemInstruction": ["parts": [["text": systemPrompt]]],
            "contents": messages.map { ["role": $0.role, "parts": [["text": $0.text]]] }
        ]
        let reply = try await send(body)
        guard let text = cleanedText(reply) else { throw GeminiError.badResponse }
        return text
    }

    /// Generación de texto de un solo turno (reescritura de contexto §11.4).
    func complete(prompt: String) async throws -> String {
        let body: [String: Any] = ["contents": [["parts": [["text": prompt]]]]]
        let reply = try await send(body)
        guard let text = cleanedText(reply) else { throw GeminiError.badResponse }
        return text
    }

    // MARK: - Transporte

    /// Claude primero; si falla por cualquier motivo y hay key de Gemini, la cadena
    /// de modelos Gemini. Devuelve el texto de la respuesta.
    private func send(_ body: [String: Any], model modelOverride: String? = nil) async throws -> String {
        if let anthropicKey {
            do {
                return try await ClaudeTransport(apiKey: anthropicKey, session: Self.session).send(geminiBody: body)
            } catch {
                if error is CancellationError || (error as? URLError)?.code == .cancelled { throw error }
                guard apiKey != nil else { throw error }
            }
        }
        guard let apiKey else { throw GeminiError.missingKey }
        let data = try await sendGemini(body, apiKey: apiKey, model: modelOverride)
        guard let env = try? JSONDecoder().decode(GeminiResponseEnvelope.self, from: data),
              let text = env.candidates?.first?.content?.parts?.compactMap({ $0.text }).joined() else {
            throw GeminiError.badResponse
        }
        return text
    }

    private func sendGemini(_ body: [String: Any], apiKey: String, model modelOverride: String?) async throws -> Data {
        let payload = try JSONSerialization.data(withJSONObject: body)
        let primary = modelOverride ?? model
        // Intento normal, un reintento tras 2 s en el mismo modelo y, si sigue
        // saturado, cada modelo de respaldo (con 1 s de pausa entre ellos).
        var attempts: [(model: String, delay: UInt64)] = [(primary, 0), (primary, 2)]
        attempts += fallbackModels.filter { $0 != primary }.map { ($0, 1) }

        var lastError: Error = GeminiError.badResponse
        var timedOutModels: Set<String> = []
        for attempt in attempts {
            // Si un modelo ya agotó el tiempo, repetirlo solo alarga la espera:
            // se pasa directamente al siguiente modelo de respaldo.
            if timedOutModels.contains(attempt.model) { continue }
            if attempt.delay > 0 { try await Task.sleep(nanoseconds: attempt.delay * 1_000_000_000) }
            var req = URLRequest(url: endpoint(model: attempt.model))
            req.httpMethod = "POST"
            req.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = payload

            let data: Data, response: URLResponse
            do {
                (data, response) = try await Self.session.data(for: req)
            } catch let error as URLError where error.code == .timedOut {
                timedOutModels.insert(attempt.model)
                lastError = error
                continue
            }
            guard let http = response as? HTTPURLResponse else { throw GeminiError.badResponse }
            if (200..<300).contains(http.statusCode) { return data }
            lastError = mapError(status: http.statusCode, data: data)
            guard Self.retryableStatuses.contains(http.statusCode) else { throw lastError }
        }
        throw lastError
    }

    private func mapError(status: Int, data: Data) -> GeminiError {
        let env = try? JSONDecoder().decode(GeminiErrorEnvelope.self, from: data)
        if status == 429 {
            let delayStr = env?.error?.details?.compactMap { $0.retryDelay }.first
            return .rateLimited(retrySeconds: delayStr.flatMap(Self.parseSeconds))
        }
        return .api(message: env?.error?.message ?? "HTTP \(status)")
    }

    private nonisolated static func parseSeconds(_ s: String) -> Int? {
        // "17s", "7.5s" → entero de segundos
        let digits = s.prefix { $0.isNumber || $0 == "." }
        return Double(digits).map { Int($0.rounded()) }
    }

    /// Recorta espacios y, si el modelo envolvió el JSON en un bloque ```json, las vallas.
    private func cleanedText(_ text: String) -> String? {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("```") {
            t = String(t.drop { $0 != "\n" }.dropFirst())
            if t.hasSuffix("```") { t = String(t.dropLast(3)) }
            t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return t.isEmpty ? nil : t
    }

    private func decodeMeal(from reply: String) throws -> MealParse {
        guard let text = cleanedText(reply), let jsonData = text.data(using: .utf8) else {
            throw GeminiError.badResponse
        }
        guard let parsed = try? JSONDecoder().decode(MealParse.self, from: jsonData) else {
            throw GeminiError.badResponse
        }
        return parsed
    }
}

// MARK: - Envelopes de respuesta

private struct GeminiResponseEnvelope: Decodable {
    let candidates: [Candidate]?
    struct Candidate: Decodable { let content: Content? }
    struct Content: Decodable { let parts: [Part]? }
    struct Part: Decodable { let text: String? }
}

/// Respuesta de generateContent con imagen: la API REST usa camelCase, pero se
/// acepta también snake_case por si cambia.
private struct GeminiImageEnvelope: Decodable {
    let candidates: [Candidate]?
    struct Candidate: Decodable { let content: Content? }
    struct Content: Decodable { let parts: [Part]? }
    struct Part: Decodable { let inlineData: Blob?; let inline_data: Blob? }
    struct Blob: Decodable { let data: String }
}

private struct GeminiErrorEnvelope: Decodable {
    let error: Err?
    struct Err: Decodable { let message: String?; let status: String?; let details: [Detail]? }
    struct Detail: Decodable { let retryDelay: String? }
}
