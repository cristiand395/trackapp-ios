//
//  Recommendations.swift
//  TrackApp-IOS
//
//  Piezas compartidas de composición corporal (masa magra, BMR). La calculadora
//  heredada de §6.4 (calc/optimalGoalDate con 0,5 %/sem, superávit 100-500 y
//  déficit 750) se retiró: contradecía al motor real (AdaptiveGoal: 0,3 %/sem,
//  tope +15 % del mantenimiento) y enseñaba números incompatibles en Ajustes.
//

import Foundation

enum RecompMode: String {
    case bulk, cut, recomp
}

enum RecommendationsMath {
    /// masa magra = peso × (1 − grasa/100).
    static func leanMass(weightKg: Double, fatPct: Double) -> Double {
        weightKg * (1 - fatPct / 100)
    }

    /// BMR Katch-McArdle.
    static func bmr(leanMassKg: Double) -> Int {
        Int((370 + 21.6 * leanMassKg).rounded())
    }
}
