//
//  OpenFoodFactsClient.swift
//  TrackApp-IOS
//
//  Búsqueda de productos por código de barras en Open Food Facts (gratis, sin API
//  key). Devuelve macros por 100 g + tamaño de ración si el producto lo trae.
//

import Foundation

/// Producto de Open Food Facts (macros por 100 g).
struct FoodProduct: Sendable {
    var name: String
    var kcal100: Double
    var protein100: Double
    var carbs100: Double
    var fat100: Double
    var fiber100: Double
    var servingGrams: Double?
    var ingredients: String? = nil
    var brand: String? = nil
    /// Lo que diga la etiqueta leída por foto; nil = deducirlo de los ingredientes.
    var containsMilk: Bool? = nil
}

enum OpenFoodFactsClient {
    /// Busca un producto por su código de barras. nil si no existe o hay error.
    static func product(barcode: String) async -> FoodProduct? {
        let code = barcode.trimmingCharacters(in: .whitespaces)
        guard !code.isEmpty else { return nil }
        var comps = URLComponents(string: "https://world.openfoodfacts.org/api/v2/product/\(code).json")!
        comps.queryItems = [
            .init(name: "fields", value: "product_name,product_name_es,brands,nutriments,serving_size,ingredients_text_es,ingredients_text")
        ]
        guard let url = comps.url else { return nil }
        var req = URLRequest(url: url)
        // Open Food Facts pide un User-Agent identificativo.
        req.setValue("TrackApp-iOS - iOS - contact: trackapp@example.com", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return nil }
            let decoded = try JSONDecoder().decode(Envelope.self, from: data)
            guard decoded.status == 1, let p = decoded.product, let n = p.nutriments else { return nil }

            let name = [p.product_name_es, p.product_name, p.brands]
                .compactMap { $0?.trimmingCharacters(in: .whitespaces) }
                .first { !$0.isEmpty } ?? "Producto \(code)"

            // Energía: kcal directas → kJ/4.184 → Atwater (4/4/9) desde los macros.
            // Muchos productos de OFF solo traen energy_100g (kJ).
            let protein = n.proteins100 ?? 0
            let carbs = n.carbohydrates100 ?? 0
            let fat = n.fat100 ?? 0
            let fiber = n.fiber100 ?? 0
            var kcal = n.energyKcal100 ?? 0
            if kcal <= 0, let kj = n.energyKJ100, kj > 0 { kcal = kj / 4.184 }
            if kcal <= 0 { kcal = 4 * protein + 4 * carbs + 9 * fat }

            return FoodProduct(
                name: name,
                kcal100: kcal,
                protein100: protein,
                carbs100: carbs,
                fat100: fat,
                fiber100: fiber,
                servingGrams: parseGrams(p.serving_size),
                ingredients: [p.ingredients_text_es, p.ingredients_text]
                    .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .first { !$0.isEmpty },
                brand: p.brands?.split(separator: ",").first.map { $0.trimmingCharacters(in: .whitespaces) }
            )
        } catch {
            return nil
        }
    }

    /// "30 g", "1 tostada (25 g)" → 30 / 25; "330 ml" → 330; "33 cl" → 330.
    /// Exige que el número vaya seguido de una unidad ("1 tostada (25 g)" NO debe
    /// devolver el 1 inicial). Para líquidos se asume densidad ~1 (ml ≈ g), que es
    /// lo correcto para bebidas. nil si no hay número con unidad.
    static func parseGrams(_ s: String?) -> Double? {
        guard let s else { return nil }

        func firstNumber(_ text: String, unit: String) -> Double? {
            let pattern = #"([0-9]+(?:[.,][0-9]+)?)\s*(?:"# + unit + #")\b"#
            guard let range = text.range(of: pattern, options: [.regularExpression, .caseInsensitive]),
                  let numRange = text[range].range(of: #"[0-9]+([.,][0-9]+)?"#, options: .regularExpression) else { return nil }
            return Double(text[range][numRange].replacingOccurrences(of: ",", with: "."))
        }

        if let g = firstNumber(s, unit: "g|gr|grs|gramos?|grams?"), g > 0 { return g }
        if let ml = firstNumber(s, unit: "ml|mL"), ml > 0 { return ml }          // densidad ~1
        if let cl = firstNumber(s, unit: "cl|cL"), cl > 0 { return cl * 10 }
        return nil
    }

    // MARK: - Decodables

    private struct Envelope: Decodable {
        let status: Int?
        let product: Product?
    }

    private struct Product: Decodable {
        let product_name: String?
        let product_name_es: String?
        let brands: String?
        let serving_size: String?
        let ingredients_text_es: String?
        let ingredients_text: String?
        let nutriments: Nutriments?
    }

    private struct Nutriments: Decodable {
        let energyKcal100: Double?
        let energyKJ100: Double?
        let proteins100: Double?
        let carbohydrates100: Double?
        let fat100: Double?
        let fiber100: Double?

        enum CodingKeys: String, CodingKey {
            case energyKcal100 = "energy-kcal_100g"
            case energyKJ100 = "energy_100g"   // OFF: energía por defecto en kJ
            case proteins100 = "proteins_100g"
            case carbohydrates100 = "carbohydrates_100g"
            case fat100 = "fat_100g"
            case fiber100 = "fiber_100g"
        }

        // Los valores _100g suelen ser numéricos pero a veces vienen como string.
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            energyKcal100 = Nutriments.number(c, .energyKcal100)
            energyKJ100 = Nutriments.number(c, .energyKJ100)
            proteins100 = Nutriments.number(c, .proteins100)
            carbohydrates100 = Nutriments.number(c, .carbohydrates100)
            fat100 = Nutriments.number(c, .fat100)
            fiber100 = Nutriments.number(c, .fiber100)
        }

        private static func number(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Double? {
            if let d = try? c.decode(Double.self, forKey: key) { return d }
            if let s = try? c.decode(String.self, forKey: key) { return Double(s.replacingOccurrences(of: ",", with: ".")) }
            return nil
        }
    }
}
