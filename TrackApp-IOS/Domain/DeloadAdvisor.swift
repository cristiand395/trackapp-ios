//
//  DeloadAdvisor.swift
//  TrackApp-IOS
//
//  Cuándo proponer una semana de descarga, sin programa: cada N semanas desde la
//  última (si elegiste un periodo), o antes si el rendimiento cae (el mejor 1RM
//  estimado de la mayoría de ejercicios baja en las 2 últimas semanas frente a las
//  2 anteriores) y la recuperación lo confirma (HRV de la última semana un 10 %
//  por debajo de tu media de las 4 anteriores). Solo es una propuesta: nunca
//  más de una cada 3 semanas y no vuelve la semana en que la descartas. Puro.
//

import Foundation

enum DeloadAdvisor {
    struct Point { var date: Date; var value: Double }

    struct Advice: Equatable {
        var reasons: [String]
        var text: String { reasons.joined(separator: " ") }
    }

    static func isDeloadWeek(_ now: Date, deloadWeekStart: Date?, calendar: Calendar = .isoWeek) -> Bool {
        guard let start = deloadWeekStart else { return false }
        return calendar.isDate(now, equalTo: start, toGranularity: .weekOfYear)
    }

    /// `e1rm`: puntos (fecha, 1RM estimado) por ejercicio. `hrv`: HRV diaria en ms.
    static func advice(now: Date, everyWeeks: Int?, lastDeloadStart: Date?, firstWorkout: Date?,
                       dismissedWeek: Date?, e1rm: [[Point]], hrv: [Point],
                       calendar: Calendar = .isoWeek) -> Advice? {
        if isDeloadWeek(now, deloadWeekStart: lastDeloadStart, calendar: calendar) { return nil }
        if let d = dismissedWeek, calendar.isDate(now, equalTo: d, toGranularity: .weekOfYear) { return nil }
        let day = 86_400.0
        if let last = lastDeloadStart, now.timeIntervalSince(last) < 21 * day { return nil }

        var reasons: [String] = []
        let since = lastDeloadStart ?? firstWorkout
        if let every = everyWeeks, let since {
            let weeks = Int(now.timeIntervalSince(since) / (7 * day))
            if weeks >= every { reasons.append("Llevas \(weeks) semanas entrenando sin descarga (tu periodo es de \(every)).") }
        }

        let falling = performanceFalling(now: now, e1rm: e1rm)
        let tired = hrvLow(now: now, hrv: hrv)
        if let falling, tired != false {
            reasons.append("Tu 1RM estimado ha bajado en \(falling.down) de \(falling.total) ejercicios en las 2 últimas semanas.")
            if tired == true { reasons.append("Y tu HRV de esta semana está más de un 10 % por debajo de tu media.") }
        }
        return reasons.isEmpty ? nil : Advice(reasons: reasons)
    }

    /// Ejercicios con datos en las dos quincenas cuyo mejor 1RM bajó más de un 2 %.
    /// nil si no baja en la mayoría (o hay menos de 2 para comparar).
    static func performanceFalling(now: Date, e1rm: [[Point]]) -> (down: Int, total: Int)? {
        let day = 86_400.0
        let recentStart = now.addingTimeInterval(-14 * day)
        let priorStart = now.addingTimeInterval(-28 * day)
        var total = 0, down = 0
        for series in e1rm {
            let recent = series.filter { $0.date >= recentStart && $0.date <= now }.map(\.value).max()
            let prior = series.filter { $0.date >= priorStart && $0.date < recentStart }.map(\.value).max()
            guard let recent, let prior, prior > 0 else { continue }
            total += 1
            if recent < prior * 0.98 { down += 1 }
        }
        return total >= 2 && down * 2 > total ? (down, total) : nil
    }

    /// true = HRV baja, false = normal, nil = sin datos suficientes.
    static func hrvLow(now: Date, hrv: [Point]) -> Bool? {
        let day = 86_400.0
        let week = hrv.filter { $0.date > now.addingTimeInterval(-7 * day) && $0.date <= now }.map(\.value)
        let base = hrv.filter { $0.date > now.addingTimeInterval(-35 * day) && $0.date <= now.addingTimeInterval(-7 * day) }.map(\.value)
        guard week.count >= 4, base.count >= 10 else { return nil }
        let w = week.reduce(0, +) / Double(week.count)
        let b = base.reduce(0, +) / Double(base.count)
        return w < b * 0.9
    }
}
