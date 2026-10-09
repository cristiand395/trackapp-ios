//
//  CompositionHistory.swift
//  TrackApp-IOS
//
//  Composición a largo plazo: cuánto peso, masa magra y grasa has ganado o
//  perdido en los últimos 3, 6 y 12 meses. La báscula estima la grasa por
//  bioimpedancia (±1-2 puntos según hidratación): un mes no basta para separar
//  músculo de grasa, varios meses de pesajes sí dan una tendencia útil.
//
//  Cada periodo usa la pendiente robusta de TrendFilter sobre todos sus pesajes
//  con % de grasa (no la resta primer-último pesaje, que depende de dos días).
//

import Foundation

struct CompositionPeriod: Equatable {
    var months: Int
    var points: Int
    /// nil si no hay pesajes suficientes o no cubren el periodo.
    var weightChangeKg: Double?
    var leanChangeKg: Double?
    var fatChangeKg: Double?

    var hasData: Bool { weightChangeKg != nil }
}

enum CompositionHistoryMath {
    static let periodsMonths = [3, 6, 12]
    static let minPoints = 6
    /// Los pesajes tienen que cubrir al menos este tanto del periodo.
    static let minCoverage = 0.6

    static func compute(weighIns: [WeighIn], now: Date = Date()) -> [CompositionPeriod] {
        var cal = Calendar.current; cal.timeZone = .current
        return periodsMonths.map { months in
            var period = CompositionPeriod(months: months, points: 0)
            guard let start = cal.date(byAdding: .month, value: -months, to: now) else { return period }
            let periodDays = now.timeIntervalSince(start) / 86_400
            let pts = weighIns
                .filter { $0.date >= start && $0.date <= now && $0.bodyFatPct != nil }
                .sorted { $0.date < $1.date }
            period.points = pts.count
            guard pts.count >= minPoints, let first = pts.first, let last = pts.last,
                  last.date.timeIntervalSince(first.date) / 86_400 >= periodDays * minCoverage
            else { return period }

            func change(_ value: (WeighIn) -> Double) -> Double? {
                TrendFilter.slopePerDay(pts.map { TrendFilter.Point(date: $0.date, value: value($0)) })
                    .map { round1($0 * periodDays) }
            }
            period.weightChangeKg = change { $0.weightKg }
            period.fatChangeKg = change { $0.weightKg * $0.bodyFatPct! / 100 }
            period.leanChangeKg = change { $0.weightKg * (1 - $0.bodyFatPct! / 100) }
            return period
        }
    }

    private static func round1(_ x: Double) -> Double { (x * 10).rounded() / 10 }
}
