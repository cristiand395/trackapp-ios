//
//  WaistToHeight.swift
//  TrackApp-IOS
//
//  Ratio cintura/altura (WHtR): el mejor proxy casero de grasa visceral y el
//  marcador de riesgo más relevante para un fenotipo "skinny-fat" (peso e IMC
//  normales pueden ocultar grasa central). Umbral de alerta 0,5; objetivo 0,45.
//

import Foundation

enum WaistToHeight {
    static let cautionLine = 0.5    // "keep your waist under half your height"
    static let target = 0.45

    static func ratio(waistCm: Double?, heightCm: Double?) -> Double? {
        guard let w = waistCm, let h = heightCm, h > 0, w > 0 else { return nil }
        return w / h
    }

    enum Zone { case healthy, caution, high }

    static func zone(_ ratio: Double) -> Zone {
        if ratio < cautionLine { return .healthy }
        if ratio < 0.6 { return .caution }
        return .high
    }

    /// Cintura (cm) que correspondería al objetivo 0,45 para una altura dada.
    static func targetWaistCm(heightCm: Double) -> Double {
        (heightCm * target * 10).rounded() / 10
    }
}

/// Índice cintura/cadera (WHR): distingue el patrón androide (grasa en cintura)
/// del ginoide (cadera). En hombres, un WHR alto predice riesgo cardiometabólico
/// con más fuerza que en mujeres. Umbrales OMS para hombres.
enum WaistToHip {
    static let cautionLine = 0.90   // OMS: hombres ≥0,90 = riesgo aumentado
    static let highLine = 1.00

    static func ratio(waistCm: Double?, hipCm: Double?) -> Double? {
        guard let w = waistCm, let h = hipCm, h > 0, w > 0 else { return nil }
        return w / h
    }

    enum Zone { case healthy, caution, high }

    static func zone(_ ratio: Double) -> Zone {
        if ratio < cautionLine { return .healthy }
        if ratio < highLine { return .caution }
        return .high
    }
}
