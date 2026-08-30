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
    /// Aplica el objetivo si toca (nuevo ciclo semanal) y hay mantenimiento real.
    /// El ciclo arranca el `weekday` configurado (1=domingo…7=sábado; por defecto
    /// lunes). Devuelve el objetivo aplicado, o nil si no procede.
    @MainActor
    @discardableResult
    static func runIfDue(context: ModelContext,
                         health: HealthMetricsStore,
                         foodTotals: FoodTotalsStore,
                         weekday: Int = 2,
                         now: Date = Date()) -> GoalTarget? {
        guard let profile = try? context.fetch(FetchDescriptor<UserProfile>()).first else { return nil }

        // ¿Ya se actualizó en el ciclo actual? El ciclo empieza a las 00:00 del
        // último `weekday` (incluido hoy si hoy es ese día).
        var cal = Calendar.current; cal.timeZone = .current
        let boundary = lastCycleStart(weekday: weekday, now: now, calendar: cal)
        if let last = profile.goalsUpdatedAt, last >= boundary {
            return nil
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
            goalDate: profile.goalDate,
            observedRateKgPerWeek: adaptive.weeklyRateRawKg,
            waistCmPerWeek: waistPerWeek)

        profile.goalKcal = target.kcal
        profile.goalProteinG = target.proteinG
        profile.goalsUpdatedAt = now
        try? context.save()
        return target
    }

    /// 00:00 del último día-de-ciclo (incluido hoy si coincide).
    static func lastCycleStart(weekday: Int, now: Date, calendar: Calendar) -> Date {
        let today = calendar.startOfDay(for: now)
        let todayWd = calendar.component(.weekday, from: today)
        var diff = todayWd - weekday
        if diff < 0 { diff += 7 }
        return calendar.date(byAdding: .day, value: -diff, to: today) ?? today
    }
}
