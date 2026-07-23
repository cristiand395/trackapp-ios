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
    static let minLoggedDays = 7      // días con comida registrados en la ventana
    static let minWeighIns = 4
    static let minSpanDays = 10.0
    static let kcalPerKg = 7700.0

    struct Result {
        var maintenanceKcal: Int
        var avgIntakeKcal: Int
        var weeklyWeightChangeKg: Double   // redondeado a 1 decimal (SOLO display)
        var weeklyRateRawKg: Double        // sin redondear (para el motor de objetivo)
        var loggedDays: Int
        /// Fracción de días con comida registrada dentro de la ventana efectiva.
        /// <0.8 ⇒ el mantenimiento puede salir alto si faltan los días flojos.
        var completeness: Double
    }

    /// Cuenta de días con comida registrada en la ventana (para mostrar progreso).
    static func loggedDays(kcalByDay: [String: Int], now: Date = Date(), windowDays: Int = 21) -> Int {
        var cal = Calendar.current; cal.timeZone = .current
        let today = cal.startOfDay(for: now)
        guard let start = cal.date(byAdding: .day, value: -(windowDays - 1), to: today) else { return 0 }
        let df = DateFormatter()
        df.calendar = cal; df.timeZone = .current
        df.locale = Locale(identifier: "en_US_POSIX"); df.dateFormat = "yyyy-MM-dd"
        return kcalByDay.filter { key, v in
            v > 0 && (df.date(from: key).map { $0 >= start && $0 <= today } ?? false)
        }.count
    }

    /// nil si no hay suficientes datos (se usará el TDEE de sensores como respaldo).
    static func estimate(kcalByDay: [String: Int], weighIns: [WeighIn],
                         now: Date = Date(), windowDays: Int = 21) -> Result? {
        var cal = Calendar.current
        cal.timeZone = .current
        let today = cal.startOfDay(for: now)
        guard let windowStart = cal.date(byAdding: .day, value: -(windowDays - 1), to: today) else { return nil }

        let df = DateFormatter()
        df.calendar = cal; df.timeZone = .current
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"

        // Ingesta: días con comida dentro de la ventana (y fecha del primero).
        var intakes: [Int] = []
        var firstLoggedDay: Date?
        for (key, kcal) in kcalByDay {
            guard kcal > 0, let d = df.date(from: key), d >= windowStart, d <= today else { continue }
            intakes.append(kcal)
            if firstLoggedDay == nil || d < firstLoggedDay! { firstLoggedDay = d }
        }
        guard intakes.count >= minLoggedDays, let firstLogged = firstLoggedDay else { return nil }
        let avgIntake = Double(intakes.reduce(0, +)) / Double(intakes.count)

        // Peso: alinear la ventana de la pendiente con el periodo REGISTRADO cuando
        // sea posible. Si el usuario empezó a registrar hace poco, la pendiente de
        // los 21 días incluye días sin ingesta conocida y sesga el mantenimiento
        // (p. ej. pérdida previa por infra-comer que la ingesta media no refleja).
        let wsFull = weighIns.filter { $0.date >= windowStart }.sorted { $0.date < $1.date }
        let wsAligned = wsFull.filter { $0.date >= firstLogged }
        let ws: [WeighIn]
        if wsAligned.count >= minWeighIns, let f = wsAligned.first, let l = wsAligned.last,
           l.date.timeIntervalSince(f.date) / 86_400 >= minSpanDays {
            ws = wsAligned
        } else {
            ws = wsFull // sin span suficiente en el tramo común: ventana completa
        }
        guard ws.count >= minWeighIns, let first = ws.first, let last = ws.last else { return nil }
        let span = last.date.timeIntervalSince(first.date) / 86_400
        guard span >= minSpanDays else { return nil }

        // Pendiente robusta (dos pasadas, recorte de atípicos): sin sesgo de retardo.
        let tfPoints = ws.map { TrendFilter.Point(date: $0.date, value: $0.weightKg) }
        guard let slopeKgPerDay = TrendFilter.slopePerDay(tfPoints) else { return nil }

        let maintenance = avgIntake - slopeKgPerDay * kcalPerKg
        let clamped = max(1200, min(5000, maintenance)) // acota estimaciones ruidosas

        // Completitud: días registrados sobre la ventana efectiva (desde el primer
        // registro o el inicio de la ventana, lo que sea más tarde).
        let effectiveStart = max(windowStart, firstLogged)
        let effectiveDays = (cal.dateComponents([.day], from: effectiveStart, to: today).day ?? 0) + 1
        let completeness = min(1, Double(intakes.count) / Double(max(1, effectiveDays)))

        return Result(
            maintenanceKcal: Int(clamped.rounded()),
            avgIntakeKcal: Int(avgIntake.rounded()),
            weeklyWeightChangeKg: (slopeKgPerDay * 7 * 10).rounded() / 10,
            weeklyRateRawKg: slopeKgPerDay * 7,
            loggedDays: intakes.count,
            completeness: completeness
        )
    }
}
