//
//  Models.swift
//  TrackApp-IOS
//
//  Modelo de datos SwiftData (§4).
//

import Foundation
import SwiftData

// MARK: - Enums de dominio

enum FoodSource: String, Codable, CaseIterable {
    case text, photo, manual, saved, barcode
}

enum SavedMealKind: String, Codable, CaseIterable {
    case meal, supplement
}

// MARK: - Tipos embebidos (§4.4)

struct FoodBreakdownItem: Codable, Hashable, Identifiable {
    var id = UUID()          // solo local, para ForEach
    var name: String         // queda en inglés (search_query de USDA — comportamiento web preservado)
    var weightG: Int
    var kcal: Int
    var proteinG: Double     // 1 decimal
    var carbsG: Double
    var fatG: Double
    /// Fibra (g). Viene de la misma consulta que los macros; los desgloses
    /// antiguos (sin el campo) decodifican a 0.
    var fiberG: Double = 0
    /// Guardado del que sale este ingrediente (en recetas): la ficha lo abre al tocarlo.
    var savedFoodID: UUID?

    init(id: UUID = UUID(), name: String, weightG: Int, kcal: Int,
         proteinG: Double, carbsG: Double, fatG: Double, fiberG: Double = 0, savedFoodID: UUID? = nil) {
        self.id = id
        self.name = name
        self.weightG = weightG
        self.kcal = kcal
        self.proteinG = proteinG
        self.carbsG = carbsG
        self.fatG = fatG
        self.fiberG = fiberG
        self.savedFoodID = savedFoodID
    }

    // Los registros guardados antes de existir `fiberG` no traen la clave.
    enum CodingKeys: String, CodingKey { case id, name, weightG, kcal, proteinG, carbsG, fatG, fiberG, savedFoodID }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
        weightG = (try? c.decode(Int.self, forKey: .weightG)) ?? 0
        kcal = (try? c.decode(Int.self, forKey: .kcal)) ?? 0
        proteinG = (try? c.decode(Double.self, forKey: .proteinG)) ?? 0
        carbsG = (try? c.decode(Double.self, forKey: .carbsG)) ?? 0
        fatG = (try? c.decode(Double.self, forKey: .fatG)) ?? 0
        fiberG = (try? c.decode(Double.self, forKey: .fiberG)) ?? 0
        savedFoodID = try? c.decodeIfPresent(UUID.self, forKey: .savedFoodID)
    }
}

/// Forma de comerse un producto ("rebanada", "almendra"): cuántos gramos pesa
/// una unidad. Se guarda como JSON en el SavedMeal.
struct FoodPortion: Codable, Hashable, Identifiable {
    var id = UUID()
    var name: String
    var grams: Double
}

// MARK: - UserProfile (singleton, §4.1)

@Model
final class UserProfile {
    var goalKcal: Int?
    var goalProteinG: Int?
    var goalBodyFatPct: Int?
    var goalWeightKg: Double?
    /// nil = "auto": la fecha óptima se re-deriva del peso actual en cada cálculo.
    var goalDate: Date?
    var goalsUpdatedAt: Date?
    /// Datos antropométricos para el %grasa por método Navy (cruce con la BIA).
    var heightCm: Double?
    var neckCm: Double?
    /// Cadera (cm) para el índice cintura/cadera (patrón androide de grasa).
    var hipCm: Double?
    var preferredFoods: String?
    var avoidedFoods: String?
    var personalContext: String?
    var scienceContext: String?
    var createdAt: Date

    init(createdAt: Date = .now) {
        self.createdAt = createdAt
    }
}

// MARK: - FoodLog (§4.2)

@Model
final class FoodLog {
    var id: UUID
    #Index<FoodLog>([\.loggedAt])
    var loggedAt: Date
    var foodDescription: String
    var kcal: Int
    var proteinG: Double
    var carbsG: Double
    var fatG: Double
    var fiberG: Double = 0   // default literal: migración en sitio de registros previos
    var sourceRaw: String
    var breakdown: [FoodBreakdownItem]?
    var createdAt: Date

    var source: FoodSource {
        get { FoodSource(rawValue: sourceRaw) ?? .manual }
        set { sourceRaw = newValue.rawValue }
    }

    init(id: UUID = UUID(), loggedAt: Date, foodDescription: String,
         kcal: Int, proteinG: Double, carbsG: Double, fatG: Double, fiberG: Double = 0,
         source: FoodSource, breakdown: [FoodBreakdownItem]? = nil,
         createdAt: Date = .now) {
        self.id = id
        self.loggedAt = loggedAt
        self.foodDescription = foodDescription
        self.kcal = kcal
        self.proteinG = proteinG
        self.carbsG = carbsG
        self.fatG = fatG
        self.fiberG = fiberG
        self.sourceRaw = source.rawValue
        self.breakdown = breakdown
        self.createdAt = createdAt
    }
}

// MARK: - Plan semanal de comidas

/// Ítem planificado (Codable: el plan se guarda serializado, no como tablas).
struct PlannedItem: Codable, Hashable {
    var name: String
    var grams: Int
    var kcal: Int
    var proteinG: Double
    var carbsG: Double
    var fatG: Double
}

struct PlannedMeal: Codable, Hashable, Identifiable {
    var id: String
    var slot: String
    var title: String
    var items: [PlannedItem]
    var kcal: Int { items.reduce(0) { $0 + $1.kcal } }
    var proteinG: Double { (items.reduce(0) { $0 + $1.proteinG } * 10).rounded() / 10 }
}

struct ShoppingSection: Codable, Hashable {
    var category: String
    var entries: [String]
}

@Model
final class WeekPlan {
    var id: UUID
    var createdAt: Date
    var targetKcal: Int
    var targetProteinG: Int
    var mealsData: Data
    var scheduleData: Data
    var shoppingData: Data
    var note: String?

    var meals: [PlannedMeal] {
        (try? JSONDecoder().decode([PlannedMeal].self, from: mealsData)) ?? []
    }
    var schedule: [String: [String]] {
        (try? JSONDecoder().decode([String: [String]].self, from: scheduleData)) ?? [:]
    }
    var shopping: [ShoppingSection] {
        (try? JSONDecoder().decode([ShoppingSection].self, from: shoppingData)) ?? []
    }

    init(id: UUID = UUID(), createdAt: Date = .now, targetKcal: Int, targetProteinG: Int,
         meals: [PlannedMeal], schedule: [String: [String]], shopping: [ShoppingSection],
         note: String? = nil) {
        self.id = id
        self.createdAt = createdAt
        self.targetKcal = targetKcal
        self.targetProteinG = targetProteinG
        self.mealsData = (try? JSONEncoder().encode(meals)) ?? Data()
        self.scheduleData = (try? JSONEncoder().encode(schedule)) ?? Data()
        self.shoppingData = (try? JSONEncoder().encode(shopping)) ?? Data()
        self.note = note
    }
}

// MARK: - PantryItem (despensa: lo que el usuario tiene en casa)

@Model
final class PantryItem {
    @Attribute(.unique) var name: String
    var createdAt: Date

    init(name: String, createdAt: Date = .now) {
        self.name = name
        self.createdAt = createdAt
    }
}

// MARK: - SavedMeal (§4.3)

@Model
final class SavedMeal {
    var id: UUID
    @Attribute(.unique) var name: String
    var kindRaw: String
    var kcal: Int
    var proteinG: Double
    var carbsG: Double
    var fatG: Double
    var fiberG: Double = 0   // default literal: migración en sitio
    var breakdown: [FoodBreakdownItem]?
    var timesUsed: Int
    var lastUsedAt: Date?
    var createdAt: Date
    /// Marcada por el usuario para las acciones rápidas del icono (§ Quick Actions).
    var isQuickAction: Bool = false
    /// Marcada como parte de "Mi alimentación base" (cuenta para recetas y compra).
    var isStaple: Bool = false
    /// Tamaño del envase con que se vende (g). 0 = sin definir; el plan de compra
    /// lo usa para decir cuántos paquetes hacen falta, no solo cuántos gramos.
    var packageG: Int = 0
    /// Tope de consumo diario (g). 0 = sin límite. El reparto del plan de compra
    /// no pasa de aquí por mucho que le convenga para cuadrar el objetivo.
    var maxPerDayG: Int = 0
    /// Preparación (receta). No vacío = se lista en "Recetas"; el desglose son sus ingredientes.
    var steps: String = ""
    /// Producto de tienda (opcional). Defaults literales: migración en sitio.
    var brand: String = ""
    var store: String = ""
    var productURL: String = ""
    var imageURL: String = ""
    var ingredients: String = ""
    /// Unidades de consumo (rebanada, almendra…). nil/vacío = solo gramos.
    var portions: [FoodPortion]?
    /// Horario sugerido de una receta (solo sugerencia). Defaults literales: migración en sitio.
    /// slot: '' | desayuno | media_manana | comida | merienda | cena (ver `MealSlot`).
    var slot: String = ""
    /// "HH:mm" o "".
    var suggestedTime: String = ""
    var prepNight: Bool = false
    /// Foto del plato generada con IA: ruta en el bucket `recipe-photos` de Supabase.
    var photoPath: String = ""

    /// Con foto o enlace se abre la ficha de producto en vez del editor.
    var isStoreProduct: Bool { !imageURL.isEmpty || !productURL.isEmpty }

    /// "Hacendado · Mercadona"; solo una vez si marca y tienda coinciden.
    var originLabel: String {
        if brand.isEmpty || brand.localizedCaseInsensitiveCompare(store) == .orderedSame { return store.isEmpty ? brand : store }
        return store.isEmpty ? brand : "\(brand) · \(store)"
    }

    /// Gramos de una ración: el peso del desglose, o 30 g de referencia en
    /// suplementos (que se guardan siempre por 100 g).
    var servingG: Int {
        // Los suplementos se guardan por 100 g, pero una toma no son 100 g.
        if kind == .supplement { return 30 }
        let w = (breakdown ?? []).reduce(0) { $0 + $1.weightG }
        return w > 0 ? w : 100
    }

    var kind: SavedMealKind {
        get { SavedMealKind(rawValue: kindRaw) ?? .meal }
        set { kindRaw = newValue.rawValue }
    }

    init(id: UUID = UUID(), name: String, kind: SavedMealKind = .meal,
         kcal: Int, proteinG: Double, carbsG: Double, fatG: Double, fiberG: Double = 0,
         breakdown: [FoodBreakdownItem]? = nil, timesUsed: Int = 0,
         lastUsedAt: Date? = nil, createdAt: Date = .now, isQuickAction: Bool = false) {
        self.id = id
        self.name = name
        self.kindRaw = kind.rawValue
        self.kcal = kcal
        self.proteinG = proteinG
        self.carbsG = carbsG
        self.fatG = fatG
        self.fiberG = fiberG
        self.breakdown = breakdown
        self.timesUsed = timesUsed
        self.lastUsedAt = lastUsedAt
        self.createdAt = createdAt
        self.isQuickAction = isQuickAction
    }
}

// MARK: - Plan de compra (§ compra por días)

/// Una línea del plan: un guardado + cuánto se consume al día. Los valores
/// nutricionales se copian al crear el plan para que siga cuadrando aunque
/// luego se edite el guardado original.
struct ShoppingPlanItem: Codable, Hashable, Identifiable {
    var id: UUID
    var name: String
    var isSupplement: Bool
    var servingsPerDay: Double
    var servingG: Int
    var kcal: Int
    var proteinG: Double
    var carbsG: Double
    var fatG: Double
    var fiberG: Double
    /// Tamaño del envase en el súper (0 = sin definir → solo se muestran gramos).
    var packageG: Int

    var gramsPerDay: Double { Double(servingG) * servingsPerDay }
    func totalG(days: Int) -> Double { gramsPerDay * Double(days) }
    func totalServings(days: Int) -> Double { servingsPerDay * Double(days) }
    /// Envases a comprar para cubrir los días (redondeo hacia arriba).
    func packages(days: Int) -> Int? {
        guard packageG > 0 else { return nil }
        return Int((totalG(days: days) / Double(packageG)).rounded(.up))
    }
    /// Gramos que sobran tras comprar los envases enteros.
    func leftoverG(days: Int) -> Double? {
        guard let packs = packages(days: days) else { return nil }
        return Double(packs * packageG) - totalG(days: days)
    }
}

/// Plan de compra guardado: qué días cubre y qué se consume cada uno de ellos.
/// Todos los alimentos elegidos se repiten en TODOS los días seleccionados.
@Model
final class ShoppingPlan {
    var id: UUID
    var createdAt: Date = Date()
    var daysData: Data = Data()
    var itemsData: Data = Data()
    var note: String?

    /// Días de la semana cubiertos (1 = domingo … 7 = sábado, como Calendar).
    var weekdays: [Int] {
        (try? JSONDecoder().decode([Int].self, from: daysData)) ?? []
    }
    var items: [ShoppingPlanItem] {
        (try? JSONDecoder().decode([ShoppingPlanItem].self, from: itemsData)) ?? []
    }
    var dayCount: Int { max(1, weekdays.count) }

    init(id: UUID = UUID(), createdAt: Date = .now, weekdays: [Int],
         items: [ShoppingPlanItem], note: String? = nil) {
        self.id = id
        self.createdAt = createdAt
        self.daysData = (try? JSONEncoder().encode(weekdays)) ?? Data()
        self.itemsData = (try? JSONEncoder().encode(items)) ?? Data()
        self.note = note
    }
}

/// Día en el que faltan comidas por registrar. Su ingesta no se usa para
/// estimar el gasto: un día a medias parecería un día de comer poco y
/// hundiría el mantenimiento. Se trata como día sin dato.
@Model
final class FoodDayFlag {
    @Attribute(.unique) var day: String = ""   // YYYY-MM-DD local
    var incomplete: Bool = true
    var createdAt: Date = Date()

    init(day: String, incomplete: Bool = true) {
        self.day = day
        self.incomplete = incomplete
        self.createdAt = .now
    }
}
