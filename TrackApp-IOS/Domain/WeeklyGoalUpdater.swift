//
//  WeeklyGoalUpdater.swift
//  TrackApp-IOS
//
//  Actualización automática del objetivo al empezar una nueva semana ISO (lunes):
//  recalcula kcal/proteína con el objetivo por ritmo (AdaptiveGoal) usando una
//  fuente de mantenimiento validada. Si no hay ninguna fiable, no toca nada.
//

import Foundation
import SwiftData

enum WeeklyGoalUpdater {
    /// Sube cuando cambia el cálculo del objetivo: fuerza una actualización
    /// inmediata en vez de esperar al próximo ciclo semanal.
    /// 2 = ventana larga de 12 semanas en el mantenimiento adaptativo.
    /// 3 = los días registrados a medias no entran en la ingesta media.
    /// 4 = tendencia de peso por Theil–Sen (un pesaje atípico ya no la mueve).
    /// 5 = mezcla de las ventanas de 4 y 12 semanas por varianza inversa.
    static let engineVersion = 5
    private static let engineVersionKey = "goalEngineVersion"

    /// Aplica el objetivo si toca (nuevo ciclo semanal) y hay mantenimiento válido.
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
        // último `weekday` (incluido hoy si hoy es ese día). Un objetivo guardado
        // por debajo del BMR se repara aunque ya se haya actualizado esta semana.
        var cal = Calendar.current; cal.timeZone = .current
        let boundary = lastCycleStart(weekday: weekday, now: now, calendar: cal)
        let engineChanged = UserDefaults.standard.integer(forKey: engineVersionKey) < engineVersion
        let cycleIsDue = engineChanged || (profile.goalsUpdatedAt.map { $0 < boundary } ?? true)

        guard let r = AdaptiveGoal.current(
            weighIns: health.weighIns, waistSamples: health.waistSamples,
            kcalByDay: foodTotals.kcalByDay, healthTDEE: health.averageTDEE(),
            stepsByDay: health.stepsByDay, neckCm: profile.neckCm, heightCm: profile.heightCm,
            goalWeightKg: profile.goalWeightKg, goalDate: profile.goalDate, now: now
        ) else { return nil }
        let storedIsInvalid = profile.goalKcal.map { $0 < r.maintenance.bmr } ?? true
        guard cycleIsDue || storedIsInvalid else { return nil }

        let target = r.target
        profile.goalKcal = target.kcal
        profile.goalProteinG = target.proteinG
        profile.goalsUpdatedAt = now
        try? context.save()
        UserDefaults.standard.set(engineVersion, forKey: engineVersionKey)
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
