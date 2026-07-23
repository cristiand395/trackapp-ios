//
//  BloodPressure.swift
//  TrackApp-IOS
//
//  Tensión arterial (sistólica/diastólica) con clasificación por categorías (guía
//  europea ESC/ESH). Marcador cardiometabólico de alto valor y bajo coste, que ni
//  el peso ni la BIA detectan. NO es diagnóstico: una lectura alta aislada no es
//  hipertensión; el diagnóstico lo hace un médico con varias tomas.
//

import Foundation

struct BloodPressureReading: Identifiable, Equatable {
    let id: UUID
    let date: Date
    let systolic: Int   // mmHg
    let diastolic: Int  // mmHg
}

enum BloodPressure {
    enum Category { case optimal, normal, highNormal, hypertension }

    /// Clasifica por el valor de MAYOR riesgo entre sistólica y diastólica.
    static func category(systolic sys: Int, diastolic dia: Int) -> Category {
        if sys >= 140 || dia >= 90 { return .hypertension }
        if sys >= 130 || dia >= 85 { return .highNormal }
        if sys >= 120 || dia >= 80 { return .normal }
        return .optimal
    }

    static func label(_ c: Category) -> String {
        switch c {
        case .optimal: "óptima"
        case .normal: "normal"
        case .highNormal: "normal-alta"
        case .hypertension: "elevada"
        }
    }
}
