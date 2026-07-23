//
//  WeeklyGoalUpdater.swift
//  TrackApp-IOS
//
//  Actualización automática del objetivo al empezar una nueva semana ISO (lunes):
//  recalcula kcal/proteína con el objetivo por ritmo (AdaptiveGoal) usando el
//  mantenimiento real. Solo actúa si hay datos suficientes; si no, no toca nada.
//

import Foundation
import SwiftData

enum WeeklyGoalUpdater {
    /// Aplica el objetivo si toca (nueva semana) y hay mantenimiento real.
    /// Devuelve el objetivo aplicado, o nil si no procede.
    @MainActor
    @discardableResult
    static func runIfDue(context: ModelContext,
                         health: HealthMetricsStore,
                         foodTotals: FoodTotalsStore,
                         now: Date = Date()) -> GoalTarget? {
        guard let profile = try? context.fetch(FetchDescriptor<UserProfile>()).first else { return nil }

        // ¿Estamos en una semana ISO distinta a la de la última actualización?
        var cal = Calendar(identifier: .iso8601); cal.timeZone = .current
        if let last = profile.goalsUpdatedAt {
            let a = cal.dateComponents([.weekOfYear, .yearForWeekOfYear], from: last)
            let b = cal.dateComponents([.weekOfYear, .yearForWeekOfYear], from: now)
            if a.weekOfYear == b.weekOfYear && a.yearForWeekOfYear == b.yearForWeekOfYear {
                return nil
            }
        }

        guard let adaptive = AdaptiveMaintenance.estimate(
                kcalByDay: foodTotals.kcalByDay, weighIns: health.weighIns, now: now),
              let w = health.latestWeighIn?.weightKg else { return nil }

        let navy = BodyFat.navyMale(
            waistCm: health.waistSamples.max(by: { $0.date < $1.date })?.cm,
            neckCm: profile.neckCm, heightCm: profile.heightCm)
        guard let fat = BodyFat.blended(bia: health.latestWeighIn?.bodyFatPct, navy: navy) else { return nil }

        let wt = WaistTrendMath.compute(samples: health.waistSamples)
        let waistPerWeek = wt.slopeCmPerDay.map { $0 * 7 } // sin redondeos intermedios

        let target = AdaptiveGoal.compute(
            maintenanceKcal: adaptive.maintenanceKcal,
            weightKg: w, workingFatPct: fat,
            goalWeightKg: profile.goalWeightKg ?? w,
            observedRateKgPerWeek: adaptive.weeklyRateRawKg,
            waistCmPerWeek: waistPerWeek)

        profile.goalKcal = target.kcal
        profile.goalProteinG = target.proteinG
        profile.goalsUpdatedAt = now
        try? context.save()
        return target
    }
}
