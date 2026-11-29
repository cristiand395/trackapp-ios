//
//  TrainingInsights.swift
//  TrackApp-IOS
//
//  Piezas de la pestaña Entreno que leen todo el historial: el selector del sitio
//  donde entrenas, la propuesta de semana de descarga y la pantalla de fuerza
//  (nivel por levantamiento y equilibrio estructural).
//

import SwiftData
import SwiftUI

// MARK: - Sitio activo

struct PlacePickerChip: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        let prefs = settings.training
        Menu {
            ForEach(prefs.places) { place in
                Button {
                    settings.training.activePlaceID = place.id
                } label: {
                    if place.id == prefs.activePlace?.id { Label(place.name, systemImage: "checkmark") } else { Text(place.name) }
                }
            }
        } label: {
            Label("Entreno en \(prefs.activePlace?.name ?? "–")", systemImage: "mappin.and.ellipse")
        }
        .buttonStyle(ChipButtonStyle(selected: true))
    }
}

// MARK: - Descarga

struct DeloadCard: View {
    let workouts: [Workout]
    @Environment(AppSettings.self) private var settings
    @Environment(HealthMetricsStore.self) private var health

    private var e1rmSeries: [[DeloadAdvisor.Point]] {
        let since = Date.now.addingTimeInterval(-35 * 86_400)
        var byExercise: [UUID: [DeloadAdvisor.Point]] = [:]
        for w in workouts where w.date >= since {
            var best: [UUID: Double] = [:]
            for s in w.sets where !s.isWarmup {
                guard let kg = s.weightKg, let reps = s.reps,
                      let e = ExerciseRecords.e1rm(weightKg: kg, reps: reps) else { continue }
                best[s.exerciseID] = max(best[s.exerciseID] ?? 0, e)
            }
            for (id, v) in best { byExercise[id, default: []].append(.init(date: w.date, value: v)) }
        }
        return Array(byExercise.values)
    }

    private var hrv: [DeloadAdvisor.Point] {
        health.days.values.compactMap { d in
            guard let v = d.hrvMs, let date = DayKey.date(d.date) else { return nil }
            return .init(date: date, value: v)
        }
    }

    var body: some View {
        let prefs = settings.training
        if DeloadAdvisor.isDeloadWeek(.now, deloadWeekStart: prefs.deloadWeekStart) {
            card(icon: "arrow.down.circle.fill", title: "Semana de descarga",
                 text: "Mismo peso, la mitad de series y lejos del fallo (RIR 3). Los objetivos de cada ejercicio ya lo tienen en cuenta.") {
                Button("Cancelar descarga") { settings.training.deloadWeekStart = nil }
                    .buttonStyle(ChipButtonStyle())
            }
        } else if let advice = DeloadAdvisor.advice(now: .now, everyWeeks: prefs.deloadEveryWeeks,
                                                    lastDeloadStart: prefs.deloadWeekStart,
                                                    firstWorkout: workouts.last?.date,
                                                    dismissedWeek: prefs.deloadDismissedWeek,
                                                    e1rm: e1rmSeries, hrv: hrv) {
            card(icon: "battery.25percent", title: "¿Semana de descarga?", text: advice.text) {
                HStack(spacing: 8) {
                    Button("Sí, esta semana") {
                        settings.training.deloadWeekStart = WeeklyMuscleVolume.week(containing: .now).start
                    }
                    .buttonStyle(ChipButtonStyle(selected: true))
                    Button("Ahora no") { settings.training.deloadDismissedWeek = .now }
                        .buttonStyle(ChipButtonStyle())
                }
            }
        }
    }

    private func card<A: View>(icon: String, title: String, text: String, @ViewBuilder actions: () -> A) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: icon).font(.body(16, weight: .semibold)).foregroundStyle(Color.appForeground)
            Text(text).font(.body(14)).foregroundStyle(Color.mutedForeground)
                .fixedSize(horizontal: false, vertical: true)
            actions()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.carbs.opacity(0.10), in: .rect(cornerRadius: Radius.card))
        .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Color.carbs.opacity(0.35)))
    }
}

// MARK: - Fuerza

struct StrengthView: View {
    @Query private var exercises: [GymExercise]
    @Environment(\.modelContext) private var context
    @Environment(HealthMetricsStore.self) private var health

    /// Fondos y dominadas: se mueve el cuerpo entero, así que el 1RM sale de peso + lastre.
    private static let bodyweightSeeds: Set<String> = ["fondos-paralelas", "dominadas-supinas"]

    /// Mejor 1RM estimado por seed del banco. En fondos y dominadas, el equivalente
    /// en lastre (1RM de peso corporal + lastre, menos el peso corporal).
    private func best(bodyweight: Double?) -> [String: Double] {
        let seedByID = Dictionary(exercises.compactMap { ex in ex.seedID.map { (ex.id, $0) } }, uniquingKeysWith: { a, _ in a })
        let rows = (try? context.fetch(FetchDescriptor<WorkoutSetEntry>(predicate: #Predicate { !$0.isWarmup }))) ?? []
        var out: [String: Double] = [:]
        for s in rows {
            guard let seed = seedByID[s.exerciseID], let reps = s.reps else { continue }
            let value: Double?
            if Self.bodyweightSeeds.contains(seed) {
                value = bodyweight.flatMap { bw in ExerciseRecords.e1rm(weightKg: bw + (s.weightKg ?? 0), reps: reps).map { $0 - bw } }
            } else {
                value = s.weightKg.flatMap { ExerciseRecords.e1rm(weightKg: $0, reps: reps) }
            }
            if let value { out[seed] = max(out[seed] ?? -.infinity, value) }
        }
        return out
    }

    var body: some View {
        let bw = health.latestWeighIn?.weightKg
        let best = self.best(bodyweight: bw)
        ScrollView {
            VStack(alignment: .leading, spacing: Metrics.sectionSpacing) {
                Text("Con tu mejor 1RM estimado (fórmula de Epley, series de 1 a 12 reps) y tu último peso\(bw.map { ": \(PlateCalculator.kg($0)) kg" } ?? "").")
                    .font(.body(13)).foregroundStyle(Color.mutedForeground)

                SectionHeader("Nivel por levantamiento")
                levels(best: best, bodyweight: bw)
                Text("Tablas de hombres de Strength Level (strengthlevel.com). Principiante supera al 5 % de quienes registran ese ejercicio, novato al 20 %, intermedio al 50 %, avanzado al 80 % y élite al 95 %. Mancuernas: por mancuerna.")
                    .font(.body(11)).foregroundStyle(Color.mutedForeground)

                SectionHeader("Equilibrio estructural")
                balance(best: best, bodyweight: bw)
                Text("Proporciones de Charles Poliquin. Un levantamiento flojo frente a su ancla suele ser el que limita al resto y el que más riesgo de lesión acumula. En fondos y dominadas cuenta tu peso más el lastre.")
                    .font(.body(11)).foregroundStyle(Color.mutedForeground)
            }
            .frame(maxWidth: Metrics.contentMaxWidth)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Metrics.hPadding)
            .padding(.vertical, 20)
        }
        .screenBackground()
        .navigationTitle("Fuerza")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func levels(best: [String: Double], bodyweight: Double?) -> some View {
        let rows = StrengthStandards.lifts.compactMap { lift -> (StrengthStandards.Lift, Double)? in
            lift.seeds.lazy.compactMap { best[$0] }.first.map { (lift, $0) }
        }
        Card(padding: 0) {
            VStack(spacing: 0) {
                if bodyweight == nil {
                    note("Pésate (Salud) para calcular tu nivel.")
                } else if rows.isEmpty {
                    note("Aún no hay series de sentadilla, banca, peso muerto, press, remo o curl con las que estimar tu 1RM.")
                }
                ForEach(Array(rows.enumerated()), id: \.element.0.id) { i, row in
                    if let bw = bodyweight, let g = StrengthStandards.grade(oneRM: row.1, bodyweight: bw, lift: row.0) {
                        levelRow(row.0, oneRM: row.1, grade: g)
                        if i < rows.count - 1 { Divider().overlay(Color.hairline) }
                    }
                }
                let missing = StrengthStandards.lifts.filter { l in !rows.contains { $0.0.id == l.id } }.map(\.name)
                if !missing.isEmpty, !rows.isEmpty {
                    Divider().overlay(Color.hairline)
                    note("Sin datos: " + missing.joined(separator: ", ") + ".")
                }
            }
        }
    }

    private func levelRow(_ lift: StrengthStandards.Lift, oneRM: Double, grade: StrengthStandards.Grade) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(lift.name).font(.body(15, weight: .semibold)).foregroundStyle(Color.appForeground)
                Spacer()
                Text(grade.level?.label ?? "Por debajo de principiante")
                    .font(.body(13, weight: .semibold)).foregroundStyle(Color.brandText)
            }
            HStack(spacing: 3) {
                ForEach(StrengthStandards.Level.allCases, id: \.self) { l in
                    Capsule().fill((grade.level ?? .principiante) >= l && grade.level != nil ? Color.brand : Color.muted)
                        .frame(height: 6)
                }
            }
            Text("1RM \(PlateCalculator.kg(oneRM.rounded()))\(lift.perDumbbell ? " por mancuerna" : "") kg · \(Fmt.decimal(grade.ratio, places: 2)) × tu peso"
                 + (grade.nextLevelKg.map { " · faltan \(PlateCalculator.kg($0.rounded())) kg para el siguiente nivel" } ?? ""))
                .font(.body(12)).foregroundStyle(Color.mutedForeground)
        }
        .padding(14)
    }

    @ViewBuilder
    private func balance(best: [String: Double], bodyweight: Double?) -> some View {
        let rows = StrengthStandards.balance(best1RM: best, bodyweight: bodyweight)
        Card(padding: 0) {
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { i, r in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: icon(r.status)).foregroundStyle(color(r.status))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.name).font(.body(14, weight: .semibold)).foregroundStyle(Color.appForeground)
                            Text("Objetivo \(Int(r.targetPct)) % de \(r.anchorName ?? "")")
                                .font(.body(12)).foregroundStyle(Color.mutedForeground)
                        }
                        Spacer()
                        Text(r.actualPct.map { "\(Int($0.rounded())) %" } ?? "sin datos")
                            .font(.body(14, weight: .semibold)).monospacedDigit().foregroundStyle(color(r.status))
                    }
                    .padding(14)
                    if i < rows.count - 1 { Divider().overlay(Color.hairline) }
                }
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.body(13)).foregroundStyle(Color.mutedForeground)
            .frame(maxWidth: .infinity, alignment: .leading).padding(14)
    }

    private func icon(_ s: StrengthStandards.Status) -> String {
        switch s {
        case .balanced: "checkmark.circle.fill"
        case .borderline: "exclamationmark.circle.fill"
        case .weak: "arrow.down.circle.fill"
        case .noData: "circle.dashed"
        }
    }

    private func color(_ s: StrengthStandards.Status) -> Color {
        switch s {
        case .balanced: Color.protein
        case .borderline: Color.carbs
        case .weak: Color.destructive
        case .noData: Color.mutedForeground
        }
    }
}
