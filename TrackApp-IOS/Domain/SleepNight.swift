//
//  SleepNight.swift
//  TrackApp-IOS
//
//  Noches de sueño a partir de los tramos de Salud: fases del Apple Watch o
//  "dormido" / "en la cama" de otras pulseras. Da la hora de dormirse y de
//  despertarse, los minutos por fase, los despertares y las siestas. Lógica pura.
//

import Foundation

nonisolated enum SleepStage: String, Codable, Sendable {
    case inBed, awake, asleep, core, deep, rem

    /// Dormido de cualquier tipo: las pulseras sin fases solo dan `asleep`.
    var isAsleep: Bool { self == .asleep || isStaged }
    var isStaged: Bool { self == .core || self == .deep || self == .rem }
}

nonisolated struct SleepSegment: Codable, Equatable, Sendable {
    var stage: SleepStage
    var start: Date
    var end: Date
    /// Fuente de Salud (Apple Watch, Mi Fitness, iPhone…): una noche usa una sola.
    var source: String
}

nonisolated struct SleepNight: Codable, Equatable, Sendable {
    /// Día en que te despiertas, como el resto de la app (la noche del 7 al 8 es el 8).
    var day: String
    /// Primer tramo de la sesión (en la cama o despierto) y primer tramo dormido.
    var bedtime: Date
    var sleepOnset: Date
    /// Fin del último tramo dormido.
    var wakeTime: Date
    var asleepMin: Int
    var remMin: Int
    var coreMin: Int
    var deepMin: Int
    /// Despierto entre que te duermes y te despiertas, y cuántas veces (2 min o más).
    /// nil si la fuente no registra despertares (solo "en la cama").
    var awakeMin: Int?
    var awakenings: Int?
    var latencyMin: Int
    var hasStages: Bool
    var source: String
    /// Siestas de ese día: no cuentan en la puntuación.
    var napMin: Int
    /// Tramos de la fuente elegida, para dibujar las fases.
    var segments: [SleepSegment]
}

/// Constantes de Salud medidas entre que te duermes y te despiertas.
nonisolated struct NightVitals: Codable, Equatable, Sendable {
    var hrvMs: Double?
    /// VFC RMSSD, la que usa Apple para la preparación (iOS 27 o posterior).
    var hrvRmssdMs: Double?
    var heartRateAvg: Double?
    var heartRateMin: Double?
    var respiratoryRate: Double?
    /// Temperatura absoluta de la muñeca; la desviación sale frente a tus noches anteriores.
    var wristTempC: Double?
    var spo2Pct: Double?
    var breathingDisturbances: Double?
}

nonisolated enum SleepNightBuilder {
    /// Tramos separados por menos de esto son la misma sesión (un despertar largo no la parte).
    static let sessionGapMin = 90.0
    static let minAwakeningMin = 2.0
    /// Una sesión cuenta como noche si duermes 3 h o más, o si te duermes entre las 20:00 y las 6:00.
    static let minNightAsleepMin = 180

    static func nights(from segments: [SleepSegment], calendar: Calendar = .current) -> [SleepNight] {
        var sessions: [[SleepSegment]] = []
        var sessionEnd = Date.distantPast
        for segment in segments.filter({ $0.end > $0.start }).sorted(by: { $0.start < $1.start }) {
            if !sessions.isEmpty, segment.start.timeIntervalSince(sessionEnd) <= sessionGapMin * 60 {
                sessions[sessions.count - 1].append(segment)
                sessionEnd = max(sessionEnd, segment.end)
            } else {
                sessions.append([segment])
                sessionEnd = segment.end
            }
        }
        let built = sessions.compactMap { build($0, calendar: calendar) }
        return Dictionary(grouping: built, by: \.day).compactMap { _, list -> SleepNight? in
            guard var main = list.max(by: { $0.asleepMin < $1.asleepMin }) else { return nil }
            let hour = calendar.component(.hour, from: main.sleepOnset)
            guard main.asleepMin >= minNightAsleepMin || hour >= 20 || hour < 6 else { return nil }
            main.napMin = list.reduce(0) { $0 + $1.asleepMin } - main.asleepMin
            return main
        }
        .sorted { $0.day < $1.day }
    }

    /// Una sesión con la mejor fuente: la que tenga más fases; si ninguna tiene,
    /// la que tenga más "dormido"; si no, más "en la cama". Así una noche que
    /// registran el reloj y la pulsera a la vez no se cuenta dos veces.
    private static func build(_ session: [SleepSegment], calendar: Calendar) -> SleepNight? {
        func minutes(_ list: [SleepSegment], _ include: (SleepStage) -> Bool) -> Double {
            list.filter { include($0.stage) }.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) / 60 }
        }
        // El nombre desempata para que la elección no dependa del orden del diccionario.
        func rank(_ source: String, _ list: [SleepSegment]) -> (Double, Double, Double, String) {
            (minutes(list, \.isStaged), minutes(list, \.isAsleep), minutes(list) { $0 == .inBed }, source)
        }
        let bySource = Dictionary(grouping: session, by: \.source)
        guard let best = bySource.max(by: { rank($0.key, $0.value) < rank($1.key, $1.value) }) else { return nil }
        let segs = best.value.sorted { $0.start < $1.start }

        let hasDetail = segs.contains { $0.stage == .awake || $0.stage.isStaged }
        var sleeping = segs.filter { $0.stage.isAsleep }
        // Fuente que solo da "en la cama" (Mi Fitness): es lo único que hay.
        if sleeping.isEmpty { sleeping = segs.filter { $0.stage == .inBed } }
        let merged = merge(sleeping)
        guard let onset = merged.first?.start, let wake = merged.last?.end, let bedtime = segs.first?.start else { return nil }

        let asleepSec = merged.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) }
        let gaps = zip(merged, merged.dropFirst()).map { $1.start.timeIntervalSince($0.end) }
        func stageMin(_ stage: SleepStage) -> Int { Int(minutes(segs) { $0 == stage }.rounded()) }

        return SleepNight(
            day: DayKey.string(wake, calendar: calendar),
            bedtime: bedtime, sleepOnset: onset, wakeTime: wake,
            asleepMin: Int((asleepSec / 60).rounded()),
            remMin: stageMin(.rem), coreMin: stageMin(.core), deepMin: stageMin(.deep),
            awakeMin: hasDetail ? Int((gaps.reduce(0, +) / 60).rounded()) : nil,
            awakenings: hasDetail ? gaps.filter { $0 >= minAwakeningMin * 60 }.count : nil,
            latencyMin: Int((onset.timeIntervalSince(bedtime) / 60).rounded()),
            hasStages: segs.contains { $0.stage.isStaged },
            source: best.key, napMin: 0, segments: segs)
    }

    /// Une los tramos que se tocan o se solapan.
    private static func merge(_ list: [SleepSegment]) -> [(start: Date, end: Date)] {
        var out: [(start: Date, end: Date)] = []
        for s in list.sorted(by: { $0.start < $1.start }) {
            if let last = out.last, s.start <= last.end {
                out[out.count - 1].end = max(last.end, s.end)
            } else {
                out.append((s.start, s.end))
            }
        }
        return out
    }
}
