//
//  ExerciseSubstitutes.swift
//  TrackApp-IOS
//
//  Sustitutos de un ejercicio (máquina ocupada, material que no hay en el sitio):
//  los del banco que cargan los mismos músculos en proporción parecida (coseno de
//  los % de implicación), con ventaja para la misma familia de movimiento, y que
//  se pueden hacer en el sitio activo. Puro.
//

import Foundation

enum ExerciseSubstitutes {
    struct Candidate: Identifiable, Equatable {
        var id: UUID
        var name: String
        var involvement: [MuscleShare]
        var family: String?
        var equipment: Equipment
        var extraEquipment: [Equipment] = []
    }

    struct Match: Identifiable, Equatable {
        var candidate: Candidate
        var score: Double
        var sameFamily: Bool
        var id: UUID { candidate.id }
    }

    /// Parecido de dos repartos musculares: 1 = idénticos, 0 = nada en común.
    static func similarity(_ a: [MuscleShare], _ b: [MuscleShare]) -> Double {
        let va = Dictionary(a.map { ($0.muscle, Double($0.pct)) }, uniquingKeysWith: +)
        let vb = Dictionary(b.map { ($0.muscle, Double($0.pct)) }, uniquingKeysWith: +)
        let dot = va.reduce(0.0) { $0 + $1.value * (vb[$1.key] ?? 0) }
        let na = sqrt(va.values.reduce(0) { $0 + $1 * $1 })
        let nb = sqrt(vb.values.reduce(0) { $0 + $1 * $1 })
        return na > 0 && nb > 0 ? dot / (na * nb) : 0
    }

    static func rank(for target: Candidate, among pool: [Candidate], place: GymPlace?,
                     minSimilarity: Double = 0.6, limit: Int = 6) -> [Match] {
        pool.compactMap { c -> Match? in
            guard c.id != target.id, !c.involvement.isEmpty else { return nil }
            if let place, !place.allows(c.equipment, extra: c.extraEquipment) { return nil }
            let sim = similarity(target.involvement, c.involvement)
            let same = target.family != nil && c.family == target.family
            guard sim >= minSimilarity || (same && sim >= 0.4) else { return nil }
            return Match(candidate: c, score: sim + (same ? 0.25 : 0), sameFamily: same)
        }
        .sorted { $0.score != $1.score ? $0.score > $1.score : $0.candidate.name < $1.candidate.name }
        .prefix(limit).map { $0 }
    }
}
