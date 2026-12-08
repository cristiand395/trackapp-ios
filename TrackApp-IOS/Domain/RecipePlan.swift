//
//  RecipePlan.swift
//  TrackApp-IOS
//
//  Franjas del día de las recetas (horario sugerido) y lectura de sus pasos.
//  Lógica pura: la prueba verify-recipes.sh.
//

import Foundation

/// Toma del día. El valor en bruto es el que guarda `SavedMeal.slot` y Supabase.
enum MealSlot: String, CaseIterable {
    case desayuno, mediaManana = "media_manana", comida, merienda, cena

    var label: String {
        switch self {
        case .desayuno: "Desayuno"
        case .mediaManana: "Media mañana"
        case .comida: "Comida"
        case .merienda: "Merienda"
        case .cena: "Cena"
        }
    }

    /// Hora habitual del usuario (gimnasio de lunes a viernes a las 19:30).
    var defaultTime: String {
        switch self {
        case .desayuno: "07:30"
        case .mediaManana: "11:00"
        case .comida: "14:00"
        case .merienda: "16:30"
        case .cena: "21:00"
        }
    }

    /// Hasta qué minuto del día dura la franja (el punto medio con la siguiente).
    private var endMinute: Int {
        switch self {
        case .desayuno: 9 * 60 + 15
        case .mediaManana: 12 * 60 + 30
        case .comida: 15 * 60 + 15
        case .merienda: 18 * 60 + 45
        case .cena: 24 * 60
        }
    }

    /// Franja de un minuto del día. De madrugada (antes de las 4:00) sigue siendo cena.
    static func at(minute: Int) -> MealSlot {
        if minute < 4 * 60 { return .cena }
        return allCases.first { minute < $0.endMinute } ?? .cena
    }

    /// Franjas empezando por la actual y siguiendo el día (la siguiente toma va segunda).
    static func ordered(fromMinute minute: Int) -> [MealSlot] {
        let all = allCases
        let i = all.firstIndex(of: at(minute: minute)) ?? 0
        return Array(all[i...] + all[..<i])
    }

    /// "HH:mm" → minutos del día; nil si no es una hora válida.
    static func minutes(_ hhmm: String) -> Int? {
        let p = hhmm.split(separator: ":")
        guard p.count == 2, let h = Int(p[0]), let m = Int(p[1]), (0..<24).contains(h), (0..<60).contains(m)
        else { return nil }
        return h * 60 + m
    }
}

enum RecipePlan {
    /// Agrupa por franja: la actual primero, luego el resto del día y «Sin horario»
    /// (slot vacío o desconocido) al final. Solo devuelve grupos con recetas.
    static func sections<T>(_ items: [T], slot: (T) -> String, nowMinute: Int) -> [(slot: MealSlot?, items: [T])] {
        var out: [(slot: MealSlot?, items: [T])] = MealSlot.ordered(fromMinute: nowMinute).compactMap { s in
            let group = items.filter { slot($0) == s.rawValue }
            return group.isEmpty ? nil : (s, group)
        }
        let loose = items.filter { MealSlot(rawValue: slot($0)) == nil }
        if !loose.isEmpty { out.append((nil, loose)) }
        return out
    }
}

/// Una línea de la preparación: paso numerado o subtítulo ("La noche antes:").
enum RecipeLine: Equatable {
    case step(number: Int, text: String)
    case heading(String)
}

enum RecipeSteps {
    /// Las líneas "1. …" / "2) …" son pasos; las demás no vacías, subtítulos.
    static func parse(_ text: String) -> [RecipeLine] {
        text.split(whereSeparator: \.isNewline).compactMap { raw in
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { return nil }
            let digits = line.prefix { $0.isNumber }
            let rest = line.dropFirst(digits.count)
            if let n = Int(digits), let mark = rest.first, mark == "." || mark == ")" {
                return .step(number: n, text: rest.dropFirst().trimmingCharacters(in: .whitespaces))
            }
            return .heading(line)
        }
    }
}
