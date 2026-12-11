//
//  ExerciseRecords.swift
//  TrackApp-IOS
//
//  1RM estimado (Lombardi, como WodBuster) y récords de una serie frente a todo lo anterior de ese
//  ejercicio: peso máximo, más reps con ese peso o más, mejor 1RM estimado y mejor
//  serie (peso × reps). Las mancuernas se comparan por mancuerna, como se apuntan.
//  Puro.
//

import Foundation

enum ExerciseRecords {
    struct Point: Equatable {
        var weightKg: Double   // 0 = solo peso corporal
        var reps: Int
    }

    enum Kind: String, CaseIterable, Identifiable {
        case weight, reps, e1rm, volume
        var id: String { rawValue }
        var label: String {
            switch self {
            case .weight: "Peso máximo"
            case .reps: "Más reps con este peso"
            case .e1rm: "Mejor 1RM estimado"
            case .volume: "Mejor serie (kg × reps)"
            }
        }
        var short: String {
            switch self {
            case .weight: "Peso"
            case .reps: "Reps"
            case .e1rm: "1RM"
            case .volume: "Serie"
            }
        }
    }

    /// 1RM estimado (ver RepMax). Solo de 1 a 12 reps: más allá la estimación no vale.
    static func e1rm(weightKg: Double, reps: Int) -> Double? {
        guard (1...12).contains(reps) else { return nil }
        return RepMax.oneRM(weightKg: weightKg, reps: reps)
    }

    /// RM de referencia para calcular los pesos por porcentaje: el de la última
    /// toma de marcas; si nunca hubo una, el mejor de las últimas 8 semanas (un
    /// día suave no debe bajarlo, como no baja en WodBuster si no apuntas marca).
    static func referenceRM(_ sessions: [ExerciseProgression.Session], now: Date = .now)
        -> (kg: Double, date: Date, fromTest: Bool)? {
        func best(_ s: ExerciseProgression.Session) -> Double? {
            s.sets.compactMap { set in set.reps.flatMap { e1rm(weightKg: set.weightKg ?? 0, reps: $0) } }.max()
        }
        if let test = sessions.last(where: { $0.isTest && best($0) != nil }), let kg = best(test) {
            return (kg, test.date, true)
        }
        let since = now.addingTimeInterval(-56 * 86_400)
        let recent = sessions.filter { $0.date >= since }.compactMap { s in best(s).map { (kg: $0, date: s.date) } }
        return recent.max { $0.kg < $1.kg }.map { ($0.kg, $0.date, false) }
    }

    /// Una fila del historial de RM: la serie de una sesión que da el 1RM más alto.
    struct RMRow: Equatable {
        var date: Date
        var reps: Int
        var weightKg: Double
        var oneRM: Double
        var isTest: Bool
        /// Posición de la sesión en la lista recibida.
        var session: Int
    }

    /// Historial para la ficha de RM, del más reciente al más antiguo. Sesiones sin
    /// series de 1 a 12 reps con peso no salen.
    static func rmHistory(_ sessions: [ExerciseProgression.Session]) -> [RMRow] {
        sessions.enumerated().compactMap { i, s in
            s.sets.compactMap { set -> RMRow? in
                guard let reps = set.reps, let kg = set.weightKg, let rm = e1rm(weightKg: kg, reps: reps) else { return nil }
                return RMRow(date: s.date, reps: reps, weightKg: kg, oneRM: rm, isTest: s.isTest, session: i)
            }
            .max { $0.oneRM < $1.oneRM }
        }
        .reversed()
    }

    /// RM de la ficha: el de referencia; sin nada en 8 semanas, el último resultado aunque sea antiguo.
    static func tableRM(_ sessions: [ExerciseProgression.Session], now: Date = .now)
        -> (kg: Double, date: Date, fromTest: Bool)? {
        referenceRM(sessions, now: now) ?? rmHistory(sessions).first.map { ($0.oneRM, $0.date, $0.isTest) }
    }

    static func best1RM(_ points: [Point]) -> Double? {
        points.compactMap { e1rm(weightKg: $0.weightKg, reps: $0.reps) }.max()
    }

    /// Récords que bate `set` frente a `prior` (series de trabajo anteriores, de
    /// sesiones pasadas y de esta misma). Un ejercicio nuevo no bate nada: todo sería récord.
    static func records(_ set: Point, against prior: [Point]) -> [Kind] {
        guard set.reps > 0, !prior.isEmpty else { return [] }
        if set.weightKg <= 0 {
            // Corporal: solo cuenta el récord de reps frente a otras series sin peso.
            let bodyweight = prior.filter { $0.weightKg <= 0 }
            guard let best = bodyweight.map(\.reps).max() else { return [] }
            return set.reps > best ? [.reps] : []
        }
        let loaded = prior.filter { $0.weightKg > 0 }
        guard !loaded.isEmpty else { return [] }
        var out: [Kind] = []
        if set.weightKg > (loaded.map(\.weightKg).max() ?? 0) + 0.001 { out.append(.weight) }
        let atOrAbove = loaded.filter { $0.weightKg >= set.weightKg - 0.001 }
        if let best = atOrAbove.map(\.reps).max(), set.reps > best { out.append(.reps) }
        if let mine = e1rm(weightKg: set.weightKg, reps: set.reps), mine > (best1RM(loaded) ?? 0) + 0.001 { out.append(.e1rm) }
        if set.weightKg * Double(set.reps) > (loaded.map { $0.weightKg * Double($0.reps) }.max() ?? 0) + 0.001 {
            out.append(.volume)
        }
        return out
    }
}
