//
//  FoodSeeder.swift
//  TrackApp-IOS
//
//  Precarga productos del súper (valores por 100 g copiados de la tabla
//  nutricional del envase en tienda.consum.es) y recetas hechas con ellos.
//  Son datos públicos de etiquetas, no datos de salud. Cada entrada se carga una
//  sola vez: si se borra o se renombra en la app, no vuelve. Nunca sobrescribe un
//  guardado que ya exista con el mismo nombre.
//

import Foundation
import OSLog
import SwiftData

enum FoodSeeder {
    private static let log = Logger(subsystem: "dev.cristiandavila.track", category: "FoodSeeder")
    private static let seededKey = "foodSeedIDs"

    /// Producto por 100 g. `source` documenta de dónde sale cada valor.
    struct Product {
        let name: String
        let kcal: Int
        let proteinG, carbsG, fatG, fiberG: Double
        let packageG: Int
        let source: String

        func portion(_ grams: Int) -> FoodBreakdownItem {
            let f = Double(grams) / 100
            return FoodBreakdownItem(name: name, weightG: grams,
                                     kcal: Int((Double(kcal) * f).rounded()),
                                     proteinG: FoodMath.round1(proteinG * f),
                                     carbsG: FoodMath.round1(carbsG * f),
                                     fatG: FoodMath.round1(fatG * f),
                                     fiberG: FoodMath.round1(fiberG * f))
        }
    }

    struct Recipe {
        let name: String
        let items: [FoodBreakdownItem]
        let steps: String
    }

    // MARK: - Datos (noviembre 2026)

    static let skyr = Product(name: "Skyr natural Danone", kcal: 51, proteinG: 9, carbsG: 3.4, fatG: 0.1, fiberG: 0,
                              packageG: 400, source: "Open Food Facts, EAN 8410500031619 (la ficha de Consum no trae tabla)")
    static let oats = Product(name: "Copos de avena Consum", kcal: 363, proteinG: 12, carbsG: 59.6, fatG: 6.9, fiberG: 10.4,
                              packageG: 500, source: "Etiqueta Consum 7427933")
    static let granola = Product(name: "Granola con Avena Kellogs", kcal: 451, proteinG: 10, carbsG: 73, fatG: 11, fiberG: 10,
                                 packageG: 320, source: "Etiqueta Special K Granola Classic, Consum 7474963")
    static let bread = Product(name: "Pan molde 100% integral Consum", kcal: 249, proteinG: 10, carbsG: 40, fatG: 4.1, fiberG: 6,
                               packageG: 460, source: "Etiqueta Consum 7069800 (rebanada de 29 g)")
    static let tuna = Product(name: "Atún claro al natural Consum", kcal: 103, proteinG: 24, carbsG: 0.9, fatG: 0.4, fiberG: 0,
                              packageG: 336, source: "Etiqueta Consum 7358620, por 100 g escurrido (lata de 56 g escurrido)")
    static let egg = Product(name: "Huevo", kcal: 143, proteinG: 12.6, carbsG: 0.7, fatG: 9.5, fiberG: 0,
                             packageG: 0, source: "USDA, huevo entero crudo (el envase Monterde no trae tabla)")
    static let banana = Product(name: "Plátano", kcal: 89, proteinG: 1.1, carbsG: 22.8, fatG: 0.3, fiberG: 2.6,
                                packageG: 0, source: "USDA, fruta fresca sin etiqueta")
    static let tomato = Product(name: "Tomate", kcal: 18, proteinG: 0.9, carbsG: 3.9, fatG: 0.2, fiberG: 1.2,
                                packageG: 0, source: "USDA, fruta fresca sin etiqueta")
    static let apple = Product(name: "Manzana verde", kcal: 58, proteinG: 0.4, carbsG: 13.6, fatG: 0.2, fiberG: 2.8,
                               packageG: 0, source: "USDA, Granny Smith")

    static let products = [skyr, oats, granola, bread, tuna, egg, banana, tomato, apple]

    static let recipes = [
        Recipe(name: "Bowl de skyr con avena y granola",
               items: [skyr.portion(300), oats.portion(60), granola.portion(30), banana.portion(120)],
               steps: """
               1. Pon 3 tarrinas de skyr (300 g) en un bol.
               2. Añade 60 g de copos de avena y remueve. Si te gusta más blanda, déjala 5 minutos.
               3. Corta un plátano en rodajas por encima.
               4. Termina con 30 g de granola para que cruja.
               """),
        Recipe(name: "Tostadas con huevo y atún",
               items: [bread.portion(58), egg.portion(150), tuna.portion(112), tomato.portion(100), apple.portion(180)],
               steps: """
               1. Tuesta 2 rebanadas de pan integral.
               2. Bate 3 huevos con una pizca de sal y cuájalos a fuego medio, removiendo, en una sartén antiadherente.
               3. Escurre 2 latas de atún al natural.
               4. Corta un tomate en rodajas sobre el pan y reparte encima el huevo y el atún.
               5. De postre, una manzana verde.
               """)
    ]

    // MARK: - Carga

    @MainActor
    static func runIfNeeded(context: ModelContext) {
        var done = Set(UserDefaults.standard.stringArray(forKey: seededKey) ?? [])
        do {
            let existing = Set(try context.fetch(FetchDescriptor<SavedMeal>()).map(\.name))
            var inserted = 0
            func add(_ id: String, _ make: () -> SavedMeal) {
                guard !done.contains(id) else { return }
                let meal = make()
                if !existing.contains(meal.name) {
                    context.insert(meal)
                    inserted += 1
                }
                done.insert(id)
            }
            for p in products {
                add("product:\(p.name)") { makeProduct(p) }
            }
            for r in recipes {
                add("recipe:\(r.name)") { makeRecipe(r) }
            }
            if inserted > 0 {
                try context.save()
                log.info("alimentos precargados: \(inserted)")
            }
            UserDefaults.standard.set(Array(done).sorted(), forKey: seededKey)
        } catch {
            log.error("FoodSeeder: \(String(describing: error), privacy: .public)")
        }
    }

    static func makeProduct(_ p: Product) -> SavedMeal {
        let item = p.portion(100)
        let meal = SavedMeal(name: p.name, kcal: item.kcal, proteinG: item.proteinG, carbsG: item.carbsG,
                             fatG: item.fatG, fiberG: item.fiberG, breakdown: [item])
        meal.packageG = p.packageG
        meal.isStaple = true
        return meal
    }

    static func makeRecipe(_ r: Recipe) -> SavedMeal {
        let t = FoodMath.computeTotals(r.items)
        let meal = SavedMeal(name: r.name, kcal: t.kcal, proteinG: t.proteinG, carbsG: t.carbsG,
                             fatG: t.fatG, fiberG: t.fiberG, breakdown: r.items)
        meal.steps = r.steps
        meal.isStaple = true
        return meal
    }
}
