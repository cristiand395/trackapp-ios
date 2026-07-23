//
//  AppRouter.swift
//  TrackApp-IOS
//
//  Enrutado ligero entre tabs (§8). Permite que acciones de una pantalla
//  cambien de tab (p.ej. "Añadir" en Hoy → Comidas).
//

import SwiftUI

enum AppTab: Hashable {
    case today, food, training, skin, settings
}

@Observable
final class AppRouter {
    var selectedTab: AppTab = .today

    func go(to tab: AppTab) {
        selectedTab = tab
    }
}
