//
//  SleepScore.swift
//  TrackApp-IOS
//
//  Puntuación propia de cada noche (0-100) y preparación para entrenar. Apple no
//  da acceso a su puntuación de sueño; esta copia su estructura pública (duración
//  50, horario 30, despertares 20) con una fórmula que se puede ver. Las fases no
//  puntúan: un reloj las estima con menos precisión que la duración. Lógica pura.
//

import Foundation

nonisolated struct SleepScore: Codable, Equatable, Sendable {
    var duration: Int
    /// nil sin 5 noches previas con las que comparar el horario.
    var schedule: Int?
    /// nil si la fuente no registra despertares.
    var interruptions: Int?
    /// Reescalado a las partes que hay: una noche sin despertares puntúa sobre 80 y se lleva a 100.
    var total: Int
    var zone: Zone

    enum Zone: String, Codable, Sendable { case excellent, good, fair, poor }
}

nonisolated enum SleepScoring {
    static let durationMax = 50
    static let scheduleMax = 30
    static let interruptionsMax = 20
    /// 7 h 30 min o más: la duración puntúa entera. 4 h o menos: nada.
    static let fullDurationMin = 450.0
    static let zeroDurationMin = 240.0
    /// Hasta 30 min de diferencia con tu hora habitual de dormirte: horario entero. 2 h 30 min o más: nada.
    static let scheduleToleranceMin = 30.0
    static let scheduleZeroMin = 150.0
    static let baselineNights = 14
    static let minBaselineNights = 5

    static func score(_ night: SleepNight, previous: [SleepNight], calendar: Calendar = .current) -> SleepScore {
        let durationFraction = (Double(night.asleepMin) - zeroDurationMin) / (fullDurationMin - zeroDurationMin)
        let duration = Int((Double(durationMax) * min(max(durationFraction, 0), 1)).rounded())

        let schedule = onsetDeviationMin(night, previous: previous, calendar: calendar).map { deviation -> Int in
            let late = abs(Double(deviation)) - scheduleToleranceMin
            let fraction = 1 - max(late, 0) / (scheduleZeroMin - scheduleToleranceMin)
            return Int((Double(scheduleMax) * max(fraction, 0)).rounded())
        }

        var interruptions: Int?
        if let awake = night.awakeMin, let count = night.awakenings {
            // 10 min despierto y 3 despertares son normales; a partir de ahí resta.
            let penalty = Double(max(awake - 10, 0)) * 0.4 + Double(max(count - 3, 0)) * 2
            interruptions = Int(max(Double(interruptionsMax) - penalty, 0).rounded())
        }

        let got = duration + (schedule ?? 0) + (interruptions ?? 0)
        let available = durationMax + (schedule == nil ? 0 : scheduleMax) + (interruptions == nil ? 0 : interruptionsMax)
        let total = Int((Double(got) / Double(available) * 100).rounded())
        let zone: SleepScore.Zone = total >= 85 ? .excellent : total >= 70 ? .good : total >= 50 ? .fair : .poor
        return SleepScore(duration: duration, schedule: schedule, interruptions: interruptions, total: total, zone: zone)
    }

    /// Minutos que te dormiste más tarde (+) o antes (−) que la mediana de las
    /// últimas 14 noches. nil con menos de 5 noches previas.
    static func onsetDeviationMin(_ night: SleepNight, previous: [SleepNight], calendar: Calendar = .current) -> Int? {
        let recent = previous.filter { $0.day < night.day }.sorted { $0.day > $1.day }.prefix(baselineNights)
        guard recent.count >= minBaselineNights else { return nil }
        let sorted = recent.map { minutesFromNoon($0.sleepOnset, calendar) }.sorted()
        let median = sorted.count % 2 == 1
            ? sorted[sorted.count / 2]
            : (sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2]) / 2
        return minutesFromNoon(night.sleepOnset, calendar) - median
    }

    /// Las 23:30 y la 1:00 tienen que quedar cerca: se cuenta desde el mediodía.
    static func minutesFromNoon(_ date: Date, _ calendar: Calendar) -> Int {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return ((c.hour ?? 0) * 60 + (c.minute ?? 0) + 12 * 60) % (24 * 60)
    }

    /// Hora media del día (minutos desde las 00:00) y su dispersión típica en
    /// minutos. Contada desde el mediodía, para que acostarse a las 23:30 y a la
    /// 1:00 dé una media de las 0:15 y no de las 12:15.
    static func meanClock(_ dates: [Date], calendar: Calendar = .current) -> (minuteOfDay: Int, spreadMin: Int)? {
        guard !dates.isEmpty else { return nil }
        let values = dates.map { Double(minutesFromNoon($0, calendar)) }
        let mean = values.reduce(0, +) / Double(values.count)
        let spread = (values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count)).squareRoot()
        return ((Int(mean.rounded()) + 12 * 60) % (24 * 60), Int(spread.rounded()))
    }
}

/// ¿Cargar, mantener o recuperar hoy? Junta el sueño con la recuperación
/// autonómica (VFC y pulso frente a tu base), la temperatura y la respiración.
nonisolated struct SleepReadiness: Equatable, Sendable {
    var state: State
    var reasons: [Reason]

    enum State: Equatable, Sendable { case ready, steady, recover, unknown }
    enum Reason: Equatable, Sendable { case lowScore, shortNights, hrvDown, restingHRUp, temperatureUp, respirationUp }
}

/// En el hilo principal, como `RecoveryInsight`, que es de donde sale la VFC.
enum SleepReadinessRules {
    static let lowScore = 60
    static let shortNightMin = 360
    /// Desviación de la temperatura de la muñeca que suele acompañar a un catarro o a mucho estrés.
    static let temperatureUpC = 0.5
    static let respirationUpPct = 10.0

    /// Último valor frente a la media de los 14 anteriores (al menos 3): la
    /// temperatura y la respiración solo dicen algo comparadas contigo mismo.
    nonisolated static func lastVersusBaseline(_ series: [Double]) -> (delta: Double, pct: Double)? {
        guard let last = series.last else { return nil }
        let base = series.dropLast().suffix(14)
        guard base.count >= 3 else { return nil }
        let mean = base.reduce(0, +) / Double(base.count)
        guard mean != 0 else { return nil }
        return (last - mean, (last - mean) / abs(mean) * 100)
    }

    /// - recentAsleepMin: minutos dormidos de las últimas 3 noches.
    static func readiness(lastScore: Int?, recentAsleepMin: [Int], recovery: RecoveryInsight,
                          wristTempDeltaC: Double?, respirationDeltaPct: Double?) -> SleepReadiness {
        guard lastScore != nil || recovery.status != .unknown else { return SleepReadiness(state: .unknown, reasons: []) }
        var reasons: [SleepReadiness.Reason] = []
        if let s = lastScore, s < lowScore { reasons.append(.lowScore) }
        if recentAsleepMin.suffix(3).filter({ $0 < shortNightMin }).count >= 2 { reasons.append(.shortNights) }
        if recovery.hrv.baseline != nil, (recovery.hrv.deltaPct ?? 0) < -RecoveryAnalytics.hrvDepressedPct { reasons.append(.hrvDown) }
        if recovery.restingHR.baseline != nil, (recovery.restingHR.deltaPct ?? 0) > RecoveryAnalytics.hrElevatedPct { reasons.append(.restingHRUp) }
        if let t = wristTempDeltaC, t > temperatureUpC { reasons.append(.temperatureUp) }
        if let r = respirationDeltaPct, r > respirationUpPct { reasons.append(.respirationUp) }

        let autonomic = reasons.contains(.hrvDown) || reasons.contains(.restingHRUp)
        let recover = (reasons.contains(.hrvDown) && reasons.contains(.restingHRUp))
            || reasons.contains(.temperatureUp)
            || (reasons.contains(.shortNights) && autonomic)
            || reasons.count >= 3
        return SleepReadiness(state: recover ? .recover : reasons.isEmpty ? .ready : .steady, reasons: reasons)
    }
}
