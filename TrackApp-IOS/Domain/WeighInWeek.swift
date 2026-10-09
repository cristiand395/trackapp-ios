//
//  WeighInWeek.swift
//  TrackApp-IOS
//
//  Constancia de pesaje de la última semana: cuántos días hubo pesaje, si hoy
//  ya lo hay, y la media de 7 días frente a la semana anterior. La media es lo
//  que importa: un pesaje suelto oscila ~0,75 kg por agua y contenido intestinal.
//

import Foundation

struct WeighInWeek: Equatable {
    /// Para cada uno de los últimos 7 días (el más antiguo primero, hoy al final).
    var weighedDays: [Bool]
    var averageKg: Double?
    var previousAverageKg: Double?

    var daysWeighed: Int { weighedDays.filter { $0 }.count }
    var weighedToday: Bool { weighedDays.last ?? false }
    /// Cambio de la media semanal; solo con al menos 3 días pesados en cada semana.
    var changeKg: Double? {
        guard let a = averageKg, let p = previousAverageKg else { return nil }
        return a - p
    }
}

enum WeighInWeekMath {
    static let minDaysForAverage = 3

    static func compute(weighIns: [WeighIn], now: Date = Date()) -> WeighInWeek {
        var cal = Calendar.current; cal.timeZone = .current
        let today = cal.startOfDay(for: now)

        // Primer pesaje de cada día (el de la mañana, en ayunas). Un segundo
        // pesaje del mismo día no cuenta doble ni sustituye al de referencia.
        var byDay: [Date: WeighIn] = [:]
        for w in weighIns where w.date <= now {
            let day = cal.startOfDay(for: w.date)
            if let existing = byDay[day], existing.date <= w.date { continue }
            byDay[day] = w
        }

        func days(_ range: ClosedRange<Int>) -> [Date] {
            range.compactMap { cal.date(byAdding: .day, value: -$0, to: today) }
        }
        func average(_ ds: [Date]) -> Double? {
            let values = ds.compactMap { byDay[$0]?.weightKg }
            guard values.count >= minDaysForAverage else { return nil }
            return values.reduce(0, +) / Double(values.count)
        }

        let thisWeek = days(0...6)
        return WeighInWeek(
            weighedDays: thisWeek.reversed().map { byDay[$0] != nil },
            averageKg: average(thisWeek),
            previousAverageKg: average(days(7...13)))
    }
}
