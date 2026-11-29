//
//  SetTable.swift
//  TrackApp-IOS
//
//  Tabla de series de un ejercicio: SERIE | REPETICIONES | KG (| SEG), una fila
//  por serie con celdas grandes. La fila seleccionada se resalta; tocar el número
//  abre las opciones de la serie (calentamiento, tempo, bajada, descanso, borrar).
//  Incluye el chip de descanso con cuenta atrás.
//

import SwiftUI

struct SetTable: View {
    @Bindable var draft: WorkoutDraft
    let entry: DraftExercise
    @Binding var selected: UUID?
    @Binding var editing: Editing?
    /// Objetivo de hoy: rellena los huecos vacíos como pista.
    var target: ExerciseProgression.Target? = nil
    /// Series de trabajo anteriores de este ejercicio, para marcar récords.
    var prior: [ExerciseRecords.Point] = []

    struct Editing: Identifiable {
        let entryID: UUID
        let setID: UUID
        let number: Int
        var id: UUID { setID }
    }

    private var showsHold: Bool { entry.kind != .pesas }
    private var kgTitle: String {
        if entry.kind == .calistenia { return "LASTRE\nKG" }
        return entry.equipment == .mancuernas || entry.equipment == .kettlebell ? "KG\nPOR PESA" : "KG"
    }
    private var activeID: UUID? { selected ?? entry.sets.last?.id }

    var body: some View {
        VStack(spacing: 12) {
            header
            ForEach(Array(entry.sets.enumerated()), id: \.element.id) { i, s in
                row(i, s)
            }
        }
    }

    private var header: some View {
        HStack(alignment: .bottom, spacing: 12) {
            Text("SERIE").frame(width: 56)
            Text("REPETICIONES").frame(maxWidth: .infinity)
            Text(kgTitle).frame(maxWidth: .infinity)
            if showsHold { Text("SEG").frame(maxWidth: .infinity) }
        }
        .font(.body(12, weight: .medium)).tracking(0.4)
        .multilineTextAlignment(.center)
        .foregroundStyle(Color.mutedForeground)
    }

    /// Récords que bate la serie `i` frente al historial y a las series anteriores de hoy.
    private func records(_ i: Int, _ s: DraftSet) -> [ExerciseRecords.Kind] {
        guard !s.isWarmup, let reps = s.reps, reps > 0 else { return [] }
        let earlier = entry.sets[..<i].filter { !$0.isWarmup }.compactMap { d -> ExerciseRecords.Point? in
            guard let r = d.reps, r > 0 else { return nil }
            return ExerciseRecords.Point(weightKg: d.weightKg ?? 0, reps: r)
        }
        return ExerciseRecords.records(.init(weightKg: s.weightKg ?? 0, reps: reps), against: prior + earlier)
    }

    private func row(_ i: Int, _ s: DraftSet) -> some View {
        let active = s.id == activeID
        // Las de calentamiento no cuentan: la primera efectiva es la 1.
        let workIndex = entry.sets[..<i].filter { !$0.isWarmup }.count
        let number = workIndex + 1
        let trophies = records(i, s)
        let repsHint = s.style != .normal || entry.sets.contains(where: { $0.style != .normal }) ? "fallo" : target?.reps.map { $0.lowerBound == $0.upperBound ? "\($0.lowerBound)" : "\($0.lowerBound)-\($0.upperBound)" }
        let kgHint = target?.weight(forSet: workIndex).map(PlateCalculator.kg)
        let holdHint = target?.holdSeconds.map(String.init)
        return HStack(spacing: 12) {
            Button {
                selected = s.id
                editing = Editing(entryID: entry.id, setID: s.id, number: number)
            } label: {
                VStack(spacing: 1) {
                    Text(s.isWarmup ? "C" : "\(number)")
                        .font(.body(17, weight: .semibold))
                    if !trophies.isEmpty {
                        Image(systemName: "trophy.fill").font(.body(10)).foregroundStyle(Color.carbs)
                    } else if s.style != .normal {
                        Text(s.style.short).font(.body(8, weight: .bold)).foregroundStyle(Color.brandText)
                    } else if let rir = s.rir {
                        Text("RIR \(rir == 4 ? "4+" : "\(rir)")").font(.body(8, weight: .bold))
                            .foregroundStyle(RIRPicker.color(rir))
                    } else if s.tempo != nil || s.eccentricMode != .normal || s.restSeconds != nil {
                        Circle().fill(Color.brand).frame(width: 5, height: 5).padding(.top, 3)
                    }
                }
                .foregroundStyle(s.isWarmup ? Color.carbs : Color.appForeground)
                .frame(width: 56, height: 56)
                .background(Color.card, in: .rect(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(active ? Color.hairline : .clear, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(trophies.isEmpty ? "Serie \(number)" : "Serie \(number), récord: " + trophies.map(\.label).joined(separator: ", "))

            cell(BigNumberField(label: "", decimal: false, value: intBinding(s.id, \.reps),
                                placeholder: s.isWarmup ? "–" : s.plannedReps.map(String.init) ?? repsHint ?? "–"), active: active)
            cell(BigNumberField(label: "", decimal: true, value: binding(s.id, \.weightKg),
                                placeholder: s.isWarmup ? "–" : kgHint ?? "–"), active: active)
            if showsHold {
                cell(BigNumberField(label: "", decimal: false, value: intBinding(s.id, \.holdSeconds),
                                    placeholder: s.isWarmup ? "–" : holdHint ?? "–"), active: active)
            }
        }
        .simultaneousGesture(TapGesture().onEnded { selected = s.id })
    }

    private func cell(_ field: BigNumberField, active: Bool) -> some View {
        field
            .foregroundStyle(active ? Color.appForeground : Color.mutedForeground)
            .overlay(RoundedRectangle(cornerRadius: 14)
                .strokeBorder(active ? Color.brand.opacity(0.55) : .clear, lineWidth: 1.2))
    }

    private func binding(_ id: UUID, _ kp: WritableKeyPath<DraftSet, Double?>) -> Binding<Double?> {
        Binding(get: { draft.entry(entry.id)?.sets.first { $0.id == id }?[keyPath: kp] },
                set: { v in draft.mutateSet(entry.id, id) { $0[keyPath: kp] = v } })
    }

    private func intBinding(_ id: UUID, _ kp: WritableKeyPath<DraftSet, Int?>) -> Binding<Double?> {
        Binding(get: { draft.entry(entry.id)?.sets.first { $0.id == id }?[keyPath: kp].map(Double.init) },
                set: { v in draft.mutateSet(entry.id, id) { $0[keyPath: kp] = v.map { Int($0) } } })
    }
}

// MARK: - Opciones de una serie

struct SetOptionsSheet: View {
    @Bindable var draft: WorkoutDraft
    let entryID: UUID
    let setID: UUID
    let number: Int

    @Environment(\.dismiss) private var dismiss
    @Environment(AppSettings.self) private var settings

    private var set: DraftSet? { draft.entry(entryID)?.sets.first { $0.id == setID } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Toggle(isOn: Binding(get: { set?.isWarmup ?? false },
                                         set: { v in draft.mutateSet(entryID, setID) { $0.isWarmup = v } })) {
                        Label("Serie de calentamiento", systemImage: "flame")
                            .font(.body(16, weight: .medium))
                    }
                    .tint(Color.carbs)

                    HStack(spacing: 10) {
                        TempoField(tempo: Binding(
                            get: { set?.tempo },
                            set: { v in draft.mutateSet(entryID, setID) { $0.tempo = v } }))
                        VStack(alignment: .leading, spacing: 4) {
                            Text("bajada").font(.body(12, weight: .medium)).foregroundStyle(Color.mutedForeground)
                            Picker("Bajada", selection: Binding(
                                get: { set?.eccentricMode ?? .normal },
                                set: { v in draft.mutateSet(entryID, setID) { $0.eccentricMode = v } })) {
                                ForEach(EccentricMode.allCases) { m in Text(m.label).tag(m) }
                            }
                            .labelsHidden()
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(Color.muted, in: .rect(cornerRadius: 14))
                        }
                    }

                    RestRow(planned: settings.training.restSeconds, value: Binding(
                        get: { set?.restSeconds },
                        set: { v in draft.mutateSet(entryID, setID) { $0.restSeconds = v } }))

                    Button(role: .destructive) {
                        draft.mutateEntry(entryID) { $0.sets.removeAll { $0.id == setID } }
                        dismiss()
                    } label: {
                        Label("Borrar serie", systemImage: "trash").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .foregroundStyle(Color.destructive)
                }
                .padding(.horizontal, Metrics.hPadding)
                .padding(.vertical, 16)
            }
            .background(Color.appBackground)
            .navigationTitle("Serie \(number)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Listo") { dismiss() } }
            }
        }
    }
}

// MARK: - Chip de descanso

/// "⏱ 1:30": al tocarlo cuenta atrás desde lo previsto (y sigue en +m:ss si te
/// pasas); al tocarlo otra vez para y entrega los segundos reales.
struct RestChip: View {
    let planned: Int
    var onStop: (Int) -> Void

    @State private var startedAt: Date?

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 6) {
                Image(systemName: startedAt == nil ? "stopwatch.fill" : "stop.fill")
                if let startedAt {
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        let left = planned - Int(ctx.date.timeIntervalSince(startedAt))
                        Text(left >= 0 ? clock(left) : "+" + clock(-left)).monospacedDigit()
                    }
                } else {
                    Text(clock(planned)).monospacedDigit()
                }
            }
        }
        .buttonStyle(ChipButtonStyle(selected: startedAt != nil))
    }

    private func clock(_ s: Int) -> String { String(format: "%d:%02d", s / 60, s % 60) }

    private func toggle() {
        if let startedAt {
            let secs = Int(Date().timeIntervalSince(startedAt).rounded())
            self.startedAt = nil
            if secs > 0 { onStop(secs) }
        } else {
            startedAt = Date()
        }
    }
}
