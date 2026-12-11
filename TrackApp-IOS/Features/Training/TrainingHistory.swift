//
//  TrainingHistory.swift
//  TrackApp-IOS
//
//  Lecturas del historial de un ejercicio para el motor de progresión, los récords
//  y la línea «Última vez». Convierte las series de SwiftData en los tipos puros
//  de Domain/. Y la tarjeta «Hoy» que enseña el objetivo y por qué.
//

import SwiftData
import SwiftUI

enum TrainingHistory {
    /// Series de trabajo del ejercicio agrupadas por sesión, de la más antigua a la más reciente.
    /// `before`: solo sesiones anteriores a esa fecha (al corregir un entreno pasado).
    @MainActor
    /// Sesiones de un ejercicio con el entreno del que salen (la ficha de RM borra tomas de marcas).
    static func sessionsWithWorkouts(exerciseID: UUID, context: ModelContext, before: Date? = nil, limit: Int = 600)
        -> [(workout: Workout, session: ExerciseProgression.Session)] {
        var d = FetchDescriptor<WorkoutSetEntry>(
            predicate: #Predicate { $0.exerciseID == exerciseID && !$0.isWarmup },
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        d.fetchLimit = limit
        var groups: [PersistentIdentifier: (workout: Workout, sets: [WorkoutSetEntry])] = [:]
        for row in (try? context.fetch(d)) ?? [] {
            guard let w = row.workout, before.map({ w.date < $0 }) ?? true else { continue }
            groups[w.persistentModelID, default: (w, [])].sets.append(row)
        }
        return groups.values.sorted { $0.workout.date < $1.workout.date }.map { g in
            (g.workout, ExerciseProgression.Session(date: g.workout.date, sets: g.sets.sorted { $0.order < $1.order }.map(record),
                                                    isTest: g.workout.kind == .marcas))
        }
    }

    static func sessions(exerciseID: UUID, context: ModelContext, before: Date? = nil,
                         limit: Int = 600) -> [ExerciseProgression.Session] {
        sessionsWithWorkouts(exerciseID: exerciseID, context: context, before: before, limit: limit).map(\.session)
    }

    /// Objetivo de hoy (el de la tarjeta «Hoy» y el que se manda al reloj).
    /// `sets`: series de la rutina guardada; nil = las de Ajustes.
    static func target(sessions: [ExerciseProgression.Session], sets: Int? = nil, grid: [Double]?,
                       increment: Double, prefs: TrainingPreferences) -> ExerciseProgression.Target {
        let holds = sessions.last.map { s in s.sets.allSatisfy { ($0.reps ?? 0) == 0 && $0.holdSeconds != nil } } ?? false
        let range = holds ? 20...60 : prefs.defaultRepRange
        return ExerciseProgression.next(
            history: sessions.filter { !$0.isTest },
            rule: .init(repMin: range.lowerBound, repMax: range.upperBound, sets: sets ?? prefs.setsPerExercise),
            grid: grid, increment: increment,
            deloadWeek: DeloadAdvisor.isDeloadWeek(.now, deloadWeekStart: prefs.deloadWeekStart))
    }

    static func record(_ s: WorkoutSetEntry) -> ExerciseProgression.SetRecord {
        .init(weightKg: s.weightKg, reps: s.reps, holdSeconds: s.holdSeconds, rir: s.rir, style: s.setStyle)
    }

    /// Ejercicios del banco del escalón siguiente de su escalera de habilidad;
    /// primero los que se pueden hacer en el sitio.
    static func nextStep(seedID: String?, bank: [GymExercise], place: GymPlace?) -> [GymExercise] {
        guard let seedID else { return [] }
        let next = SkillLadder.nextStep(after: seedID).compactMap { s in bank.first { $0.seedID == s } }
        let here = next.filter { place?.allows($0.equipment, extra: $0.extraEquipment) ?? true }
        return here.isEmpty ? next : here
    }

    /// Series con reps, en el formato de los récords (0 kg = corporal).
    static func points(_ sets: [ExerciseProgression.SetRecord]) -> [ExerciseRecords.Point] {
        sets.compactMap { s in
            guard let r = s.reps, r > 0 else { return nil }
            return ExerciseRecords.Point(weightKg: s.weightKg ?? 0, reps: r)
        }
    }

    /// «3 × 10 · 5 kg · RIR 2/1/0», «12, 10, 9 · 10 kg», «10 kg × 8 · 5 kg × 12, 12».
    static func summary(_ sets: [ExerciseProgression.SetRecord]) -> String {
        let reps = sets.filter { ($0.reps ?? 0) > 0 }
        if reps.isEmpty {
            let holds = sets.compactMap(\.holdSeconds)
            return holds.isEmpty ? "sin datos" : holds.map { "\($0) s" }.joined(separator: ", ")
        }
        var parts: [String] = []
        var i = 0
        while i < reps.count {
            let w = reps[i].weightKg
            var j = i
            while j < reps.count, reps[j].weightKg == w { j += 1 }
            let chunk = reps[i..<j].compactMap(\.reps)
            let repText = Set(chunk).count == 1 && chunk.count > 1 ? "\(chunk.count) × \(chunk[0])"
                : chunk.map(String.init).joined(separator: ", ")
            parts.append(w.map { "\(repText) con \(ExerciseProgression.kg($0)) kg" } ?? "\(repText) sin peso")
            i = j
        }
        let rirs = reps.compactMap(\.rir)
        let style = reps.first { $0.style != .normal }?.style
        return (style.map { $0.label + ": " } ?? "") + parts.joined(separator: " · ")
            + (rirs.isEmpty ? "" : " · RIR " + rirs.map(String.init).joined(separator: "/"))
    }
}

/// La sesión anterior (tocar abre el historial) y el objetivo de hoy en una línea.
struct TodayTargetCard: View {
    let target: ExerciseProgression.Target
    let last: ExerciseProgression.Session?
    var placeName: String?
    /// Se apunta peso. Sin peso (corporal), la primera vez no hay peso que elegir.
    var withWeight = true
    /// Variantes del escalón siguiente, cuando el objetivo pide algo más difícil.
    var nextStep: [GymExercise] = []
    var onApply: (() -> Void)?
    /// Cambia el ejercicio de la sesión por la variante elegida.
    var onSwitch: ((GymExercise) -> Void)?
    /// Abre el historial del ejercicio.
    var onHistory: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let last {
                Button { onHistory?() } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "clock.arrow.circlepath").foregroundStyle(Color.mutedForeground)
                        (Text("Anterior (\(Fmt.shortDate(last.date))): ").foregroundStyle(Color.mutedForeground)
                            + Text(TrainingHistory.summary(last.sets)).foregroundStyle(Color.appForeground))
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        if onHistory != nil {
                            Image(systemName: "chevron.right").font(.body(12, weight: .semibold))
                                .foregroundStyle(Color.mutedForeground)
                        }
                    }
                    .font(.body(14))
                    .fixedSize(horizontal: false, vertical: true)
                }
                .buttonStyle(.plain)
                .disabled(onHistory == nil)
            }
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: icon).font(.body(16, weight: .semibold)).foregroundStyle(tint)
                    .frame(width: 22)
                Text(headline).font(.body(16, weight: .semibold)).foregroundStyle(Color.appForeground)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .accessibilityHint(target.reason)
            if target.kind == .harder, !nextStep.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "stairs").foregroundStyle(Color.destructive)
                    Text("Siguiente escalón: ").foregroundStyle(Color.mutedForeground)
                        + Text(nextStep.map(\.name).joined(separator: " o ")).foregroundStyle(Color.appForeground)
                }
                .font(.body(14))
                .fixedSize(horizontal: false, vertical: true)
                if let onSwitch {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(nextStep) { ex in
                                Button { onSwitch(ex) } label: {
                                    Label("Cambiar a \(ex.name)", systemImage: "arrow.up.right")
                                }
                                .buttonStyle(ChipButtonStyle())
                            }
                        }
                    }
                    .scrollClipDisabled()
                }
            }
            if let onApply {
                Button(action: onApply) {
                    Label(target.method == .normal ? "Rellenar series" : "Montar \(target.method.label.lowercased())",
                          systemImage: "wand.and.stars")
                }
                .buttonStyle(ChipButtonStyle(selected: true))
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.card, in: .rect(cornerRadius: Radius.base))
        .overlay(RoundedRectangle(cornerRadius: Radius.base).strokeBorder(tint.opacity(0.35)))
    }

    private var headline: String {
        let kg = ExerciseProgression.kg
        let reps = target.reps.map { $0.lowerBound == $0.upperBound ? "\($0.lowerBound)" : "\($0.lowerBound)-\($0.upperBound)" }
        var text = "Hoy: "
        if let hold = target.holdSeconds {
            text += "\(target.sets) × \(hold) s"
        } else if target.method != .normal {
            text += target.method.label + (target.weightKg.map { " con \(kg($0)) kg" } ?? "")
        } else if let heavy = target.heavySets, let light = target.lightWeightKg, let w = target.weightKg {
            text += "\(heavy) × \(reps ?? "") con \(kg(w)) kg y \(target.sets - heavy) con \(kg(light)) kg"
        } else if let w = target.weightKg {
            text += "\(target.sets) × \(reps ?? "") con \(kg(w)) kg"
        } else {
            text += "\(target.sets) × \(reps ?? "")" + (target.kind == .first && withWeight ? " (elige el peso)" : " sin peso")
        }
        if let placeName, target.weightKg != nil { text += " · \(placeName)" }
        return text
    }

    private var icon: String {
        switch target.kind {
        case .first: "sparkles"
        case .increase, .addHeavySet: "arrow.up.circle.fill"
        case .hold: "equal.circle.fill"
        case .deload, .deloadWeek: "arrow.down.circle.fill"
        case .harder: "flame.fill"
        }
    }

    private var tint: Color {
        switch target.kind {
        case .increase, .addHeavySet: Color.protein
        case .deload, .deloadWeek: Color.carbs
        case .harder: Color.destructive
        default: Color.brand
        }
    }
}

/// Reps en reserva de una serie con un toque, con su explicación.
struct RIRPicker: View {
    let number: Int
    @Binding var rir: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("¿Cuántas te quedaban en la serie \(number)?")
                .font(.body(14, weight: .medium)).foregroundStyle(Color.appForeground)
            HStack(spacing: 8) {
                ForEach(0...4, id: \.self) { v in
                    Button { rir = rir == v ? nil : v } label: {
                        Text(v == 4 ? "4+" : "\(v)")
                            .font(.body(16, weight: .semibold)).monospacedDigit()
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .foregroundStyle(rir == v ? Color.white : Self.color(v))
                            .background(rir == v ? Self.color(v) : Self.color(v).opacity(0.12), in: .rect(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                }
            }
            if let rir {
                Text(Self.meaning(rir)).font(.body(12)).foregroundStyle(Color.mutedForeground)
            }
        }
        .sensoryFeedback(.selection, trigger: rir)
    }

    static func color(_ v: Int) -> Color {
        switch v {
        case 0: Color.destructive
        case 1, 2: Color.protein
        case 3: Color.carbs
        default: Color.mutedForeground
        }
    }

    static func meaning(_ v: Int) -> String {
        switch v {
        case 0: "Al fallo: no salía otra. Úsalo poco, sobre todo en básicos."
        case 1: "Quedaba 1: cerca del fallo, la zona que más hace crecer."
        case 2: "Quedaban 2: buen estímulo y fatiga controlada."
        case 3: "Quedaban 3: algo lejos; vale en calentamiento o descarga."
        default: "4 o más: demasiado fácil para crecer. Sube reps o peso."
        }
    }
}
