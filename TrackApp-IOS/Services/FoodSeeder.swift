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
    static let bread = Product(name: "Pan molde 100% integral Consum", kcal: 232, proteinG: 9.4, carbsG: 38, fatG: 3.6, fiberG: 6,
                               packageG: 450, source: "Open Food Facts, EAN 8414807519986 (Consum 7149086, sin corteza, 16 rebanadas); fibra de la etiqueta del integral 7069800, OFF no la trae")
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

    /// Misma lata con su aceite: columna "peso neto" de la etiqueta. Lata de 70 g.
    static let tunaOilRaw = Product(name: "Atún en aceite de oliva (sin escurrir)", kcal: 310, proteinG: 18, carbsG: 0.9, fatG: 26, fiberG: 0,
                                    packageG: 420, source: "Etiqueta Consum 7083231, peso neto")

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

    /// Datos de tienda para guardados que ya existen (se buscan por nombre).
    /// Fotos, enlaces y formatos sacados de la API de tienda.consum.es; los
    /// ingredientes, de Open Food Facts por EAN. Solo `macros` sobrescribe valores.
    struct StoreLink {
        let name: String
        var rename: String? = nil
        let brand: String
        var store = "Consum"
        let packageG: Int
        let productURL: String
        let imageURL: String
        let ingredients: String
        let portions: [FoodPortion]
        var macros: Product? = nil
    }

    // Impact Whey Isolate chocolate (milkshake), bolsa de 2,79 kg. Los tres guardados
    // ya tienen los valores de la etiqueta (350 kcal, P 71, C 9,2, G 2,2 por 100 g).
    private static let impactURL = "https://www.myprotein.es/p/nutricion-deportiva/impact-whey-isolate/10530911/?variation=17923711"
    private static let impactImage = "https://static.thcdn.com/productimg/300/300/17923711-5565349218029815.jpg"
    private static let impactIngredients = "Mezcla de proteínas (77 %) (aislado de proteína de suero de leche (leche), aislado de proteína de leche de pasto) (contiene emulsionantes (lecitina de soja, lecitina de girasol)), cacao en polvo desgrasado, leche desnatada en polvo (leche), aroma natural, espesante (goma guar), sal, edulcorante (sucralosa)."

    /// Guardados que sobran y se borran una vez (a petición del usuario, 2026-11-21):
    /// el cazo de 30 g del Impact principal ya cubre 1 o 2 cazos.
    static let retiredNames = ["Impact Whey Isolate 30gr", "Impact Whey isolate 2cups"]

    static let storeLinks: [StoreLink] = [
        // Fruta suelta: se apunta por piezas. Peso medio de la parte comestible
        // (banana mediana ≈ 180 g con piel; Granny Smith mediana ≈ 180 g).
        // Banana, no plátano canario.
        StoreLink(name: "Plátano", brand: "Banana", packageG: 0,
                  productURL: "https://tienda.consum.es/es/p/banana/7243525",
                  imageURL: "https://cdn-consum.aktiosdigitalservices.com/tol/consum/media/product/img/300x300/7243525_001.jpg",
                  ingredients: "", portions: [FoodPortion(name: "plátano", grams: 120)]),
        StoreLink(name: "Manzana verde", brand: "Granny Smith", packageG: 0,
                  productURL: "https://tienda.consum.es/es/p/manzana-granny-smith/2600781",
                  imageURL: "https://cdn-consum.aktiosdigitalservices.com/tol/consum/media/product/img/300x300/2600781_001.jpg",
                  ingredients: "", portions: [FoodPortion(name: "manzana", grams: 180)]),
        // Etiqueta Nestlé 2025 por 100 g (foto en Open Food Facts, EAN 8435257070636).
        StoreLink(name: "Yogurt kefir natural 0%", brand: "Nestlé", packageG: 500,
                  productURL: "https://tienda.consum.es/es/p/kefir-0-natural/7459845",
                  imageURL: "https://cdn-consum.aktiosdigitalservices.com/tol/consum/media/product/img/300x300/7459845_001.jpg?t=20260113170002",
                  ingredients: "Leche pasteurizada desnatada, proteínas lácteas, sales minerales lácteas, fermentos lácteos, gránulos de kéfir, levaduras, vitamina D. Puede contener gluten.",
                  portions: [FoodPortion(name: "botella", grams: 500)],
                  macros: Product(name: "Yogurt kefir natural 0%", kcal: 34, proteinG: 3.5, carbsG: 4.3, fatG: 0.1, fiberG: 0,
                                  packageG: 500, source: "Etiqueta Nestlé 2025, Consum 7459845")),
        // Etiqueta Consum Eco por 100 g (foto en Open Food Facts, EAN 8414807548931).
        // El guardado tenía valores genéricos de USDA (389 kcal, P 16,9).
        StoreLink(name: "Avena integral", brand: "Consum Eco", packageG: 500,
                  productURL: "https://tienda.consum.es/es/p/copos-avena-integral-ecologicos/7347060",
                  imageURL: "https://cdn-consum.aktiosdigitalservices.com/tol/consum/media/product/img/300x300/7347060_001.jpg?t=20210220083003",
                  ingredients: "Copos suaves de avena integral (gluten).",
                  portions: [],
                  macros: Product(name: "Avena integral", kcal: 347, proteinG: 10.9, carbsG: 57.6, fatG: 5.7, fiberG: 10.3,
                                  packageG: 500, source: "Etiqueta Consum Eco 7347060")),
        // Etiqueta Puleva Vita Calcio semidesnatada por 100 ml (foto en Open Food Facts,
        // EAN 8411700004762). El guardado tenía valores de otra leche (40 kcal, P 3).
        StoreLink(name: "Leche Puleva Calcio Semi desnatada", brand: "Puleva", packageG: 1000,
                  productURL: "https://tienda.consum.es/es/p/leche-calcio-semidesnatada-brik/584482",
                  imageURL: "https://cdn-consum.aktiosdigitalservices.com/tol/consum/media/product/img/300x300/584482_001.jpg?t=20240823091501",
                  ingredients: "Leche semidesnatada, proteínas lácteas (leche), sales de calcio de leche, estabilizante (fosfato disódico) y vitaminas A, D y K.",
                  portions: [FoodPortion(name: "vaso", grams: 250)],
                  macros: Product(name: "Leche Puleva Calcio Semi desnatada", kcal: 50, proteinG: 3.9, carbsG: 5.1, fatG: 1.6, fiberG: 0,
                                  packageG: 1000, source: "Etiqueta Puleva, Consum 584482")),
        // Tabla de optimilk.es por 100 ml (densidad ~1). El guardado tenía valores de
        // otro producto (146 kcal, P 3,2). Sin dato de fibra.
        StoreLink(name: "Optimik Café con leche", brand: "Optimilk", store: "Optimilk", packageG: 330,
                  productURL: "https://optimilk.es/batido-proteina-cafe/",
                  imageURL: "https://optimilk.es/wp-content/uploads/pro-cafe-con-leche.webp",
                  ingredients: "Leche desnatada ultrafiltrada (98%), café liofilizado (0,8%), edulcorante (sucralosa), estabilizantes (celulosa, polifosfato de sodio y goma de celulosa), aroma y lactasa.",
                  portions: [FoodPortion(name: "botella", grams: 330)],
                  macros: Product(name: "Optimik Café con leche", kcal: 56, proteinG: 8.3, carbsG: 5.5, fatG: 0.1, fiberG: 0,
                                  packageG: 330, source: "optimilk.es, optimilk PRO café con leche")),
        // Ya tiene los valores de la etiqueta (87 kcal, P 6,6, C 13, G 0, Fib 4,6 por 100 g).
        StoreLink(name: "Lentejas", brand: "Consum", packageG: 400,
                  productURL: "https://tienda.consum.es/es/p/lenteja-pardina-cocida-frasco/7043982",
                  imageURL: "https://cdn-consum.aktiosdigitalservices.com/tol/consum/media/product/img/300x300/7043982_001.jpg?t=20261026130006",
                  ingredients: "Lentejas, agua, sal, antioxidantes (E385, E300).",
                  portions: []),
        // Etiqueta Consum en crudo (342 kcal, P 7,4, C 76, G 0,7, Fib 1 por 100 g) dividida
        // entre 2,8: rendimiento del arroz largo hervido en agua sin aceite (USDA: 365 kcal
        // crudo frente a 130 cocido). El paquete de 1 kg crudo da unos 2,8 kg cocido.
        StoreLink(name: "Arroz blanco cocido", brand: "Consum", packageG: 2800,
                  productURL: "https://tienda.consum.es/es/p/arroz-largo/7022754",
                  imageURL: "https://cdn-consum.aktiosdigitalservices.com/tol/consum/media/product/img/300x300/7022754_001.jpg?t=20230128040002",
                  ingredients: "Arroz largo.",
                  portions: [],
                  macros: Product(name: "Arroz blanco cocido", kcal: 122, proteinG: 2.6, carbsG: 27.1, fatG: 0.3, fiberG: 0.4,
                                  packageG: 2800, source: "Etiqueta Consum 7022754 en crudo ÷ 2,8")),
        // Etiqueta Consum 2025 (foto en Open Food Facts, EAN 8414807514844): valores por
        // 100 g de peso neto escurrido. Lata de 70 g neto, 52 g escurrido.
        StoreLink(name: "Atún en aceite de oliva", rename: "Atún en aceite de oliva (escurrido)", brand: "Consum", packageG: 312,
                  productURL: "https://tienda.consum.es/es/p/atun-claro-aceite-oliva-pack-de-6/7083231",
                  imageURL: "https://cdn-consum.aktiosdigitalservices.com/tol/consum/media/product/img/300x300/7083231_001.jpg?t=20240509040001",
                  ingredients: "Atún claro (pescado), aceite de oliva y sal.",
                  portions: [FoodPortion(name: "lata", grams: 52)],
                  macros: Product(name: "Atún en aceite de oliva", kcal: 219, proteinG: 20, carbsG: 0.9, fatG: 15, fiberG: 0,
                                  packageG: 312, source: "Etiqueta Consum 7083231, escurrido")),
        StoreLink(name: tunaOilRaw.name, brand: "Consum", packageG: 420,
                  productURL: "https://tienda.consum.es/es/p/atun-claro-aceite-oliva-pack-de-6/7083231",
                  imageURL: "https://cdn-consum.aktiosdigitalservices.com/tol/consum/media/product/img/300x300/7083231_001.jpg?t=20240509040001",
                  ingredients: "Atún claro (pescado), aceite de oliva y sal.",
                  portions: [FoodPortion(name: "lata", grams: 70)]),
        StoreLink(name: "Impact Whey Isolate", brand: "Myprotein", store: "Myprotein", packageG: 2790,
                  productURL: impactURL, imageURL: impactImage, ingredients: impactIngredients,
                  portions: [FoodPortion(name: "cazo", grams: 30)]),
        StoreLink(name: "Impact Whey Isolate 30gr", brand: "Myprotein", store: "Myprotein", packageG: 2790,
                  productURL: impactURL, imageURL: impactImage, ingredients: impactIngredients,
                  portions: [FoodPortion(name: "cazo", grams: 30)]),
        StoreLink(name: "Impact Whey isolate 2cups", brand: "Myprotein", store: "Myprotein", packageG: 2790,
                  productURL: impactURL, imageURL: impactImage, ingredients: impactIngredients,
                  portions: [FoodPortion(name: "cazo", grams: 30)]),
        // Yfood cacao: etiqueta por 100 ml (foto en Open Food Facts, EAN 4260556635361).
        // Ingredientes sin publicar ni en Consum ni en Open Food Facts.
        StoreLink(name: "Yfood", brand: "Yfood", packageG: 500,
                  productURL: "https://tienda.consum.es/es/p/batido-sabor-cacao-comida-completa/7467264",
                  imageURL: "https://cdn-consum.aktiosdigitalservices.com/tol/consum/media/product/img/300x300/7467264_001.jpg?t=20251014091502",
                  ingredients: "",
                  portions: [FoodPortion(name: "botella", grams: 500)],
                  macros: Product(name: "Yfood", kcal: 100, proteinG: 6, carbsG: 7.3, fatG: 4.8, fiberG: 1.8,
                                  packageG: 500, source: "Etiqueta Yfood cacao, Consum 7467264")),
        // Ya guardado por botella entera (500 g) con los valores de la etiqueta.
        StoreLink(name: "Yfood 500ml", brand: "Yfood", packageG: 500,
                  productURL: "https://tienda.consum.es/es/p/batido-sabor-cacao-comida-completa/7467264",
                  imageURL: "https://cdn-consum.aktiosdigitalservices.com/tol/consum/media/product/img/300x300/7467264_001.jpg?t=20251014091502",
                  ingredients: "",
                  portions: []),
        StoreLink(name: "Yogurt kefir de fresa", brand: "Nestlé", packageG: 500,
                  productURL: "https://tienda.consum.es/es/p/kefir-sabor-fresa/7445315",
                  imageURL: "https://cdn-consum.aktiosdigitalservices.com/tol/consum/media/product/img/300x300/7445315_001.jpg?t=20260113170002",
                  ingredients: "Leche pasteurizada semidesnatada, agua, espesante (goma garrofín), aroma natural de fresa, colorante (antocianinas), corrector de acidez (ácido cítrico), edulcorantes (aspartamo, acesulfamo K), fermentos lácteos, gránulos de kéfir, levaduras. Puede contener gluten. Contiene una fuente de fenilalanina.",
                  portions: [FoodPortion(name: "botella", grams: 500)],
                  // Etiqueta de 2025 (foto en Open Food Facts, EAN 8435257045641), por 100 g.
                  macros: Product(name: "Yogurt kefir de fresa", kcal: 39, proteinG: 3, carbsG: 3.5, fatG: 1.3, fiberG: 0.1,
                                  packageG: 500, source: "Etiqueta Nestlé 2025, Consum 7445315")),
        StoreLink(name: "Clear Whey", brand: "Myprotein", store: "Myprotein", packageG: 500,
                  productURL: "https://www.myprotein.es/p/nutricion-deportiva/clear-whey-protein-y-colageno/17263290/",
                  imageURL: "https://static.thcdn.com/productimg/300/300/17263295-1395366322728316.jpg",
                  ingredients: "Mezcla de proteínas (92%) (aislado de proteína de lactosuero hidrolizada (leche) (contiene antiespumante (dióxido de silicio), aceite de colza), péptidos de colágeno bovino hidrolizado), aromas naturales, edulcorante (sucralosa), concentrado de remolacha, antiespumantes (dióxido de silicio, dimetilpolisiloxano), vitamina C.",
                  portions: [FoodPortion(name: "ración", grams: 25)],
                  // Etiqueta de myprotein.es, sabor frambuesa y limonada, por 100 g.
                  macros: Product(name: "Clear Whey", kcal: 355, proteinG: 85, carbsG: 3.4, fatG: 0, fiberG: 0,
                                  packageG: 500, source: "myprotein.es 17263290")),
        StoreLink(name: "Pan molde 100% integral Consum", brand: "Consum", packageG: 450,
                  productURL: "https://tienda.consum.es/es/p/pan-molde-100-integral-sin-corteza/7149086",
                  imageURL: "https://cdn-consum.aktiosdigitalservices.com/tol/consum/media/product/img/300x300/7149086_001.jpg?t=20240224040001",
                  ingredients: "Harina de trigo, harina integral de trigo (28%), agua, aceites vegetales (girasol, soja) en proporción variable, levadura, azúcar, sal, suero de leche en polvo, fibra de avena, emulgentes: E-481 y E-471, gluten de trigo, conservadores: E-282 y E-200, estabilizante: goma guar, agente de tratamiento de la harina: ácido ascórbico y aroma. Contiene gluten.",
                  portions: [FoodPortion(name: "rebanada", grams: 28)], macros: bread),
        StoreLink(name: "Copos de avena Consum", brand: "Consum", packageG: 500,
                  productURL: "https://tienda.consum.es/es/p/copos-de-avena/7427933",
                  imageURL: "https://cdn-consum.aktiosdigitalservices.com/tol/consum/media/product/img/300x300/7427933_001.jpg?t=20240312091501",
                  ingredients: "Copos de avena integral (gluten).",
                  portions: []),
        StoreLink(name: "Atún claro al natural Consum", brand: "Consum", packageG: 336,
                  productURL: "https://tienda.consum.es/es/p/atun-claro-natural-pack-de-6/7358620",
                  imageURL: "https://cdn-consum.aktiosdigitalservices.com/tol/consum/media/product/img/300x300/7358620_001.jpg?t=20240327091500",
                  ingredients: "Atún claro (pescado), agua, sal.",
                  portions: [FoodPortion(name: "lata", grams: 56)]),
        StoreLink(name: "Skyr natural Danone", brand: "Danone", packageG: 400,
                  productURL: "https://tienda.consum.es/es/p/skyr-natural-pack-4-unidades/7460723",
                  imageURL: "https://cdn-consum.aktiosdigitalservices.com/tol/consum/media/product/img/300x300/7460723_001.jpg?t=20260423041501",
                  ingredients: "Leche desnatada pasteurizada,  fermentos lácticos.",
                  portions: [FoodPortion(name: "tarrina", grams: 100)]),
        StoreLink(name: "Granola con Avena Kellogs", brand: "Special K", packageG: 320,
                  productURL: "https://tienda.consum.es/es/p/granola-con-avena-classis/7474963",
                  imageURL: "https://cdn-consum.aktiosdigitalservices.com/tol/consum/media/product/img/300x300/7474963_001.jpg?t=20260424130006",
                  ingredients: "Avena integral (73%), azúcar, aceite de girasol, harina de trigo (6%), jarabe de glucosa, fibra de maíz, cebada inflada (2%), emulgente (lecitina de soja), aromas naturales, extracto de malta de cebada.",
                  portions: []),
        StoreLink(name: "Cheetos sticks", brand: "Cheetos", packageG: 96,
                  productURL: "https://tienda.consum.es/es/p/cheetos-sticks-palitos-bolsa/7411275",
                  imageURL: "https://cdn-consum.aktiosdigitalservices.com/tol/consum/media/product/img/300x300/7411275_001.jpg?t=20260327041501",
                  ingredients: "Sémola de maíz (33%), aceite de maíz, copos de patata, harina de trigo (17%), aroma a queso y ketchup (lactosa, sustancias aromatizantes, azúcar, potenciadores del sabor (glutamato monosódico, inosinato y guanilato disódicos), suero de leche en polvo, queso en polvo (de leche), edulcorante (aspartamo), especias), harina de arroz (1,7%), maltodextrina, sal, colorante (extracto de pimentón).",
                  portions: [FoodPortion(name: "bolsa", grams: 96)]),
        StoreLink(name: "Cheetos Gustosines", brand: "Cheetos", packageG: 75,
                  productURL: "https://tienda.consum.es/es/p/cheetos-gustosines-bolsa/7453041",
                  imageURL: "https://cdn-consum.aktiosdigitalservices.com/tol/consum/media/product/img/300x300/7453041_001.jpg?t=20250225170001",
                  ingredients: "Sémola de maíz (86%), aceite de colza, sal, aromas (contiene trigo), potenciador del sabor (glutamato monosódico). Puede contener soja.",
                  portions: [FoodPortion(name: "bolsa", grams: 75)]),
        StoreLink(name: "Puleva Calcio Desnatada", brand: "Puleva", packageG: 1000,
                  productURL: "https://tienda.consum.es/es/p/leche-calcio-desnatada-brik/289512",
                  imageURL: "https://cdn-consum.aktiosdigitalservices.com/tol/consum/media/product/img/300x300/289512_001.jpg?t=20240823091501",
                  ingredients: "Leche desnatada, proteínas lácteas (leche), sales de de calcio de leche, estabilizante (fosfato disódico) y vitaminas A, D y K.",
                  portions: [FoodPortion(name: "vaso", grams: 250)]),
        StoreLink(name: "Leche Puleva Omega 3 Desnatada", brand: "Puleva", packageG: 1000,
                  productURL: "https://tienda.consum.es/es/p/bebida-lactea-desnatada-omega-3-brik/1509256",
                  imageURL: "https://cdn-consum.aktiosdigitalservices.com/tol/consum/media/product/img/300x300/1509256_001.jpg?t=20231025040003",
                  ingredients: "Leche desnatada (80%), permeado de leche reconstituido, aceite de girasol alto oleico, emulgentes (lecitinas de soja y ésteres cítricos de monoglicéridos y diglicéridos), aceite de pescado azul, estabilizantes (citrato tripotásico, trifosfato pentasódico), aceite de oliva virgen extra, vitaminas (A, B6, ácido fólico, C, D, E y B12), antioxidantes (extracto rico en tocoferoles y palmitato de ascorbilo), extracto de té verde (0,005%) y extracto de uva (0,001%).",
                  portions: [FoodPortion(name: "vaso", grams: 250)]),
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
            add("product:\(tunaOilRaw.name)") {
                let meal = makeProduct(tunaOilRaw)
                meal.isStaple = false
                return meal
            }
            for r in recipes {
                add("recipe:\(r.name)") { makeRecipe(r) }
            }
            // Vincular a la tienda los guardados que ya existían (una vez cada uno).
            let all = try context.fetch(FetchDescriptor<SavedMeal>())
            for link in storeLinks where !done.contains("link:\(link.name)") {
                if let meal = all.first(where: { $0.name == link.name }), meal.productURL.isEmpty {
                    apply(link, to: meal)
                    inserted += 1
                }
                done.insert("link:\(link.name)")
            }
            // Renombrar aparte: el vínculo pudo aplicarse antes de existir `rename`.
            for link in storeLinks where link.rename != nil && !done.contains("rename:\(link.name)") {
                if let meal = all.first(where: { $0.name == link.name }) {
                    meal.name = link.rename!
                    if var items = meal.breakdown, items.count == 1 { items[0].name = meal.name; meal.breakdown = items }
                    inserted += 1
                }
                done.insert("rename:\(link.name)")
            }
            for name in retiredNames where !done.contains("retire:\(name)") {
                if let meal = all.first(where: { $0.name == name }) {
                    context.delete(meal)
                    inserted += 1
                }
                done.insert("retire:\(name)")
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

    static func apply(_ link: StoreLink, to meal: SavedMeal) {
        meal.brand = link.brand
        meal.store = link.store
        meal.productURL = link.productURL
        meal.imageURL = link.imageURL
        meal.ingredients = link.ingredients
        meal.packageG = link.packageG
        if meal.portions == nil, !link.portions.isEmpty { meal.portions = link.portions }
        if let m = link.macros {
            var item = m.portion(100)
            item.name = meal.name
            meal.kcal = item.kcal
            meal.proteinG = item.proteinG
            meal.carbsG = item.carbsG
            meal.fatG = item.fatG
            meal.fiberG = item.fiberG
            meal.breakdown = [item]
        }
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
