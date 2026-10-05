//
//  AdaptiveMaintenance.swift
//  TrackApp-IOS
//
//  Mantenimiento adaptativo: estima tu gasto real reconciliando la ingesta media
//  con el cambio de peso (más fiable que el TDEE de sensores/fórmula).
//    mantenimiento = mediaIngesta − (kg/día × 7700)
//

import Foundation

enum AdaptiveMaintenance {
    /// Ventana de días COMPLETOS. El día actual no entra: antes de cenar siempre
    /// parecería una ingesta anormalmente baja y movería el objetivo durante el día.
    static let windowDays = 28
    static let minLoggedDays = 18
    static let minWeighIns = 7
    static let minSpanDays = 20.0
    static let minCompleteness = 0.80
    static let kcalPerKg = 7700.0
    /// Caída de cintura a partir de la cual una subida de peso deja de leerse
    /// como grasa. Por debajo de esto es ruido de cinta métrica.
    static let waistFallCmPerWeek = -0.05

    struct Coverage {
        var loggedDays: Int
        var effectiveDays: Int
        var completeness: Double
    }

    struct Result {
        var maintenanceKcal: Int
        var avgIntakeKcal: Int
        var weeklyWeightChangeKg: Double   // redondeado a 1 decimal (SOLO display)
        var weeklyRateRawKg: Double        // sin redondear (para el motor de objetivo)
        var loggedDays: Int
        /// Fracción de días con comida registrada dentro de la ventana efectiva;
        /// el resultado solo se publica cuando supera `minCompleteness`.
        var completeness: Double
        /// El peso subía mientras la cintura bajaba, así que esa subida no se ha
        /// contado como superávit: no era grasa.
        var nonFatGainIgnored: Bool = false
        /// Primer día de la ventana efectiva (el primero con comida registrada).
        /// El mantenimiento refleja el gasto medio desde aquí hasta ayer.
        var windowStart: Date
    }

    /// Cuenta de días con comida registrada en la ventana (para mostrar progreso).
    static func loggedDays(kcalByDay: [String: Int], now: Date = Date(),
                           windowDays: Int = windowDays) -> Int {
        coverage(kcalByDay: kcalByDay, now: now, windowDays: windowDays).loggedDays
    }

    /// Cobertura de la ingesta en días cerrados, desde el primer registro que cae
    /// dentro de la ventana. Un día sin entrada no se interpreta como ayuno: es dato
    /// desconocido, por lo que reduce la confianza del estimador.
    static func coverage(kcalByDay: [String: Int], now: Date = Date(),
                         windowDays: Int = windowDays) -> Coverage {
        var cal = Calendar.current; cal.timeZone = .current
        let today = cal.startOfDay(for: now)
        guard let lastCompleteDay = cal.date(byAdding: .day, value: -1, to: today),
              let start = cal.date(byAdding: .day, value: -(windowDays - 1), to: lastCompleteDay)
        else { return Coverage(loggedDays: 0, effectiveDays: 0, completeness: 0) }
        let df = DateFormatter()
        df.calendar = cal; df.timeZone = .current
        df.locale = Locale(identifier: "en_US_POSIX"); df.dateFormat = "yyyy-MM-dd"
        let dates = kcalByDay.compactMap { key, kcal -> Date? in
            guard kcal > 0, let date = df.date(from: key), date >= start, date < today else { return nil }
            return date
        }
        guard let first = dates.min() else {
            return Coverage(loggedDays: 0, effectiveDays: windowDays, completeness: 0)
        }
        let effectiveDays = (cal.dateComponents([.day], from: first, to: lastCompleteDay).day ?? 0) + 1
        return Coverage(loggedDays: dates.count,
                        effectiveDays: max(1, effectiveDays),
                        completeness: min(1, Double(dates.count) / Double(max(1, effectiveDays))))
    }

    /// nil si no hay suficientes datos (se usará el TDEE de sensores como respaldo).
    /// - waistCmPerWeek: tendencia de cintura. Si el peso sube mientras la cintura
    ///   baja, esa subida no es grasa (agua por creatina, glucógeno, masa magra) y
    ///   restarla del mantenimiento devolvería un gasto artificialmente bajo.
    static func estimate(kcalByDay: [String: Int], weighIns: [WeighIn],
                         waistCmPerWeek: Double? = nil,
                         now: Date = Date(), windowDays: Int = windowDays) -> Result? {
        var cal = Calendar.current
        cal.timeZone = .current
        let today = cal.startOfDay(for: now)
        guard let lastCompleteDay = cal.date(byAdding: .day, value: -1, to: today),
              let windowStart = cal.date(byAdding: .day, value: -(windowDays - 1), to: lastCompleteDay)
        else { return nil }

        let df = DateFormatter()
        df.calendar = cal; df.timeZone = .current
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"

        // Ingesta: días con comida dentro de la ventana (y fecha del primero).
        var intakes: [Int] = []
        var firstLoggedDay: Date?
        for (key, kcal) in kcalByDay {
            guard kcal > 0, let d = df.date(from: key), d >= windowStart, d < today else { continue }
            intakes.append(kcal)
            if firstLoggedDay == nil || d < firstLoggedDay! { firstLoggedDay = d }
        }
        guard intakes.count >= minLoggedDays, let firstLogged = firstLoggedDay else { return nil }
        let effectiveDays = (cal.dateComponents([.day], from: firstLogged, to: lastCompleteDay).day ?? 0) + 1
        let completeness = min(1, Double(intakes.count) / Double(max(1, effectiveDays)))
        guard completeness >= minCompleteness else { return nil }
        let avgIntake = Double(intakes.reduce(0, +)) / Double(intakes.count)

        // Peso: la pendiente usa exactamente el periodo para el que conocemos la
        // ingesta. No se amplía hacia días sin registro: mezclar ventanas convertiría
        // cambios previos de agua/peso en un TDEE artificialmente alto o bajo.
        let ws = weighIns.filter { $0.date >= firstLogged && $0.date < today }
            .sorted { $0.date < $1.date }
        guard ws.count >= minWeighIns, let first = ws.first, let last = ws.last else { return nil }
        let span = last.date.timeIntervalSince(first.date) / 86_400
        guard span >= minSpanDays else { return nil }

        // Pendiente robusta (dos pasadas, recorte de atípicos): sin sesgo de retardo.
        let tfPoints = ws.map { TrendFilter.Point(date: $0.date, value: $0.weightKg) }
        guard let slopeKgPerDay = TrendFilter.slopePerDay(tfPoints) else { return nil }

        // Ganar peso con la cintura bajando no es superávit: es agua y masa magra.
        // Contarlo hundiría el mantenimiento y daría de comer por debajo del gasto.
        var slope = slopeKgPerDay
        var nonFatGainIgnored = false
        if slope > 0, let waist = waistCmPerWeek, waist <= waistFallCmPerWeek {
            slope = 0
            nonFatGainIgnored = true
        }

        let maintenance = avgIntake - slope * kcalPerKg
        guard maintenance.isFinite, maintenance >= 800, maintenance <= 5_000 else { return nil }

        return Result(
            maintenanceKcal: Int(maintenance.rounded()),
            avgIntakeKcal: Int(avgIntake.rounded()),
            weeklyWeightChangeKg: (slopeKgPerDay * 7 * 10).rounded() / 10,
            weeklyRateRawKg: slopeKgPerDay * 7,
            loggedDays: intakes.count,
            completeness: completeness,
            nonFatGainIgnored: nonFatGainIgnored,
            windowStart: firstLogged
        )
    }
}
