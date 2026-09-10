//
//  MaintenanceResolver.swift
//  TrackApp-IOS
//
//  Selecciona una única fuente de mantenimiento y aplica invariantes fisiológicas.
//  El adaptativo solo llega aquí cuando su ventana está completa; si contradice el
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
}

enum MaintenanceResolver {
    static func resolve(weightKg: Double, fatPct: Double,
                        kcalByDay: [String: Int], weighIns: [WeighIn],
                        healthTDEE: Int?, now: Date = Date()) -> MaintenanceResolution? {
        let lean = RecommendationsMath.leanMass(weightKg: weightKg, fatPct: fatPct)
        let bmr = RecommendationsMath.bmr(leanMassKg: lean)

        if let adaptive = AdaptiveMaintenance.estimate(
            kcalByDay: kcalByDay, weighIns: weighIns, now: now
        ), adaptive.maintenanceKcal >= bmr {
            return MaintenanceResolution(kcal: adaptive.maintenanceKcal, bmr: bmr,
                                         source: .adaptive, adaptive: adaptive)
        }

        // Un TDEE inferior al BMR no se publica como dato válido. Salud es una
        // estimación, pero al menos debe contener todo el gasto de reposo.
        if let healthTDEE, healthTDEE >= bmr {
            return MaintenanceResolution(kcal: healthTDEE, bmr: bmr,
                                         source: .healthKit, adaptive: nil)
        }
        return nil
    }
}
