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
        if let w = weighIns.max(by: { $0.date < $1.date })?.weightKg {
            let navy = BodyFat.navyMale(
                waistCm: waistSamples.max(by: { $0.date < $1.date })?.cm,
                neckCm: profile?.neckCm, heightCm: profile?.heightCm)
            let bia = weighIns.max(by: { $0.date < $1.date })?.bodyFatPct
            let wt = WaistTrendMath.compute(samples: waistSamples)
            let waistPerWeek = wt.slopeCmPerDay.map { $0 * 7 }
            if let fat = BodyFat.blended(bia: bia, navy: navy),
               let maintenance = MaintenanceResolver.resolve(
                    weightKg: w, fatPct: fat,
                    kcalByDay: kcalByDay, weighIns: weighIns,
                    healthTDEE: healthTDEE, waistCmPerWeek: waistPerWeek,
                    stepsByDay: stepsByDay, now: now) {
                let t = AdaptiveGoal.compute(
                    maintenanceKcal: maintenance.kcal,
                    weightKg: w,
                    goalWeightKg: profile?.goalWeightKg ?? w,
                    goalDate: profile?.goalDate,
                    waistCmPerWeek: waistPerWeek,
                    now: now)
                return Result(kcal: t.kcal, proteinG: t.proteinG,
                              maintenanceSource: maintenance.source, isProjection: true)
            }
        }
        return Result(kcal: profile?.goalKcal ?? 2500,
                      proteinG: profile?.goalProteinG ?? 130,
                      maintenanceSource: nil, isProjection: false)
    }
}
