//
//  RecoveryInsight.swift
//  TrackApp-IOS
//
//  Recuperación autonómica desde el pulso en reposo (RHR) y la variabilidad de la
//  frecuencia cardíaca (HRV/SDNN). Se leen como TENDENCIA: el valor reciente frente
//  a tu línea base personal. RHR al alza o HRV a la baja = fatiga/estrés/poca
//  recuperación — un guardarraíl al pasar de déficit a construir músculo. Lógica pura.
//

import Foundation

struct RecoveryMetric: Equatable {
    var latest: Double?
    var baseline: Double?   // media de los días previos (línea base personal)
    var days: Int

    /// Desviación relativa del valor reciente respecto a la base (+/-).
    var deltaPct: Double? {
        guard let l = latest, let b = baseline, b > 0 else { return nil }
        return (l - b) / b * 100
    }
}

struct RecoveryInsight: Equatable {
    var restingHR: RecoveryMetric   // BPM  (más BAJO = mejor)
    var hrv: RecoveryMetric         // ms   (más ALTO = mejor)

    enum Status { case good, caution, strain, unknown }

    /// Estado combinado: RHR elevado o HRV deprimido frente a la base → alerta.
    var status: Status {
        let hrUp = (restingHR.deltaPct ?? 0) > RecoveryAnalytics.hrElevatedPct && restingHR.baseline != nil
        let hrvDown = (hrv.deltaPct ?? 0) < -RecoveryAnalytics.hrvDepressedPct && hrv.baseline != nil
        let haveData = restingHR.latest != nil || hrv.latest != nil
        guard haveData else { return .unknown }
        if hrUp && hrvDown { return .strain }
        if hrUp || hrvDown { return .caution }
        return .good
    }
}

enum RecoveryAnalytics {
    static let hrElevatedPct = 5.0    // RHR > +5% sobre la base = señal de fatiga
    static let hrvDepressedPct = 10.0 // HRV < -10% bajo la base = estrés/poca recuperación
    static let minBaselineDays = 3

    static func compute(restingHR: [(date: Date, value: Double)],
                        hrv: [(date: Date, value: Double)]) -> RecoveryInsight {
        RecoveryInsight(restingHR: metric(from: restingHR), hrv: metric(from: hrv))
    }

    /// latest = día más reciente con dato; baseline = media del resto de la ventana.
    private static func metric(from series: [(date: Date, value: Double)]) -> RecoveryMetric {
        let sorted = series.sorted { $0.date > $1.date } // más reciente primero
        guard let latest = sorted.first?.value else {
            return RecoveryMetric(latest: nil, baseline: nil, days: 0)
        }
        let rest = sorted.dropFirst().map { $0.value }
        let baseline: Double? = rest.count >= minBaselineDays
            ? (rest.reduce(0, +) / Double(rest.count) * 10).rounded() / 10
            : nil
        return RecoveryMetric(latest: (latest * 10).rounded() / 10, baseline: baseline, days: sorted.count)
    }
}
