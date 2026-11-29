//
//  WeeklyMuscleCard.swift
//  TrackApp-IOS
//
//  Tarjeta "Semana por músculo" de la pestaña Entreno: kg movidos y series
//  efectivas de cada músculo en la semana (lunes a domingo), con navegación a
//  semanas anteriores y aviso de los músculos que no se han trabajado.
//

import SwiftUI

struct WeeklyMuscleCard: View {
    let workouts: [Workout]
    let exercises: [GymExercise]

    @Environment(AppSettings.self) private var settings
    @State private var weekOffset = 0

    private var interval: DateInterval { WeeklyMuscleVolume.week(containing: .now, offset: weekOffset) }
    /// Sesiones de la semana, con el fin exclusivo igual que `summarize`.
    private var done: Int {
        let range = interval
        return workouts.filter { $0.date >= range.start && $0.date < range.end }.count
    }

    private var inputs: [WeeklyMuscleVolume.SetInput] {
        let range = interval
        return workouts
            .filter { range.contains($0.date) }
            .flatMap { w in
                w.sets.map {
                    WeeklyMuscleVolume.SetInput(exerciseID: $0.exerciseID, exerciseName: $0.exerciseName,
                                                weightKg: $0.weightKg, reps: $0.reps,
                                                holdSeconds: $0.holdSeconds, isWarmup: $0.isWarmup,
                                                date: w.date)
                }
            }
    }

    private func involvement() -> (UUID, String) -> [MuscleShare] {
        let byID = Dictionary(exercises.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let byName = Dictionary(exercises.map { (SeedExercise.key($0.name), $0) }, uniquingKeysWith: { a, _ in a })
        return { id, name in (byID[id] ?? byName[SeedExercise.key(name)])?.involvement ?? [] }
    }

    private var summary: WeeklyMuscleVolume.Summary {
        WeeklyMuscleVolume.summarize(inputs, in: interval, involvement: involvement())
    }

    private var groups: [WeeklyMuscleVolume.GroupRow] {
        WeeklyMuscleVolume.groupSets(inputs, in: interval, involvement: involvement())
    }

    var body: some View {
        let s = summary
        Card {
            VStack(alignment: .leading, spacing: 14) {
                weekHeader
                if s.workSets == 0 {
                    Text("Sin series registradas \(weekOffset == 0 ? "esta" : "esa") semana · \(done)/\(settings.training.weeklySessions) sesiones.")
                        .font(.body(13)).foregroundStyle(Color.mutedForeground)
                } else {
                    totals(s)
                    let g = groups
                    BodyHeatmap(rows: g)
                    groupList(g)
                    DisclosureGroup("Detalle por músculo") { rows(s).padding(.top, 8) }
                        .font(.body(13, weight: .semibold)).tint(Color.brandText)
                    footer(s)
                }
            }
        }
    }

    // MARK: - Partes

    private var weekHeader: some View {
        HStack(spacing: 8) {
            Button { weekOffset -= 1 } label: {
                Image(systemName: "chevron.left").frame(width: 28, height: 28)
            }
            Spacer()
            VStack(spacing: 2) {
                Text(weekOffset == 0 ? "Esta semana" : weekOffset == -1 ? "Semana pasada" : "Hace \(-weekOffset) semanas")
                    .font(.body(14, weight: .semibold)).foregroundStyle(Color.appForeground)
                Text(rangeLabel).font(.body(11)).foregroundStyle(Color.mutedForeground)
            }
            Spacer()
            Button { weekOffset += 1 } label: {
                Image(systemName: "chevron.right").frame(width: 28, height: 28)
            }
            .disabled(weekOffset >= 0)
        }
        .font(.body(13, weight: .semibold))
        .foregroundStyle(Color.brandText)
    }

    private var rangeLabel: String {
        "\(Fmt.shortDate(interval.start)) – \(Fmt.shortDate(interval.end.addingTimeInterval(-1)))"
    }

    private func totals(_ s: WeeklyMuscleVolume.Summary) -> some View {
        HStack(alignment: .lastTextBaseline, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(Fmt.int(Int(s.totalTonnageKg.rounded()))) kg")
                    .font(.display(24)).monospacedDigit().foregroundStyle(Color.appForeground)
                Text("movidos").font(.body(11)).foregroundStyle(Color.mutedForeground)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("\(s.workSets)")
                    .font(.display(24)).monospacedDigit().foregroundStyle(Color.appForeground)
                Text("series").font(.body(11)).foregroundStyle(Color.mutedForeground)
            }
            VStack(alignment: .leading, spacing: 2) {
                let done = self.done
                let goal = settings.training.weeklySessions
                Text("\(done)/\(goal)")
                    .font(.display(24)).monospacedDigit()
                    .foregroundStyle(done >= goal ? Color.protein : Color.appForeground)
                Text("sesiones").font(.body(11)).foregroundStyle(Color.mutedForeground)
            }
            Spacer()
        }
    }

    private func rows(_ s: WeeklyMuscleVolume.Summary) -> some View {
        let maxKg = max(s.rows.map(\.tonnageKg).max() ?? 0, 1)
        return VStack(spacing: 10) {
            ForEach(s.rows) { row in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text((settings.training.focusedMuscles.contains(row.muscle) ? "★ " : "") + row.muscle.label)
                            .font(.body(13, weight: .medium)).foregroundStyle(Color.appForeground)
                        Spacer(minLength: 8)
                        Text(row.tonnageKg > 0 ? "\(Fmt.int(Int(row.tonnageKg.rounded()))) kg" : "corporal")
                            .font(.body(13)).monospacedDigit().foregroundStyle(Color.appForeground)
                        Text("\(Fmt.decimal(row.effectiveSets)) ser.")
                            .font(.body(12)).monospacedDigit()
                            .foregroundStyle(setsColor(row.effectiveSets))
                            .frame(minWidth: 52, alignment: .trailing)
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.muted)
                            Capsule().fill(Color.brand)
                                .frame(width: max(4, geo.size.width * row.tonnageKg / maxKg))
                        }
                    }
                    .frame(height: 6)
                }
            }
        }
    }

    /// Series de la semana de cada grupo frente a su rango.
    private func groupList(_ g: [WeeklyMuscleVolume.GroupRow]) -> some View {
        VStack(spacing: 8) {
            ForEach(g) { row in
                HStack(spacing: 10) {
                    Text(row.group.name).font(.body(13, weight: .medium)).foregroundStyle(Color.appForeground)
                        .frame(width: 128, alignment: .leading)
                    GeometryReader { geo in
                        let hi = row.group.range.upperBound * 1.25
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.muted)
                            // Franja del rango.
                            Capsule().fill(Color.protein.opacity(0.18))
                                .frame(width: geo.size.width * (row.group.range.upperBound - row.group.range.lowerBound) / hi)
                                .offset(x: geo.size.width * row.group.range.lowerBound / hi)
                            Capsule().fill(BodyHeatmap.color(row) ?? Color.muted)
                                .frame(width: max(row.sets > 0 ? 4 : 0, geo.size.width * min(row.sets, hi) / hi))
                        }
                    }
                    .frame(height: 8)
                    Text("\(Fmt.decimal(row.sets))/\(Int(row.group.range.lowerBound))–\(Int(row.group.range.upperBound))")
                        .font(.body(12)).monospacedDigit().foregroundStyle(Color.mutedForeground)
                        .frame(width: 62, alignment: .trailing)
                }
            }
        }
    }

    private func footer(_ s: WeeklyMuscleVolume.Summary) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Una serie cuenta entera para el grupo que hace al menos la mitad del trabajo y en proporción para el resto (un press cuenta 0,4 para el tríceps). Rangos de volumen semanal de RP (Israetel) dentro de las 10-20 series de Schoenfeld 2017; la franja clara es el rango.")
                .font(.body(11)).foregroundStyle(Color.mutedForeground)
            let avoided = settings.training.avoidedMuscles
            let focusedMissing = s.untrained.filter { settings.training.focusedMuscles.contains($0) }
            let untrained = s.untrained.filter { !avoided.contains($0) }
            if !focusedMissing.isEmpty {
                Text("★ Enfocados sin trabajar: " + focusedMissing.map(\.label).joined(separator: ", "))
                    .font(.body(11, weight: .semibold)).foregroundStyle(Color.brandText)
            }
            if !untrained.isEmpty {
                Text("Sin trabajar: " + untrained.map(\.label).joined(separator: ", "))
                    .font(.body(11)).foregroundStyle(Color.carbs)
            }
            if !s.unmappedExercises.isEmpty {
                Text("Sin músculos asignados (no cuentan): " + s.unmappedExercises.joined(separator: ", "))
                    .font(.body(11)).foregroundStyle(Color.mutedForeground)
            }
        }
    }

    private func setsColor(_ sets: Double) -> Color {
        if sets > WeeklyMuscleVolume.targetSets.upperBound { return Color.carbs }
        if sets >= WeeklyMuscleVolume.targetSets.lowerBound { return Color.protein }
        return Color.mutedForeground
    }
}
