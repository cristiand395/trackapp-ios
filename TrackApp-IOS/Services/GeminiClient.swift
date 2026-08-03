//
//  GeminiClient.swift
//  TrackApp-IOS
//
//  Cliente de Gemini 2.5 Flash (§13.1): análisis de comida (texto/foto) y chat.
//  La API key se lee del Keychain (§12.6).
//

import Foundation

/// Resultado del parseo de comida por Gemini (§10.4).
struct MealParse: Decodable {
    let name: String
    let items: [Item]
    struct Item: Decodable {
        let search_query: String?   // término USDA (componentes sueltos)
        let saved_name: String?     // nombre EXACTO de una comida guardada del usuario
        let weight_g: Double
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
            "Configura tu API key de Gemini en Ajustes."
        case .rateLimited(let secs):
            secs != nil ? "Límite de Gemini alcanzado. Espera \(secs!)s."
                        : "Límite de Gemini alcanzado. Inténtalo en un momento."
        case .api(let message):
            "No se pudo analizar: \(String(message.prefix(220)))"
        case .badResponse:
            "No se pudo analizar: respuesta inesperada de Gemini."
        }
    }
}

struct GeminiClient {
    let apiKey: String
    // Flash-lite: barato, estable y de sobra para parsear comidas y el chat del Coach.
    // (gemini-2.5-flash llegó a EOL el 17 jun 2026.)
    private let model = "gemini-3.1-flash-lite"

    static func fromKeychain() -> GeminiClient? {
        guard let key = KeychainStore.get(.gemini)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !key.isEmpty else { return nil }
        return GeminiClient(apiKey: key)
    }

    private var endpoint: URL {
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
        {"name":"nombre corto del plato en español (máx 40 caracteres)","items":[{"search_query":"english term for USDA search","saved_name":null,"weight_g":100}]}
        \(savedBlock)
        Rules:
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
        You are a nutrition expert. \(hintLine)
        Return ONLY valid JSON:
        {"name":"nombre corto del plato en español (máx 40 caracteres)","items":[{"search_query":"english term for USDA search","weight_g":100}]}

        Rules:
        - name: short Spanish meal name (e.g. "Tortilla con ensalada", "Salmón con verduras")
        - Use English search terms for USDA FoodData Central
        - Estimate realistic gram weights based on visual portion size
        - Include cooking method if visible
        - Split mixed dishes into components
        - Do NOT include plain water, ice, black coffee or other zero-calorie liquids as items
        """
        let body: [String: Any] = [
            "contents": [["parts": [
                ["inlineData": ["mimeType": mimeType, "data": imageData.base64EncodedString()]],
                ["text": prompt]
            ]]],
            "generationConfig": ["responseMimeType": "application/json"]
        ]
        return try decodeMeal(from: try await send(body))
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
        let data = try await send(body)
        guard let out = firstText(from: data), let json = out.data(using: .utf8),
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
        let data = try await send(body)
        guard let out = firstText(from: data), let json = out.data(using: .utf8),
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
    }

    /// Lee una tabla nutricional fotografiada y devuelve sus valores EXACTOS
    /// (no estimados). Lanza error claro si la foto no es una tabla.
    func analyzeLabel(imageData: Data, mimeType: String) async throws -> NutritionLabel {
        let prompt = """
        You are reading a NUTRITION FACTS table (tabla nutricional) from a photo. Extract the printed values EXACTLY — do NOT estimate or invent anything.
        Return ONLY valid JSON:
        {"name":"nombre corto del producto en español (máx 40 caracteres)","kcal_100g":0,"protein_100g":0,"carbs_100g":0,"fat_100g":0,"fiber_100g":0,"serving_g":null}

        Rules:
        - Prefer the per-100g (or per-100ml) column if present; copy its values exactly.
        - If only per-serving values are printed, convert to per-100g using the serving size.
        - kcal_100g: use kcal; if the label only shows kJ, divide by 4.184.
        - protein/carbs/fat: TOTAL values ("hidratos de carbono" totales, "grasas" totales — not just sugars/saturated).
        - fiber_100g: "fibra alimentaria" if printed; 0 if the label doesn't list it.
        - serving_g: serving size in grams or ml if printed ("ración de 30 g" → 30), else null.
        - If the photo is NOT a nutrition table, return exactly {"error":"not_a_label"}.
        """
        let body: [String: Any] = [
            "contents": [["parts": [
                ["inlineData": ["mimeType": mimeType, "data": imageData.base64EncodedString()]],
                ["text": prompt]
            ]]],
            "generationConfig": ["responseMimeType": "application/json"]
        ]
        let data = try await send(body)
        guard let text = firstText(from: data), let jsonData = text.data(using: .utf8) else {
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
            servingG: raw.serving_g.flatMap { $0 > 0 ? $0 : nil }
        )
    }

    // MARK: - Entreno: reconocer ejercicio y parsear resumen de sesión

    struct ExerciseMatch: Decodable {
        let canonical: String
        let aliases: [String]?
        let kind: String?
        let primary: [String]?
        let secondary: [String]?
    }

    private static let muscleList = "pecho, espalda, hombros, biceps, triceps, antebrazos, cuadriceps, isquios, gluteos, gemelos, core"

    /// Reconoce un nombre de ejercicio escrito por el usuario (cualquier idioma o
    /// nombre de máquina) → nombre canónico + alias + tipo + músculos.
    func matchExercise(name: String) async throws -> ExerciseMatch {
        let prompt = """
        You are a strength-training expert. The user typed an exercise name (any language, possibly a gym/machine-specific name): "\(name)"
        Identify the exercise and return ONLY valid JSON:
        {"canonical":"nombre canónico corto en español","aliases":["otros nombres"],"kind":"pesas","primary":["espalda"],"secondary":["biceps"]}

        Rules:
        - canonical: the most common Spanish name (short, capitalized first letter).
        - aliases: 3-6 alternative names people use (Spanish AND English, machine names), NOT repeating the canonical.
        - kind: "pesas" (barbell/dumbbell/machine/cable), "calistenia" (bodyweight/rings/bar), or "movilidad" (stretching/mobility drills).
        - primary (1-2 main movers) and secondary (0-3 helpers): use EXACTLY these tokens: \(Self.muscleList).
        """
        let body: [String: Any] = [
            "contents": [["parts": [["text": prompt]]]],
            "generationConfig": ["responseMimeType": "application/json"]
        ]
        let data = try await send(body)
        guard let text = firstText(from: data), let json = text.data(using: .utf8),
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
            }
            let name: String
            let matched: String?       // nombre canónico del banco si coincide; null si es nuevo
            let kind: String?
            let primary: [String]?
            let secondary: [String]?
            let sets: [S]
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
        {"name":"nombre corto de la sesión en español","kind":"fuerza|calistenia|movilidad|mixto","duration_min":null,"intensity":null,"areas":[],"exercises":[{"name":"Nombre del ejercicio","matched":"canónico del banco o null","kind":"pesas|calistenia|movilidad","primary":["..."],"secondary":["..."],"sets":[{"reps":8,"weight_kg":40,"hold_seconds":null,"warmup":false}]}]}

        Rules:
        - Expand schemes: "4x10 con 40kg" → 4 sets of {reps:10, weight_kg:40}. "3 de 30 seg" → 3 sets of {hold_seconds:30}.
        - Bodyweight exercises: weight_kg = added load (lastre) if mentioned, else null. Holds/isometrics (colgadas, plancha, L-sit, vertical) → hold_seconds.
        - matched: if the exercise is clearly one from the BANK (by any alias), put its canonical name EXACTLY; else null and fill kind/primary/secondary for the new exercise (muscle tokens EXACTLY from: \(Self.muscleList)).
        - Mobility-only sessions (no sets): exercises may be empty; fill duration_min if mentioned, intensity ("suave"|"media"|"fuerte") and areas (zonas trabajadas, in Spanish).
        - Warm-up sets ("calentamiento", "aproximación") → warmup: true.
        - kcal/steps/cardio comments: ignore.
        """
        let body: [String: Any] = [
            "contents": [["parts": [["text": prompt + "\n\nSUMMARY:\n\"\"\"\(String(text.prefix(2000)))\"\"\""]]]],
            "generationConfig": ["responseMimeType": "application/json"]
        ]
        let data = try await send(body)
        guard let out = firstText(from: data), let json = out.data(using: .utf8),
              let parse = try? JSONDecoder().decode(WorkoutParse.self, from: json) else {
            throw GeminiError.badResponse
        }
        return parse
    }

    // MARK: - Chat (Coach §11)

    struct ChatMessage { let role: String; let text: String } // role: "user" | "model"

    func chat(systemPrompt: String, messages: [ChatMessage]) async throws -> String {
        let body: [String: Any] = [
            "systemInstruction": ["parts": [["text": systemPrompt]]],
            "contents": messages.map { ["role": $0.role, "parts": [["text": $0.text]]] }
        ]
        let data = try await send(body)
        guard let text = firstText(from: data) else { throw GeminiError.badResponse }
        return text
    }

    /// Generación de texto de un solo turno (reescritura de contexto §11.4).
    func complete(prompt: String) async throws -> String {
        let body: [String: Any] = ["contents": [["parts": [["text": prompt]]]]]
        let data = try await send(body)
        guard let text = firstText(from: data) else { throw GeminiError.badResponse }
        return text
    }

    // MARK: - Transporte

    private func send(_ body: [String: Any]) async throws -> Data {
        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw GeminiError.badResponse }
        guard (200..<300).contains(http.statusCode) else {
            throw mapError(status: http.statusCode, data: data)
        }
        return data
    }

    private func mapError(status: Int, data: Data) -> GeminiError {
        let env = try? JSONDecoder().decode(GeminiErrorEnvelope.self, from: data)
        if status == 429 {
            let delayStr = env?.error?.details?.compactMap { $0.retryDelay }.first
            return .rateLimited(retrySeconds: delayStr.flatMap(Self.parseSeconds))
        }
        return .api(message: env?.error?.message ?? "HTTP \(status)")
    }

    private static func parseSeconds(_ s: String) -> Int? {
        // "17s", "7.5s" → entero de segundos
        let digits = s.prefix { $0.isNumber || $0 == "." }
        return Double(digits).map { Int($0.rounded()) }
    }

    private func firstText(from data: Data) -> String? {
        guard let env = try? JSONDecoder().decode(GeminiResponseEnvelope.self, from: data) else { return nil }
        return env.candidates?.first?.content?.parts?.compactMap { $0.text }.joined()
    }

    private func decodeMeal(from data: Data) throws -> MealParse {
        guard let text = firstText(from: data), let jsonData = text.data(using: .utf8) else {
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

private struct GeminiErrorEnvelope: Decodable {
    let error: Err?
    struct Err: Decodable { let message: String?; let status: String?; let details: [Detail]? }
    struct Detail: Decodable { let retryDelay: String? }
}
