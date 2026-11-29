//
//  DairyCheck.swift
//  TrackApp-IOS
//
//  ¿La lista de ingredientes lleva leche? Para la prueba sin lácteos del acné:
//  cuenta la leche como ingrediente, no las trazas («puede contener leche») ni
//  las bebidas vegetales («leche de coco», «bebida de avena»).
//

import Foundation

enum DairyCheck {
    private static let keywords = [
        "leche", "lacteo", "lactosa", "nata", "mantequilla", "queso", "yogur", "kefir",
        "suero", "caseina", "caseinato", "lactoalbumina", "lactoglobulina", "requeson",
        "milk", "whey", "butter", "cream", "cheese", "lactose", "casein",
    ]
    /// Bebidas vegetales y similares que llevan la palabra pero no leche.
    private static let falseFriends = [
        "leche de coco", "leche de almendra", "leche de soja", "leche de avena", "leche de arroz",
        "coconut milk", "almond milk", "soy milk", "oat milk", "manteca de cacao", "cocoa butter",
        "peanut butter", "crema de cacahuete",
    ]

    static func containsMilk(_ ingredients: String) -> Bool {
        var text = ingredients.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        // Trazas: desde «puede contener» / «may contain» hasta el final de esa frase.
        for marker in ["puede contener", "puede tener trazas", "trazas de", "may contain", "contiene trazas"] {
            while let range = text.range(of: marker) {
                let end = text[range.upperBound...].firstIndex(where: { $0 == "." || $0 == "\n" }) ?? text.endIndex
                text.removeSubrange(range.lowerBound..<end)
            }
        }
        for friend in falseFriends { text = text.replacingOccurrences(of: friend, with: " ") }
        return keywords.contains { word in
            text.range(of: #"\b"# + word, options: .regularExpression) != nil
        }
    }
}
