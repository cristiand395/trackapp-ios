//
//  ExerciseSearch.swift
//  TrackApp-IOS
//
//  Búsqueda de ejercicios tolerante a errores: compara la consulta con el nombre y
//  cada alias por palabras (sin tildes, plurales ni palabras vacías), acepta
//  prefijos mientras se escribe y errores de tipeo (distancia de edición), y
//  ordena por calidad de la coincidencia. Puro: sin SwiftData.
//

import Foundation

enum ExerciseSearch {
    /// Un ejercicio buscable: id + nombre canónico + alias.
    struct Entry<ID: Hashable> {
        let id: ID
        let name: String
        let aliases: [String]
    }

    struct Hit<ID: Hashable>: Equatable {
        let id: ID
        let score: Int
    }

    /// Puntuaciones de referencia (más alto = mejor).
    enum Score {
        static let exact = 1000
        static let startsWith = 900
        /// A partir de aquí la coincidencia es fiable para reutilizar un ejercicio
        /// existente sin preguntar (todas las palabras encajan casi exactas).
        static let strong = 800
        static let allTokens = 500
        static let substring = 400
        static let partial = 200
    }

    /// Ordena `entries` por relevancia para `query`. Consulta vacía = sin resultados.
    static func rank<ID: Hashable>(_ query: String, in entries: [Entry<ID>]) -> [Hit<ID>] {
        let q = Normalized(query)
        guard !q.text.isEmpty else { return [] }
        var hits: [Hit<ID>] = []
        for entry in entries {
            var best: Hit<ID>?
            let texts = [(entry.name, false)] + entry.aliases.map { ($0, true) }
            for (text, isAlias) in texts {
                var s = score(q, normalized(text))
                guard s > 0 else { continue }
                if !isAlias { s += 20 }   // a igualdad, el nombre canónico gana
                if best == nil || s > best!.score {
                    best = Hit(id: entry.id, score: s)
                }
            }
            if let best { hits.append(best) }
        }
        // Si hay coincidencias completas, las parciales solo son ruido.
        if hits.contains(where: { $0.score >= Score.allTokens }) {
            hits.removeAll { $0.score < Score.substring - 50 }   // 50 = lo más que resta la longitud
        }
        let names = Dictionary(entries.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        return hits.sorted {
            $0.score != $1.score ? $0.score > $1.score
                : (names[$0.id] ?? "").localizedCompare(names[$1.id] ?? "") == .orderedAscending
        }
    }

    /// Nombres y alias ya normalizados: son siempre los mismos y se comparan en cada tecla.
    private static var cache: [String: Normalized] = [:]

    private static func normalized(_ text: String) -> Normalized {
        if let hit = cache[text] { return hit }
        let n = Normalized(text)
        cache[text] = n
        return n
    }

    // MARK: - Puntuación

    static func score(_ q: Normalized, _ c: Normalized) -> Int {
        guard !q.text.isEmpty, !c.text.isEmpty else { return 0 }
        if q.text == c.text || (q.compact == c.compact && !q.compact.isEmpty) { return Score.exact }
        if c.text.hasPrefix(q.text) { return Score.startsWith - min(50, c.text.count - q.text.count) }

        // Por palabras: cada palabra de la consulta busca su mejor pareja.
        let qTokens = q.tokens.isEmpty ? q.allTokens : q.tokens
        let cTokens = c.tokens.isEmpty ? c.allTokens : c.tokens
        var matchedQuality: [Double] = []
        var used = Set<Int>()
        for (i, qt) in qTokens.enumerated() {
            let isLast = i == qTokens.count - 1
            var bestQ = 0.0
            var bestJ: Int?
            for (j, ct) in cTokens.enumerated() where !used.contains(j) {
                let quality = tokenQuality(qt, ct, allowPrefix: isLast || qt.count >= 3)
                if quality > bestQ { bestQ = quality; bestJ = j }
            }
            if let bestJ { used.insert(bestJ) }
            matchedQuality.append(bestQ)
        }
        let matched = matchedQuality.filter { $0 > 0 }
        let extra = max(0, cTokens.count - qTokens.count)   // palabras de más en el candidato

        if matched.count == qTokens.count {
            let avg = matched.reduce(0, +) / Double(matched.count)
            let inOrder = isInOrder(qTokens, cTokens)
            return Score.allTokens + Int(avg * 300) + (inOrder ? 20 : 0) - min(60, extra * 10)
        }
        let joined = Normalized.singular(q.compact)   // "pullups" está en "neutral grip pull-up"
        if joined.count >= 3, c.compact.contains(joined) {
            return Score.substring - min(50, c.compact.count - joined.count)
        }
        // Coincidencia parcial: al menos la mitad de las palabras (y 1 de 2 o más).
        if qTokens.count >= 2, Double(matched.count) >= Double(qTokens.count) / 2 {
            let avg = matched.reduce(0, +) / Double(qTokens.count)
            return Score.partial + Int(avg * 150)
        }
        return 0
    }

    /// 1 = igual, 0.9 = prefijo, 0.5–0.8 = con errores de tipeo, 0 = no encaja.
    static func tokenQuality(_ q: String, _ c: String, allowPrefix: Bool) -> Double {
        if q == c { return 1 }
        if allowPrefix, q.count >= 2, c.hasPrefix(q) { return 0.9 }
        let limit = typoLimit(q.count)
        guard limit > 0 else { return 0 }
        // La diferencia de largo ya es el mínimo de errores: evita calcular la distancia.
        if abs(q.utf8.count - c.utf8.count) <= limit {
            let d = distance(q, c)
            if d <= limit { return 0.8 - Double(d - 1) * 0.15 }
        }
        // Mientras se escribe: comparar con el inicio del candidato del mismo largo.
        if allowPrefix, c.count > q.count {
            let dp = distance(q, String(c.prefix(q.count)))
            if dp <= limit { return 0.7 - Double(dp - 1) * 0.15 }
        }
        return 0
    }

    /// Errores tolerados según la longitud de la palabra.
    static func typoLimit(_ length: Int) -> Int {
        switch length {
        case ..<4: 0
        case 4...5: 1
        default: 2
        }
    }

    /// Distancia de Damerau-Levenshtein (versión OSA: trasposiciones adyacentes).
    static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a.utf8), b = Array(b.utf8)   // texto ya sin tildes
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var prev2 = [Int](repeating: 0, count: b.count + 1)
        var prev = Array(0...b.count)
        var cur = [Int](repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            cur[0] = i
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost)
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] {
                    cur[j] = min(cur[j], prev2[j - 2] + 1)
                }
            }
            prev2 = prev
            prev = cur
        }
        return prev[b.count]
    }

    private static func isInOrder(_ q: [String], _ c: [String]) -> Bool {
        var j = 0
        for qt in q {
            guard let k = c[j...].firstIndex(where: { $0 == qt || $0.hasPrefix(qt) }) else { return false }
            j = k + 1
        }
        return true
    }

    // MARK: - Normalización

    struct Normalized {
        /// Texto sin tildes, minúsculas, puntuación → espacio.
        let text: String
        /// Sin espacios (para "pull down" = "pulldown").
        let compact: String
        /// Palabras significativas (sin palabras vacías), en singular.
        let tokens: [String]
        /// Todas las palabras (por si la consulta solo tenía palabras vacías).
        let allTokens: [String]

        init(_ raw: String) {
            let folded = raw.folding(options: [.diacriticInsensitive, .caseInsensitive],
                                     locale: Locale(identifier: "es"))
            let cleaned = String(folded.map { $0.isLetter || $0.isNumber ? $0 : " " })
            let words = cleaned.split(separator: " ").map(String.init)
            text = words.joined(separator: " ")
            compact = words.joined()
            allTokens = words.map(Self.singular)
            tokens = words.filter { !Self.stopwords.contains($0) }.map(Self.singular)
        }

        static let stopwords: Set<String> = [
            "de", "del", "con", "en", "al", "a", "la", "el", "los", "las", "y", "o", "por", "para",
            "the", "with", "on", "and", "of"
        ]

        /// Singular aproximado: "flexiones" → "flexion", "mancuernas" → "mancuerna".
        nonisolated static func singular(_ w: String) -> String {
            if w.count == 3, w.hasSuffix("s") { return String(w.dropLast()) }   // "ups" = "up"
            guard w.count > 3 else { return w }
            if w.hasSuffix("ones") || w.hasSuffix("res") || w.hasSuffix("les") || w.hasSuffix("ces") {
                return w.hasSuffix("ces") ? String(w.dropLast(3)) + "z" : String(w.dropLast(2))
            }
            if w.hasSuffix("s"), !w.hasSuffix("ss"), !w.hasSuffix("us"), !w.hasSuffix("is") {
                return String(w.dropLast())
            }
            return w
        }
    }
}
