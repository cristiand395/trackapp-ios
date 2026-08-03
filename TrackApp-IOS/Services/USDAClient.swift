//
//  USDAClient.swift
//  TrackApp-IOS
//
//  Cliente de USDA FoodData Central (§13.2): macros por 100 g de un término de
//  búsqueda, con caché de 24 h por query. Actor por seguridad de concurrencia.
//

import Foundation

/// Macros por 100 g de un alimento (USDA).
struct USDANutrition: Sendable {
    var kcal: Double
    var proteinG: Double
    var carbsG: Double
    var fatG: Double
    var fiberG: Double = 0
}

actor USDAClient {
    let apiKey: String
    private var cache: [String: (date: Date, value: USDANutrition?)] = [:]
    private let ttl: TimeInterval = 24 * 60 * 60

    init(apiKey: String) { self.apiKey = apiKey }

    /// Instancia compartida: la caché de 24 h solo sirve si el cliente sobrevive
    /// entre análisis (antes se creaba uno nuevo por comida y la caché nunca actuaba).
    private static let lock = NSLock()
    nonisolated(unsafe) private static var _shared: (key: String, client: USDAClient)?

    static func fromKeychain() -> USDAClient? {
        guard let key = KeychainStore.get(.usda)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !key.isEmpty else { return nil }
        lock.lock(); defer { lock.unlock() }
        if let s = _shared, s.key == key { return s.client }
        let client = USDAClient(apiKey: key)
        _shared = (key, client)
        return client
    }

    /// Macros por 100 g del mejor resultado. nil si no hay resultado o hay error
    /// (el ítem quedará a 0 y el usuario lo corrige a mano, §10.4).
    func nutrition(for query: String, now: Date = Date()) async -> USDANutrition? {
        let key = query.lowercased()
        if let cached = cache[key], now.timeIntervalSince(cached.date) < ttl {
            return cached.value
        }
        switch await fetch(query) {
        case .value(let v):
            cache[key] = (now, v)
            return v
        case .notFound:
            cache[key] = (now, nil)   // "no existe" sí es cacheable
            return nil
        case .transportError:
            return nil                // error de red: NO cachear, reintentar luego
        }
    }

    private enum FetchOutcome { case value(USDANutrition), notFound, transportError }

    private func fetch(_ query: String) async -> FetchOutcome {
        var comps = URLComponents(string: "https://api.nal.usda.gov/fdc/v1/foods/search")!
        comps.queryItems = [
            .init(name: "query", value: query),
            .init(name: "api_key", value: apiKey),
            .init(name: "dataType", value: "Foundation,SR Legacy"),
            .init(name: "pageSize", value: "10")   // varios candidatos para elegir el mejor
        ]
        guard let url = comps.url else { return .transportError }

        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return .transportError }
            let decoded = try JSONDecoder().decode(SearchResponse.self, from: data)
            guard let foods = decoded.foods, !foods.isEmpty,
                  let best = Self.bestMatch(query: query, foods: foods) else { return .notFound }
            let nutrients = best.foodNutrients ?? []

            // Devuelve el primer código con valor > 0 (los alimentos "Foundation" y
            // "SR Legacy" usan códigos de energía distintos).
            func value(_ ids: Int...) -> Double {
                for id in ids {
                    if let v = nutrients.first(where: { $0.nutrientId == id })?.value, v > 0 { return v }
                }
                return 0
            }
            // 1003 proteína · 1004 grasa · 1005 carbs · 1079 fibra (por 100 g).
            let protein = value(1003)
            let carbs = value(1005)
            let fat = value(1004)
            let fiber = value(1079)
            // Energía: 1008 (kcal clásico) → 2048 (Atwater específico) → 2047 (Atwater general).
            // Si USDA no la trae, se deriva de los macros (4/4/9) para no dejarla en 0.
            var kcal = value(1008, 2048, 2047)
            if kcal == 0 { kcal = 4 * protein + 4 * carbs + 9 * fat }
            return .value(USDANutrition(kcal: kcal, proteinG: protein, carbsG: carbs, fatG: fat, fiberG: fiber))
        } catch {
            return .transportError
        }
    }

    /// Elige el mejor candidato: premia el solapamiento de palabras con la consulta y
    /// penaliza formas que suelen ser malos matches (aceite, seco, en polvo, zumo…),
    /// salvo que la propia consulta las pida. Evita casos como "avocado" → "Oil, avocado".
    static func bestMatch(query: String, foods: [SearchResponse.Food]) -> SearchResponse.Food? {
        func words(_ s: String) -> Set<String> {
            Set(s.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init))
        }
        let qWords = words(query).filter { $0.count > 2 }
        let penalized: Set<String> = ["oil", "dried", "dehydrated", "powder", "powdered",
                                      "extract", "juice", "sauce", "canned", "concentrate"]
        let qNorm = query.lowercased().trimmingCharacters(in: .whitespaces)
        func score(_ f: SearchResponse.Food, _ index: Int) -> Double {
            let desc = f.description ?? ""
            let dWords = words(desc)
            var s = Double(qWords.intersection(dWords).count) * 3      // coincidencia de palabras
            for p in penalized where dWords.contains(p) && !qWords.contains(p) { s -= 5 }
            // Coincidencia exacta del primer segmento ("water" → "Water, bottled…",
            // no "Water spinach"): estos falsos amigos comparten palabras pero son
            // otro alimento.
            let firstSegment = desc.split(separator: ",").first
                .map { $0.lowercased().trimmingCharacters(in: .whitespaces) } ?? ""
            if firstSegment == qNorm { s += 8 }
            s -= Double(index) * 0.3                                   // conserva algo del orden de USDA
            return s
        }
        return foods.enumerated()
            .max(by: { score($0.element, $0.offset) < score($1.element, $1.offset) })?
            .element
    }

    struct SearchResponse: Decodable {
        let foods: [Food]?
        struct Food: Decodable {
            let description: String?
            let foodNutrients: [Nutrient]?
        }
        struct Nutrient: Decodable { let nutrientId: Int?; let value: Double? }
    }
}
