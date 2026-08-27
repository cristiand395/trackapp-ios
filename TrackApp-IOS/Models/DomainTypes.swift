//
//  DomainTypes.swift
//  TrackApp-IOS
//
//  Tipos de dominio ligeros que consume la UI (agregados de salud, estados de
//  balance y tendencia). La lógica pura (§6) que los rellena llegará en fases
//  posteriores; aquí definimos las formas y los enums de estado.
//

import Foundation

/// Espejo del agregado diario de HealthKit (§5.3).
struct DayMetrics: Identifiable, Hashable {
    var date: String            // YYYY-MM-DD local
    var steps: Int?
    var activeKcal: Int?
    var restingKcal: Int?
    var restingHR: Int?         // pulso en reposo (BPM)
    var hrvMs: Double?          // variabilidad de FC (SDNN, ms)
    var sleepMinutes: Int?
    var sleepSegments: Int?   // tramos en que se partió la noche
    var weightKg: Double?
    var bodyFatPct: Double?

    var id: String { date }
}

// MARK: - Balance semanal (§6.3)

enum BalanceStatus: String {
    case insufficient, over, under, onTrack
}

struct DayBalance: Identifiable, Hashable {
    var weekdayIndex: Int       // 0 = domingo
    var net: Int?               // nil = día sin registrar
    var id: Int { weekdayIndex }
}

struct WeekBalance {
    var status: BalanceStatus = .insufficient
    var net: Int?
    var weekdayNet: Int?
    var weekendNet: Int?
    var loggedDays: Int = 0
    var totalDays: Int = 7
    var days: [DayBalance] = []

    /// Iniciales de día en español (índice = weekday, 0 = domingo).
    static let weekdayInitials = ["D", "L", "M", "X", "J", "V", "S"]
}

// MARK: - Tendencia de peso/composición (§6.5)

enum TrendStatus: String {
    case insufficient, noFat, recomp, fatGain, muscleLoss, fatLoss, leanGain, stalled
}

struct CompositionTrend {
    var status: TrendStatus = .insufficient
    var points: Int = 0
    var spanDays: Int = 0
    var weightChangeKg: Double?
    var fatMassChangeKg: Double?
    var leanMassChangeKg: Double?
}

// MARK: - Objetivo del día ajustado (§6.2)

struct TodayEnergy {
    var eatenKcal: Int = 0
    var baseGoalKcal: Int?
    var activityBonus: Int = 0
    var activeKcalToday: Int?
    var avgActiveKcal: Int?

    var adjustedGoalKcal: Int? {
        guard let baseGoalKcal else { return nil }
        return baseGoalKcal + activityBonus
    }

    var remaining: Int? {
        guard let goal = adjustedGoalKcal else { return nil }
        return goal - eatenKcal
    }
}

// MARK: - Macros del día (§9.5)

struct MacroProgress {
    var eaten: Int = 0
    var goal: Int?
}

struct TodayMacros {
    var protein = MacroProgress()
    var carbs = MacroProgress()
    var fat = MacroProgress()
    var fiber = MacroProgress()
}
