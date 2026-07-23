//
//  Recommendations.swift
//  TrackApp-IOS
//
//  Recomendaciones: BMR/TDEE/objetivos (§6.4) — lógica pura portada 1:1 de la web.
//

import Foundation

enum RecompMode: String {
    case bulk, cut, recomp
}

struct Recommendations {
    var bmr: Int
    var tdee: Int
    var mode: RecompMode
    var energyDelta: Int          // balance diario (+/–/0)
    var recommendedKcal: Int
    var recommendedProteinG: Int
    var weeksNeeded: Int
    var daysToGoal: Int
    // Auxiliares (1 decimal)
    var fatToLoseKg: Double
    var leanToGainKg: Double
    var weightDeltaKg: Double
    var leanMassKg: Double
    var weightKg: Double
}

enum RecommendationsMath {
    static let kcalPerKg = 7700.0
    static let safeRatePerWeek = 0.005
    static let maxDeficit = 750.0
    static let minSurplus = 100.0
    static let maxSurplus = 500.0
    static let minKcal = 1400
    static let secondsPerDay = 86_400.0

    static func round1(_ x: Double) -> Double { (x * 10).rounded() / 10 }

    /// masa magra = peso × (1 − grasa/100).
    static func leanMass(weightKg: Double, fatPct: Double) -> Double {
        weightKg * (1 - fatPct / 100)
    }

    /// BMR Katch-McArdle.
    static func bmr(leanMassKg: Double) -> Int {
        Int((370 + 21.6 * leanMassKg).rounded())
    }

    /// Fecha óptima para alcanzar el peso objetivo desde el actual.
    static func optimalGoalDate(weightKg: Double, targetWeightKg: Double, now: Date) -> Date {
        let delta = targetWeightKg - weightKg
        let days: Int
        if delta > 0.5 {
            days = Int((delta / (weightKg * safeRatePerWeek) * 7).rounded(.up))
        } else if delta < -0.5 {
            let weeklyLossKg = maxDeficit * 7 / kcalPerKg
            days = Int((abs(delta) / weeklyLossKg * 7).rounded(.up))
        } else {
            days = 0
        }
        return Calendar.current.date(byAdding: .day, value: days, to: now) ?? now
    }

    static func calc(weightKg: Double, fatPct: Double, targetWeightKg: Double,
                     targetFatPct: Double, tdee: Int, goalDate: Date, now: Date) -> Recommendations {
        let lean = leanMass(weightKg: weightKg, fatPct: fatPct)
        let bmrVal = bmr(leanMassKg: lean)

        let daysToGoal = max(1, Int((goalDate.timeIntervalSince(now) / secondsPerDay).rounded()))
        let weeks = Double(daysToGoal) / 7
        let safeWeeklyRateKg = weightKg * safeRatePerWeek
        let delta = targetWeightKg - weightKg

        let mode: RecompMode
        let energyDelta: Int
        let weeksNeeded: Int

        if delta > 0.5 {
            mode = .bulk
            let weeklyGain = min(delta / weeks, safeWeeklyRateKg)
            energyDelta = Int(min(maxSurplus, max(minSurplus, (weeklyGain * kcalPerKg / 7).rounded())))
            weeksNeeded = Int((delta / weeklyGain).rounded())
        } else if delta < -0.5 {
            mode = .cut
            let rawDeficit = abs(delta) * kcalPerKg / Double(daysToGoal)
            let safeDeficit = min(rawDeficit, maxDeficit)
            energyDelta = -Int(safeDeficit.rounded())
            weeksNeeded = Int((abs(delta) / (safeDeficit * 7 / kcalPerKg)).rounded())
        } else {
            mode = .recomp
            energyDelta = 0
            weeksNeeded = 0
        }

        let recommendedKcal = max(minKcal, tdee + energyDelta)
        // 2,0 g/kg de peso corporal (banda con evidencia 1,6–2,2 g/kg; Morton 2018).
        let recommendedProteinG = Int((weightKg * 2.0).rounded())

        let fatNowKg = weightKg * fatPct / 100
        let fatTargetKg = targetWeightKg * targetFatPct / 100
        let leanTargetKg = targetWeightKg * (1 - targetFatPct / 100)

        return Recommendations(
            bmr: bmrVal,
            tdee: tdee,
            mode: mode,
            energyDelta: energyDelta,
            recommendedKcal: recommendedKcal,
            recommendedProteinG: recommendedProteinG,
            weeksNeeded: weeksNeeded,
            daysToGoal: daysToGoal,
            fatToLoseKg: round1(max(0, fatNowKg - fatTargetKg)),
            leanToGainKg: round1(max(0, leanTargetKg - lean)),
            weightDeltaKg: round1(delta),
            leanMassKg: round1(lean),
            weightKg: round1(weightKg)
        )
    }
}
