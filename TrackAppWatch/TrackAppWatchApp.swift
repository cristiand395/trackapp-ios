//
//  TrackAppWatchApp.swift
//  TrackAppWatch
//
//  App del Apple Watch: ejecuta las rutinas guardadas en el iPhone (superseries
//  incluidas), guarda el entreno en Salud y devuelve las series al iPhone.
//

import SwiftUI

@main
struct TrackAppWatchApp: App {
    @State private var store = WatchStore.shared

    init() { WatchStore.shared.activate() }

    var body: some Scene {
        WindowGroup {
            RoutineListView()
                .environment(store)
        }
    }
}
