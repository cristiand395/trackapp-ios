//
//  GoalProjection.swift
//  TrackApp-IOS
//
//  Objetivo diario calculado AHORA con el motor adaptativo, en vez del que se
//  fijó el lunes pasado. Lo usan las vistas que planifican hacia delante (plan
//  semanal, plan de compra): comprar con el objetivo viejo desajusta la semana.
//

import Foundation

enum GoalProjection {
    struct Result {
        var kcal: Int
        var proteinG: Int
        /// false = no había datos para proyectar y se usa el objetivo guardado.
        var isProjection: Bool
    }

    static func current(weighIns: [WeighIn], waistSamples: [WaistSample],
                        kcalByDay: [String: Int], profile: UserProfile?) -> Result {
        if let adaptive = AdaptiveMaintenance.estimate(kcalByDay: kcalByDay, weighIns: weighIns),
           let w = weighIns.max(by: { $0.date < $1.date })?.weightKg {
            let navy = BodyFat.navyMale(
                waistCm: waistSamples.max(by: { $0.date < $1.date })?.cm,
                neckCm: profile?.neckCm, heightCm: profile?.heightCm)
            let bia = weighIns.max(by: { $0.date < $1.date })?.bodyFatPct
            let fat = BodyFat.blended(bia: bia, navy: navy) ?? 18
            let wt = WaistTrendMath.compute(samples: waistSamples)
            let t = AdaptiveGoal.compute(
                maintenanceKcal: adaptive.maintenanceKcal,
                weightKg: w, workingFatPct: fat,
                goalWeightKg: profile?.goalWeightKg ?? w,
                goalDate: profile?.goalDate,
                observedRateKgPerWeek: adaptive.weeklyRateRawKg,
                waistCmPerWeek: wt.slopeCmPerDay.map { $0 * 7 })
            return Result(kcal: t.kcal, proteinG: t.proteinG, isProjection: true)
        }
        return Result(kcal: profile?.goalKcal ?? 2500,
                      proteinG: profile?.goalProteinG ?? 130, isProjection: false)
    }
}
