//
//  StepShift.swift
//  TrackApp-IOS
//
//  Corrección del mantenimiento cuando cambia el nivel de pasos. Tanto el
//  adaptativo como el TDEE de Salud son medias de ~4 semanas: si pasas de 5.000
//  a 10.000 pasos diarios, tardan un mes en reflejarlo. Mientras tanto el
//  objetivo se queda corto y una recomposición se convierte en un déficit
//  involuntario que se come el músculo. Esta corrección suma (o resta) solo la
//  diferencia entre los pasos recientes y los de la ventana, así que se apaga
//  sola cuando la ventana ya contiene el nuevo nivel.
//

import Foundation

enum StepShift {
    static let recentDays = 7
    static let minRecentDays = 5
    static let minBaselineDays = 14
    /// Por debajo de esta diferencia es variación normal entre semanas.
    static let deadbandSteps = 1_000
    /// Tope de la corrección: un viaje o una semana de baja no deben mover el
    /// objetivo más que lo que mueve un cambio real de rutina.
    static let maxAdjustKcal = 400

    struct Result: Equatable {
        var recentAvgSteps: Int
        var baselineAvgSteps: Int
        var kcal: Int
    }

    /// - windowStart: primer día de la ventana con la que se calculó el
    ///   mantenimiento. Se compara la media de esa ventana con la de los últimos
    ///   7 días cerrados (hoy no entra: el día aún no ha terminado).
    /// - Returns: nil si faltan datos o el cambio no supera el umbral.
    static func adjustment(stepsByDay: [String: Int], windowStart: Date,
                           weightKg: Double, now: Date = Date()) -> Result? {
        var cal = Calendar.current; cal.timeZone = .current
        let today = cal.startOfDay(for: now)
        let start = cal.startOfDay(for: windowStart)
        guard let recentStart = cal.date(byAdding: .day, value: -recentDays, to: today),
              start < today else { return nil }

        let df = DateFormatter()
        df.calendar = cal; df.timeZone = .current
        df.locale = Locale(identifier: "en_US_POSIX"); df.dateFormat = "yyyy-MM-dd"

        // Un día con 0 pasos es reloj/móvil sin datos, no reposo absoluto.
        var baseline: [Int] = []
        var recent: [Int] = []
        for (key, steps) in stepsByDay {
            guard steps > 0, let d = df.date(from: key), d < today else { continue }
            if d >= start { baseline.append(steps) }
            if d >= recentStart { recent.append(steps) }
        }
        guard baseline.count >= minBaselineDays, recent.count >= minRecentDays else { return nil }

        let baselineAvg = Double(baseline.reduce(0, +)) / Double(baseline.count)
        let recentAvg = Double(recent.reduce(0, +)) / Double(recent.count)
        let delta = recentAvg - baselineAvg
        guard abs(delta) >= Double(deadbandSteps) else { return nil }

        let raw = delta * ActivityBurn.kcalPerStep(weightKg: weightKg)
        let kcal = Int(min(Double(maxAdjustKcal), max(-Double(maxAdjustKcal), raw)).rounded())
        return Result(recentAvgSteps: Int(recentAvg.rounded()),
                      baselineAvgSteps: Int(baselineAvg.rounded()),
                      kcal: kcal)
    }
}
