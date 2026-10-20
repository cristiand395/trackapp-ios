//
//  WaistTrend.swift
//  TrackApp-IOS
//
//  Tendencia de cintura (cm): proxy de grasa más fiable que la bioimpedancia.
//

import Foundation

/// Medición de cintura (cm) con su id de HealthKit (para poder borrarla).
struct WaistSample: Identifiable, Sendable, Equatable {
    let id: UUID
    let date: Date
    let cm: Double
}

struct WaistTrend {
    var currentCm: Double?
    var changeCm: Double?         // cambio total sobre el span, 1 decimal (display)
    var slopeCmPerDay: Double?    // pendiente sin redondear (para el motor de objetivo)
    var points: Int = 0
    var spanDays: Int = 0
}

enum WaistTrendMath {
    static let minPoints = 3
    static let minSpanDays = 7.0

    private static func round1(_ x: Double) -> Double { (x * 10).rounded() / 10 }

    static func compute(samples raw: [WaistSample]) -> WaistTrend {
        let entries = raw.sorted { $0.date < $1.date }
        var t = WaistTrend(currentCm: entries.last?.cm, points: entries.count)
        guard let first = entries.first, let last = entries.last, entries.count >= 2 else { return t }
        let span = last.date.timeIntervalSince(first.date) / 86_400
        t.spanDays = Int(span.rounded())
        guard entries.count >= minPoints, span >= minSpanDays else { return t }
        // Pendiente robusta (maxJump menor: la cinta mide con ±1 cm).
        let tf = entries.map { TrendFilter.Point(date: $0.date, value: $0.cm) }
        if let slope = TrendFilter.slopePerDay(tf, maxJump: 2.0) {
            t.slopeCmPerDay = slope
            t.changeCm = round1(slope * span)
        }
        return t
    }

    /// Tendencia en cm/semana para el motor de objetivo, solo con las medidas de la
    /// ventana larga del mantenimiento. Con todo el histórico (180 días) una bajada
    /// antigua tapaba una subida reciente y el motor no leía como grasa un volumen que sí lo era.
    // shortcut: con la ventana de 28 días la cintura sigue mirando 84 (se mide ~1 vez al mes); si se mide cada semana, que use la ventana del peso.
    static func enginePerWeek(samples: [WaistSample], now: Date = Date()) -> Double? {
        let start = now.addingTimeInterval(-Double(AdaptiveMaintenance.Window.long.days) * 86_400)
        return compute(samples: samples.filter { $0.date >= start && $0.date <= now })
            .slopeCmPerDay.map { $0 * 7 }
    }
}
