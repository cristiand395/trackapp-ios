//
//  MaintenanceResolver.swift
//  TrackApp-IOS
//
//  Selecciona una única fuente de mantenimiento y aplica invariantes fisiológicas.
//  El adaptativo (ventana de 4 semanas o, si no, de 12) solo llega aquí cuando su ventana está completa; si contradice el
//  BMR estimado, se descarta y se usa Salud como respaldo.
//

import Foundation

enum MaintenanceSource: String {
    case adaptive
    case healthKit

    var label: String {
        switch self {
        case .adaptive: "ingesta y tendencia de peso"
        case .healthKit: "energía en reposo y activa de Salud"
        }
    }
}

struct MaintenanceResolution {
    var kcal: Int
    var bmr: Int
    var source: MaintenanceSource
    var adaptive: AdaptiveMaintenance.Result?
    /// El adaptativo salió por debajo del gasto plausible para alguien que anda y
    /// entrena, y se ha subido al suelo. Suele delatar sub-registro de comida.
    var raisedToFloor: Bool = false
    /// Suelo aplicado (BMR × PAL mínimo).
    var floorKcal: Int = 0
    /// Corrección por cambio reciente de pasos, ya incluida en `kcal`.
    var stepShift: StepShift.Result? = nil
}

enum MaintenanceResolver {
    /// Nadie gasta lo que gasta en reposo absoluto. Por debajo de este múltiplo del
    /// BMR, una estimación de mantenimiento delata sub-registro de comida o ruido
    /// de báscula, no un metabolismo lento: el PAL «sedentario» de FAO/OMS empieza
    /// en 1,4, así que 1,3 deja margen y sigue descartando lo imposible.
    static let minPAL = 1.3
    /// Ventana del TDEE de Salud (`HealthMetricsStore.averageTDEE`).
    static let healthWindowDays = 28

    static func resolve(weightKg: Double, fatPct: Double,
                        kcalByDay: [String: Int], weighIns: [WeighIn],
                        healthTDEE: Int?, waistCmPerWeek: Double? = nil,
                        stepsByDay: [String: Int] = [:],
                        now: Date = Date()) -> MaintenanceResolution? {
        let lean = RecommendationsMath.leanMass(weightKg: weightKg, fatPct: fatPct)
        let bmr = RecommendationsMath.bmr(leanMassKg: lean)
        let floor = Int((Double(bmr) * minPAL).rounded())

        let estimates = AdaptiveMaintenance.candidates(
            kcalByDay: kcalByDay, weighIns: weighIns,
            waistCmPerWeek: waistCmPerWeek, now: now
        ).filter { $0.maintenanceKcal >= bmr }
        if let blended = AdaptiveMaintenance.blend(estimates) {
            let adaptive = blended.result, weights = blended.weights
            // Entre el BMR y el suelo la inferencia no se tira, se acota: descartarla
            // devolvería al TDEE de sensores, que suele estar igual de bajo.
            // Cada ventana compara los pasos recientes con los suyos; la corrección
            // se mezcla con los mismos pesos que el mantenimiento.
            let shifts = estimates.map {
                StepShift.adjustment(stepsByDay: stepsByDay, windowStart: $0.windowStart,
                                     weightKg: weightKg, now: now)
            }
            let shiftKcal = Int(zip(shifts, weights).reduce(0) { $0 + Double($1.0?.kcal ?? 0) * $1.1 }.rounded())
            let shift = zip(shifts, weights).filter { $0.0 != nil }.max { $0.1 < $1.1 }
                .flatMap { shiftKcal == 0 ? nil : StepShift.Result(recentAvgSteps: $0.0!.recentAvgSteps,
                                                                   baselineAvgSteps: $0.0!.baselineAvgSteps,
                                                                   kcal: shiftKcal) }
            let shifted = adaptive.maintenanceKcal + (shift?.kcal ?? 0)
            return MaintenanceResolution(kcal: max(shifted, floor), bmr: bmr,
                                         source: .adaptive, adaptive: adaptive,
                                         raisedToFloor: shifted < floor, floorKcal: floor,
                                         stepShift: shift)
        }

        // Un TDEE inferior al BMR no se publica como dato válido. Salud es una
        // estimación, pero al menos debe contener todo el gasto de reposo. El suelo
        // es fisiológico, así que se aplica venga el dato de donde venga: Salud
        // también subestima el reposo cuando le faltan datos del dispositivo.
        if let healthTDEE, healthTDEE >= bmr {
            var cal = Calendar.current; cal.timeZone = .current
            let start = cal.date(byAdding: .day, value: -healthWindowDays,
                                 to: cal.startOfDay(for: now)) ?? now
            let shift = StepShift.adjustment(stepsByDay: stepsByDay, windowStart: start,
                                             weightKg: weightKg, now: now)
            let shifted = healthTDEE + (shift?.kcal ?? 0)
            return MaintenanceResolution(kcal: max(shifted, floor), bmr: bmr,
                                         source: .healthKit, adaptive: nil,
                                         raisedToFloor: shifted < floor, floorKcal: floor,
                                         stepShift: shift)
        }
        return nil
    }
}
