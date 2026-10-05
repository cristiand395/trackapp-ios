//
//  WeeklyMuscleVolume.swift
//  TrackApp-IOS
//
//  Reparto semanal del trabajo por músculo. Cada serie efectiva (no calentamiento)
//  se reparte entre los músculos del ejercicio según su % de implicación:
//  kg movidos = peso × reps × % y series efectivas = 1 × %. Puro (sin SwiftData)
//  para poder probarlo desde Tests/.
//

import Foundation

enum WeeklyMuscleVolume {
    /// Serie mínima necesaria para el cálculo, desacoplada del modelo SwiftData.
    struct SetInput {
        var exerciseID: UUID
        var exerciseName: String
        var weightKg: Double?
        var reps: Int?
        var holdSeconds: Int?
        var isWarmup: Bool
        var date: Date
    }

    struct Row: Identifiable, Equatable {
        var muscle: Muscle
        var tonnageKg: Double
        var effectiveSets: Double
        var id: Muscle { muscle }
    }

    struct Summary: Equatable {
        var rows: [Row]                 // con trabajo, de más a menos
        var untrained: [Muscle]         // sin ninguna serie esta semana
        var totalTonnageKg: Double
        var workSets: Int
        var unmappedExercises: [String] // ejercicios sin músculos asignados
    }

    /// Rango orientativo de series semanales por músculo para hipertrofia.
    static let targetSets: ClosedRange<Double> = 10...20

    /// Semana ISO (lunes a domingo) que contiene `date`, desplazada `offset` semanas.
    static func week(containing date: Date, offset: Int = 0, calendar: Calendar = .isoWeek) -> DateInterval {
        let base = calendar.dateInterval(of: .weekOfYear, for: date)
            ?? DateInterval(start: calendar.startOfDay(for: date), duration: 7 * 86_400)
        let start = calendar.date(byAdding: .weekOfYear, value: offset, to: base.start) ?? base.start
        let end = calendar.date(byAdding: .day, value: 7, to: start) ?? start.addingTimeInterval(7 * 86_400)
        return DateInterval(start: start, end: end)
    }

    /// `involvement` devuelve el reparto del ejercicio (vacío si no tiene músculos).
    static func summarize(_ sets: [SetInput], in interval: DateInterval,
                          involvement: (UUID, String) -> [MuscleShare]) -> Summary {
        var tonnage: [Muscle: Double] = [:]
        var effective: [Muscle: Double] = [:]
        var workSets = 0
        var total = 0.0
        var unmapped: [String] = []
        for s in sets where !s.isWarmup && s.date >= interval.start && s.date < interval.end {
            // Una serie cuenta si tiene repeticiones o segundos (isométricos).
            guard (s.reps ?? 0) > 0 || (s.holdSeconds ?? 0) > 0 else { continue }
            workSets += 1
            let shares = involvement(s.exerciseID, s.exerciseName)
            guard !shares.isEmpty else {
                if !unmapped.contains(s.exerciseName) { unmapped.append(s.exerciseName) }
                continue
            }
            let kg = (s.weightKg ?? 0) * Double(s.reps ?? 0)
            total += kg
            for share in shares {
                let f = Double(share.pct) / 100
                tonnage[share.muscle, default: 0] += kg * f
                effective[share.muscle, default: 0] += f
            }
        }
        let rows = effective.keys.map { m in
            Row(muscle: m, tonnageKg: tonnage[m] ?? 0, effectiveSets: effective[m] ?? 0)
        }.sorted {
            if $0.tonnageKg != $1.tonnageKg { return $0.tonnageKg > $1.tonnageKg }
            if $0.effectiveSets != $1.effectiveSets { return $0.effectiveSets > $1.effectiveSets }
            return $0.muscle.rawValue < $1.muscle.rawValue
        }
        let trained = Set(rows.map(\.muscle))
        let untrained = Muscle.allCases.filter { !trained.contains($0) && $0 != .cuello }
        return Summary(rows: rows, untrained: untrained, totalTonnageKg: total,
                       workSets: workSets, unmappedExercises: unmapped)
    }
}

extension Calendar {
    /// Calendario con semanas de lunes a domingo, en la zona horaria del dispositivo.
    static var isoWeek: Calendar {
        var c = Calendar(identifier: .iso8601)
        c.timeZone = .current
        c.locale = Locale(identifier: "es_ES")
        return c
    }
}
