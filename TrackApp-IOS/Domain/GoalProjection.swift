//
//  GoalProjection.swift
//  TrackApp-IOS
//
//  Objetivo diario calculado AHORA con una fuente validada de mantenimiento, en
//  vez del que se fijó el lunes pasado. Lo usan Hoy, Ajustes y las vistas que
//  planifican hacia delante para que todas enseñen el mismo número.
//

import Foundation

enum GoalProjection {
    struct Result {
        var kcal: Int
        var proteinG: Int
        var maintenanceSource: MaintenanceSource?
        /// false = no había datos para proyectar y se usa el objetivo guardado.
        var isProjection: Bool
    }

    static func current(weighIns: [WeighIn], waistSamples: [WaistSample],
                        kcalByDay: [String: Int], healthTDEE: Int?,
                        stepsByDay: [String: Int] = [:],
                        profile: UserProfile?, now: Date = Date()) -> Result {
        if let r = AdaptiveGoal.current(
            weighIns: weighIns, waistSamples: waistSamples, kcalByDay: kcalByDay,
            healthTDEE: healthTDEE, stepsByDay: stepsByDay,
            neckCm: profile?.neckCm, heightCm: profile?.heightCm,
            goalWeightKg: profile?.goalWeightKg, goalDate: profile?.goalDate, now: now) {
            return Result(kcal: r.target.kcal, proteinG: r.target.proteinG,
                          maintenanceSource: r.maintenance.source, isProjection: true)
        }
        return Result(kcal: profile?.goalKcal ?? 2500,
                      proteinG: profile?.goalProteinG ?? 130,
                      maintenanceSource: nil, isProjection: false)
    }
}
