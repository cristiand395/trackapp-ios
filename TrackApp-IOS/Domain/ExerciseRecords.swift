//
//  ExerciseRecords.swift
//  TrackApp-IOS
//
//  1RM estimado (Epley) y récords de una serie frente a todo lo anterior de ese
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

    /// 1RM estimado de Epley. Solo de 1 a 12 reps: más allá la estimación no vale.
    static func e1rm(weightKg: Double, reps: Int) -> Double? {
        guard weightKg > 0, (1...12).contains(reps) else { return nil }
        return reps == 1 ? weightKg : weightKg * (1 + Double(reps) / 30)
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
