//
//  NutritionTargets.swift
//  TrackApp-IOS
//
//  Objetivos nutricionales no energéticos. La fibra escala con la ingesta
//  (14 g por cada 1000 kcal, guía dietética), con un suelo de 30 g: en un perfil
//  con resistencia a la insulina y grasa central, la fibra es palanca directa
//  (carga glucémica, grasa visceral, microbiota) — y de paso, menos brotes.
//

import Foundation

enum NutritionTargets {
    static let minFiberG = 30
    static let maxFiberG = 45

    /// Objetivo de fibra para una ingesta dada: 14 g/1000 kcal, acotado 30-45 g.
    static func fiber(forKcal kcal: Int) -> Int {
        let scaled = Int((Double(kcal) / 1000 * 14).rounded())
        return min(maxFiberG, max(minFiberG, scaled))
    }
}
