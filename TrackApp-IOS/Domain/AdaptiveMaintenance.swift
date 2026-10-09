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
    /// Requisitos de una ventana de estimación. Los días son COMPLETOS: el día
    /// actual no entra, porque antes de cenar siempre parecería una ingesta
    /// anormalmente baja y movería el objetivo durante el día.
    struct Window: Equatable {
        var days: Int
        var minLoggedDays: Int
        var minCompleteness: Double
        var minWeighIns: Int
        var minSpanDays: Double

        /// 4 semanas: reacciona rápido, pero exige registrar casi todos los días
        /// y pesarse a menudo. Con ~0,75 kg de dispersión diaria, menos pesajes
        /// dan una pendiente con un error mayor que la señal de volumen.
        static let standard = Window(days: 28, minLoggedDays: 18, minCompleteness: 0.80,
                                     minWeighIns: 7, minSpanDays: 20)
        /// 12 semanas: para quien registra a rachas. El triple de días y de
        /// pesajes deja el error de la pendiente en ~±60-150 kcal/día aunque falte
        /// un tercio de los días; a cambio tarda más en notar un cambio de gasto.
        /// Sin ella, el objetivo caía al TDEE de Salud, que en la práctica se
        /// quedaba 200-400 kcal por debajo del gasto real (2026-07 a 2026-10).
        static let long = Window(days: 84, minLoggedDays: 42, minCompleteness: 0.60,
                                 minWeighIns: 10, minSpanDays: 42)
    }

    static let windowDays = Window.standard.days
    static let minLoggedDays = Window.standard.minLoggedDays
    static let minWeighIns = Window.standard.minWeighIns
    static let minSpanDays = Window.standard.minSpanDays
    static let minCompleteness = Window.standard.minCompleteness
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
        /// Ventana que lo sostiene (28 = estándar, 84 = larga).
        var windowDays: Int = Window.standard.days
    }

    /// La ventana estándar si se cumple; si no, la larga. nil si ninguna.
    static func best(kcalByDay: [String: Int], weighIns: [WeighIn],
                     waistCmPerWeek: Double? = nil, now: Date = Date()) -> Result? {
        estimate(kcalByDay: kcalByDay, weighIns: weighIns, waistCmPerWeek: waistCmPerWeek,
                 now: now, window: .standard)
        ?? estimate(kcalByDay: kcalByDay, weighIns: weighIns, waistCmPerWeek: waistCmPerWeek,
                    now: now, window: .long)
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
                         now: Date = Date(), window: Window = .standard) -> Result? {
        let windowDays = window.days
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
        guard intakes.count >= window.minLoggedDays, let firstLogged = firstLoggedDay else { return nil }
        let effectiveDays = (cal.dateComponents([.day], from: firstLogged, to: lastCompleteDay).day ?? 0) + 1
        let completeness = min(1, Double(intakes.count) / Double(max(1, effectiveDays)))
        guard completeness >= window.minCompleteness else { return nil }
        let avgIntake = Double(intakes.reduce(0, +)) / Double(intakes.count)

        // Peso: la pendiente usa exactamente el periodo para el que conocemos la
        // ingesta. No se amplía hacia días sin registro: mezclar ventanas convertiría
        // cambios previos de agua/peso en un TDEE artificialmente alto o bajo.
        let ws = weighIns.filter { $0.date >= firstLogged && $0.date < today }
            .sorted { $0.date < $1.date }
        guard ws.count >= window.minWeighIns, let first = ws.first, let last = ws.last else { return nil }
        let span = last.date.timeIntervalSince(first.date) / 86_400
        guard span >= window.minSpanDays else { return nil }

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
            windowStart: firstLogged,
            windowDays: windowDays
        )
    }
}
