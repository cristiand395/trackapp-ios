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

    // MARK: - Rangos por grupo

    /// Grupo con rango propio de series semanales: por debajo se espera poco
    /// crecimiento (volumen mínimo eficaz) y por encima más series dejan de pagar
    /// (máximo recuperable). Redondeados de los «volume landmarks» de Israetel,
    /// Hoffmann y Smith (RP) y dentro de las 10-20 de Schoenfeld, Ogborn y Krieger
    /// (2017). El deltoide anterior arranca bajo: los press ya lo trabajan.
    struct RangeGroup: Identifiable, Equatable {
        let id: String
        let name: String
        let muscles: [Muscle]
        let range: ClosedRange<Double>
    }

    static let rangeGroups: [RangeGroup] = [
        RangeGroup(id: "pecho", name: "Pecho", muscles: [.pechoSuperior, .pechoMedio, .pechoInferior], range: 10...20),
        RangeGroup(id: "dorsal", name: "Dorsal", muscles: [.dorsal], range: 10...20),
        RangeGroup(id: "espaldaAlta", name: "Espalda alta", muscles: [.trapecioMedio], range: 6...16),
        RangeGroup(id: "deltAnt", name: "Deltoide anterior", muscles: [.deltoideAnterior], range: 4...12),
        RangeGroup(id: "deltLat", name: "Deltoide lateral", muscles: [.deltoideLateral], range: 8...20),
        RangeGroup(id: "deltPost", name: "Deltoide posterior", muscles: [.deltoidePosterior], range: 6...16),
        RangeGroup(id: "biceps", name: "Bíceps", muscles: [.biceps, .braquial], range: 8...18),
        RangeGroup(id: "triceps", name: "Tríceps", muscles: [.triceps], range: 6...16),
        RangeGroup(id: "cuadriceps", name: "Cuádriceps", muscles: [.cuadriceps], range: 8...18),
        RangeGroup(id: "isquios", name: "Isquiotibiales", muscles: [.isquios], range: 6...16),
        RangeGroup(id: "gluteos", name: "Glúteos", muscles: [.gluteoMayor, .gluteoMedio], range: 4...16),
        RangeGroup(id: "gemelos", name: "Gemelos", muscles: [.gemelos], range: 8...16),
        RangeGroup(id: "abdominales", name: "Abdominales", muscles: [.rectoAbdominal, .oblicuos], range: 6...16),
    ]

    enum RangeStatus: Equatable { case below, inRange, above }

    struct GroupRow: Identifiable, Equatable {
        var group: RangeGroup
        var sets: Double
        var id: String { group.id }
        var status: RangeStatus {
            sets < group.range.lowerBound ? .below : sets > group.range.upperBound ? .above : .inRange
        }
    }

    /// Cuánto cuenta una serie para un grupo: 1 si el grupo lleva la mitad del
    /// trabajo o más, y en proporción si menos (un press cuenta ~0,4 para el tríceps).
    static func credit(groupPct: Int) -> Double { min(1, Double(groupPct) / 50) }

    /// Series de la semana por grupo con rango, comparables a esas cifras.
    static func groupSets(_ sets: [SetInput], in interval: DateInterval,
                          involvement: (UUID, String) -> [MuscleShare]) -> [GroupRow] {
        var total: [String: Double] = [:]
        for s in sets where !s.isWarmup && s.date >= interval.start && s.date < interval.end {
            guard (s.reps ?? 0) > 0 || (s.holdSeconds ?? 0) > 0 else { continue }
            let shares = involvement(s.exerciseID, s.exerciseName)
            for g in rangeGroups {
                let pct = shares.filter { g.muscles.contains($0.muscle) }.reduce(0) { $0 + $1.pct }
                if pct > 0 { total[g.id, default: 0] += credit(groupPct: pct) }
            }
        }
        return rangeGroups.map { GroupRow(group: $0, sets: total[$0.id] ?? 0) }
    }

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
