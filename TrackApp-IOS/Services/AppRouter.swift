//
//  AppRouter.swift
//  TrackApp-IOS
//
//  Enrutado ligero entre tabs (§8). Permite que acciones de una pantalla
//  cambien de tab (p.ej. "Añadir" en Hoy → Comidas).
//

import SwiftUI

enum AppTab: Hashable {
    case food, training, skin, supplements, settings
}

@Observable
final class AppRouter {
    var selectedTab: AppTab = .food
    /// Día que "Añadir" en Hoy pide precargar en Registrar comida; FoodView lo
    /// consume (lo pone a nil) al aplicarlo.
    var pendingFoodDay: Date?

    func go(to tab: AppTab) {
        selectedTab = tab
    }

    /// Abre Registrar comida con la fecha de `day` (hoy o un día pasado).
    func logFood(on day: Date) {
        pendingFoodDay = day
        selectedTab = .food
    }
}
