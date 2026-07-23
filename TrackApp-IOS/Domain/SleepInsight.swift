//
//  SleepInsight.swift
//  TrackApp-IOS
//
//  Análisis de sueño como factor de composición corporal. El sueño corto sube la
//  grasa visceral (~9-11% en ensayos controlados) y empeora la señalización de
//  insulina en el músculo — palanca directa para un perfil skinny-fat. Lógica pura.
//

import Foundation

struct SleepInsight: Equatable {
    var lastNightMin: Int?
    var avgMin: Int?          // media de las noches registradas en la ventana
    var nightsTracked: Int
    var shortNights: Int      // noches por debajo del objetivo (7 h)
    var variabilityMin: Int?  // desviación típica de la duración (regularidad)
    var zone: Zone

    enum Zone { case good, low, poor, unknown }
}

enum SleepAnalytics {
    static let targetMin = 420   // 7 h — mínimo recomendado
    static let goodMin = 450     // 7,5 h
    static let idealMin = 480    // 8 h

    /// - nights: minutos dormidos de cada noche registrada en la ventana.
    /// - lastNight: minutos de anoche (hoy), si hay dato.
    static func compute(nights: [Int], lastNight: Int?) -> SleepInsight {
        let valid = nights.filter { $0 > 0 }
        guard !valid.isEmpty else {
            return SleepInsight(lastNightMin: lastNight, avgMin: nil, nightsTracked: 0,
                                shortNights: 0, variabilityMin: nil, zone: .unknown)
        }
        let avg = Double(valid.reduce(0, +)) / Double(valid.count)
        let short = valid.filter { $0 < targetMin }.count
        let variability: Int? = valid.count >= 3 ? Int(stdDev(valid).rounded()) : nil

        let zone: SleepInsight.Zone
        if avg >= Double(goodMin) { zone = .good }
        else if avg >= 390 { zone = .low }   // 6,5-7,5 h
        else { zone = .poor }                 // < 6,5 h

        return SleepInsight(
            lastNightMin: lastNight,
            avgMin: Int(avg.rounded()),
            nightsTracked: valid.count,
            shortNights: short,
            variabilityMin: variability,
            zone: zone
        )
    }

    private static func stdDev(_ xs: [Int]) -> Double {
        let n = Double(xs.count)
        let mean = Double(xs.reduce(0, +)) / n
        let variance = xs.reduce(0.0) { $0 + pow(Double($1) - mean, 2) } / n
        return variance.squareRoot()
    }
}
