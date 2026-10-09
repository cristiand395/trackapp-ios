import Foundation

@main
struct BodyTrendRegression {
    static func main() {
        var calendar = Calendar.current
        calendar.timeZone = .current
        let now = calendar.date(from: DateComponents(year: 2026, month: 10, day: 9, hour: 20))!
        func at(daysAgo: Int, hour: Int = 7) -> Date {
            let day = calendar.date(byAdding: .day, value: -daysAgo, to: calendar.startOfDay(for: now))!
            return calendar.date(bySettingHour: hour, minute: 15, second: 0, of: day)!
        }
        var checks = 0
        func require(_ condition: @autoclosure () -> Bool, _ message: String) {
            checks += 1
            guard condition() else {
                fputs("FAIL: \(message)\n", stderr)
                exit(1)
            }
        }

        // Pesajes de la semana: 4 días distintos (uno con dos pesajes), hoy incluido.
        let week = WeighInWeekMath.compute(weighIns: [
            WeighIn(date: at(daysAgo: 0), weightKg: 66.0),
            WeighIn(date: at(daysAgo: 0, hour: 19), weightKg: 67.2),   // por la tarde: no cuenta
            WeighIn(date: at(daysAgo: 2), weightKg: 65.8),
            WeighIn(date: at(daysAgo: 4), weightKg: 65.6),
            WeighIn(date: at(daysAgo: 6), weightKg: 65.6),
            WeighIn(date: at(daysAgo: 8), weightKg: 65.2),
            WeighIn(date: at(daysAgo: 10), weightKg: 65.4),
            WeighIn(date: at(daysAgo: 12), weightKg: 65.3),
        ], now: now)
        require(week.daysWeighed == 4, "deben contarse 4 días con pesaje, no \(week.daysWeighed)")
        require(week.weighedToday, "hoy hay pesaje")
        require(week.weighedDays == [true, false, true, false, true, false, true],
                "orden de días: el más antiguo primero, hoy al final")
        require(abs((week.averageKg ?? 0) - 65.75) < 0.001,
                "la media usa el pesaje de la mañana: 65,75, no \(week.averageKg ?? 0)")
        require(abs((week.changeKg ?? 0) - 0.45) < 0.001, "cambio semanal 65,75 − 65,30 = +0,45")

        let sparse = WeighInWeekMath.compute(weighIns: [WeighIn(date: at(daysAgo: 3), weightKg: 65)], now: now)
        require(sparse.averageKg == nil && !sparse.weighedToday,
                "un solo pesaje no es una media y hoy no hay pesaje")

        // Composición: +0,25 kg magra/mes y −0,1 kg grasa/mes durante un año.
        var yearly: [WeighIn] = []
        for daysAgo in stride(from: 360, through: 0, by: -9) {
            let monthsElapsed = Double(360 - daysAgo) / 30.4
            let lean = 53.0 + 0.25 * monthsElapsed
            let fat = 12.0 - 0.10 * monthsElapsed
            let weight = lean + fat
            yearly.append(WeighIn(date: at(daysAgo: daysAgo), weightKg: weight, bodyFatPct: fat / weight * 100))
        }
        let periods = CompositionHistoryMath.compute(weighIns: yearly, now: now)
        require(periods.map(\.months) == [3, 6, 12], "periodos 3, 6 y 12 meses")
        if let year = periods.last {
            require(abs((year.leanChangeKg ?? 0) - 3.0) <= 0.1, "12 meses: ~+3,0 kg de magra, no \(year.leanChangeKg ?? 0)")
            require(abs((year.fatChangeKg ?? 0) + 1.2) <= 0.1, "12 meses: ~−1,2 kg de grasa, no \(year.fatChangeKg ?? 0)")
        }
        if let quarter = periods.first {
            require(abs((quarter.leanChangeKg ?? 0) - 0.75) <= 0.1, "3 meses: ~+0,75 kg de magra")
        }

        // Un periodo sin pesajes que lo cubran no inventa cambios.
        let recentOnly = yearly.filter { $0.date >= at(daysAgo: 40) }
        let partial = CompositionHistoryMath.compute(weighIns: recentOnly, now: now)
        require(partial[1].hasData == false && partial[2].hasData == false,
                "40 días de pesajes no cubren 6 ni 12 meses")

        print("BodyTrendRegression: \(checks) comprobaciones superadas")
    }
}
