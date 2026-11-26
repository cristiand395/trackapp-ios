//
//  PresetRoutineView.swift
//  TrackApp-IOS
//
//  Rutina predefinida: bloques, ejercicios con monigote animado, series que se
//  marcan una a una (reps o aguante cronometrado), descansos con pitidos y
//  guardado final en el historial.
//

import SwiftUI
import SwiftData

struct PresetRoutineRow: View {
    let routine: PresetRoutine
    var inProgress = false

    var body: some View {
        Card {
            HStack(spacing: 12) {
                Image(systemName: routine.icon)
                    .font(.body(18))
                    .foregroundStyle(Color.brand)
                    .frame(width: 40, height: 40)
                    .background(Color.brand.opacity(0.12), in: .rect(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 2) {
                    Text(routine.name).font(.body(15, weight: .semibold))
                        .foregroundStyle(Color.appForeground)
                    Text(inProgress ? "En curso · toca para seguir" : "\(routine.minutes) min · \(routine.summary)")
                        .font(.body(12))
                        .foregroundStyle(inProgress ? Color.brandText : Color.mutedForeground)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Color.mutedForeground)
            }
        }
    }
}

struct PresetRoutineView: View {
    @Bindable var session: RoutineSession
    @Environment(\.modelContext) private var context
    @State private var confirmReset = false

    private var routine: PresetRoutine { session.routine }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Metrics.sectionSpacing) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(routine.summary)
                        .font(.body(15)).foregroundStyle(Color.appForeground)
                    HStack(spacing: 6) {
                        Pill(text: "\(routine.minutes) min", systemImage: "timer")
                        Pill(text: routine.frequency, systemImage: "calendar", color: .protein)
                    }
                    Label(routine.equipment, systemImage: "dumbbell")
                        .font(.body(12)).foregroundStyle(Color.mutedForeground)
                }

                ForEach(routine.blocks) { block in
                    SectionHeader(block.title)
                    if let note = block.note {
                        Text(note).font(.body(12)).foregroundStyle(Color.mutedForeground)
                    }
                    ForEach(block.exercises) { ExerciseCard(exercise: $0, session: session) }
                }

                if session.hasLogs {
                    Button {
                        Task { await session.finish(context: context) }
                    } label: {
                        Label(session.isSaving ? "Guardando…" : "Terminar y guardar", systemImage: "flag.checkered")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(session.isSaving)
                }

                SectionHeader("Reglas")
                Card { bulletList(routine.rules) }
            }
            .frame(maxWidth: Metrics.contentMaxWidth)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, Metrics.hPadding)
            .padding(.vertical, 20)
        }
        .screenBackground()
        .navigationTitle(routine.name)
        .toolbar {
            if session.hasLogs || session.timer != nil {
                Button("Reiniciar") { confirmReset = true }
            }
        }
        .confirmationDialog("¿Borrar las series marcadas sin guardar?", isPresented: $confirmReset,
                            titleVisibility: .visible) {
            Button("Borrar", role: .destructive) { session.reset() }
        }
        .alert("Entrenamiento terminado",
               isPresented: Binding(get: { session.finishMessage != nil },
                                    set: { if !$0 { session.finishMessage = nil } })) {
            Button("OK") { session.finishMessage = nil }
        } message: {
            Text(session.finishMessage ?? "")
        }
        .safeAreaInset(edge: .bottom) {
            if let t = session.timer { TimerBar(timer: t, session: session) }
        }
        .animation(.snappy, value: session.timer)
        .task(id: session.timer?.id) { await session.run(context: context) }
        .task { session.loadLastWeights(context: context) }
        // Pantalla encendida y audio listo mientras entrenas: si no, los pitidos no llegan.
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            Beeper.activate()
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            Beeper.deactivate()
        }
    }

    private func bulletList(_ items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(items, id: \.self) { item in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("•").foregroundStyle(Color.brand)
                    Text(item).font(.body(13)).foregroundStyle(Color.appForeground)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

// MARK: - Barra del cronómetro

private struct TimerBar: View {
    let timer: RoutineSession.PhaseTimer
    let session: RoutineSession
    @Environment(\.modelContext) private var context

    private var info: (title: String, detail: String, action: String, tint: Color) {
        let name = { (id: String) in session.routine.exercise(id)?.name ?? "" }
        switch timer.phase {
        case .prepare(let id): return ("Prepárate", name(id), "Saltar", .carbs)
        case .work(let id, let side):
            let perSide = session.routine.exercise(id)?.perSide == true
            return (perSide ? "Lado \(side) de 2" : "Aguanta", name(id), "Terminar", .brand)
        case .switchSide(let id): return ("Cambia de lado", name(id), "Saltar", .carbs)
        case .rest(let next): return ("Descanso", "Siguiente: \(next)", "Saltar", .protein)
        }
    }

    var body: some View {
        let info = self.info
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(info.title).font(.body(13, weight: .semibold)).foregroundStyle(info.tint)
                    Text(timerInterval: timer.start...timer.end, countsDown: true)
                        .font(.display(34)).monospacedDigit()
                        .foregroundStyle(Color.appForeground)
                    Text(info.detail).font(.body(12)).foregroundStyle(Color.mutedForeground)
                        .lineLimit(1)
                }
                Spacer()
                Button { session.skip(context: context) } label: {
                    Text(info.action).padding(.horizontal, 18)
                }
                .buttonStyle(SecondaryButtonStyle())
                .fixedSize()
            }
            ProgressView(timerInterval: timer.start...timer.end, countsDown: true) { EmptyView() } currentValueLabel: { EmptyView() }
                .tint(info.tint)
        }
        .padding(16)
        .background(.regularMaterial, in: .rect(cornerRadius: Radius.card))
        .padding(.horizontal, Metrics.hPadding)
        .padding(.bottom, 8)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

// MARK: - Tarjeta de ejercicio

private struct ExerciseCard: View {
    let exercise: PresetRoutine.Exercise
    let session: RoutineSession
    @Environment(\.modelContext) private var context

    private var logs: [SetLog] { session.done(exercise) }
    private var finished: Bool { session.isFinished(exercise) }
    private var isTimed: Bool {
        if case .seconds = exercise.target { return true }
        return false
    }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                StickFigureView(figure: exercise.figure)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                    .background(Color.muted.opacity(0.5), in: .rect(cornerRadius: Radius.base))

                Text(exercise.name).font(.body(16, weight: .semibold))
                    .foregroundStyle(Color.appForeground)
                HStack(spacing: 6) {
                    Pill(text: exercise.dose)
                    if exercise.restSeconds > 0 {
                        Pill(text: "descanso \(exercise.restSeconds) s", systemImage: "pause", color: .mutedForeground)
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(exercise.cues.enumerated()), id: \.offset) { i, cue in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("\(i + 1)").font(.body(12, weight: .semibold))
                                .foregroundStyle(Color.brandText)
                            Text(cue).font(.body(13)).foregroundStyle(Color.appForeground)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                Text(exercise.why).font(.body(12)).foregroundStyle(Color.mutedForeground)
                if let swap = exercise.swap {
                    Label(swap, systemImage: "arrow.triangle.swap")
                        .font(.body(12)).foregroundStyle(Color.brandText)
                }

                Divider().overlay(Color.hairline)
                setRow
                if !finished { controls }
            }
        }
    }

    /// Un círculo por serie con lo que hiciste debajo. Tocar la última hecha la deshace.
    private var setRow: some View {
        HStack(spacing: 14) {
            ForEach(0..<exercise.sets, id: \.self) { i in
                let log = i < logs.count ? logs[i] : nil
                Button {
                    if i == logs.count - 1 { session.undoLast(exercise) }
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: log == nil ? "circle" : "checkmark.circle.fill")
                            .font(.body(24))
                            .foregroundStyle(log == nil ? Color.mutedForeground : Color.protein)
                        Text(log.map(label) ?? "Serie \(i + 1)")
                            .font(.body(11, weight: log == nil ? .regular : .semibold))
                            .foregroundStyle(log == nil ? Color.mutedForeground : Color.appForeground)
                        if let kg = log?.weightKg {
                            Text("\(Fmt.grams(kg)) kg").font(.body(11)).foregroundStyle(Color.mutedForeground)
                        }
                    }
                    .frame(minWidth: Metrics.minHitTarget, minHeight: Metrics.minHitTarget)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(log.map { "Serie \(i + 1): \(label($0)). Toca para deshacer" } ?? "Serie \(i + 1), pendiente")
            }
            Spacer(minLength: 0)
            if finished {
                Label("Listo", systemImage: "checkmark").font(.body(14, weight: .semibold))
                    .foregroundStyle(Color.protein)
            }
        }
    }

    private func label(_ log: SetLog) -> String {
        if let s = log.seconds { return "\(s) s" }
        if let r = log.reps { return exercise.perSide ? "\(r)/\(exercise.sideName)" : "\(r) rep" }
        return "Hecha"
    }

    /// Selector de reps (o segundos de aguante), de kg si lleva peso, y el botón de la serie.
    @ViewBuilder private var controls: some View {
        let value = session.value(exercise)
        let step = isTimed ? 5 : 1
        let unit = isTimed ? "s" : (exercise.perSide ? "por \(exercise.sideName)" : "rep")
        let amount = stepper("\(value)", unit: unit, canDecrease: value - step >= step,
                             decrease: { session.picked[exercise.id] = value - step },
                             increase: { session.picked[exercise.id] = value + step })
        if exercise.usesWeight {
            // No caben dos selectores y el botón en una fila: el botón baja.
            let kg = session.weight(exercise)
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    amount
                    stepper(Fmt.grams(kg), unit: "kg", canDecrease: kg >= 2.5,
                            decrease: { session.pickedWeight[exercise.id] = kg - 2.5 },
                            increase: { session.pickedWeight[exercise.id] = kg + 2.5 })
                }
                actionButton
            }
        } else {
            HStack(spacing: 10) { amount; Spacer(minLength: 0); actionButton }
        }
    }

    private func stepper(_ text: String, unit: String, canDecrease: Bool,
                         decrease: @escaping () -> Void, increase: @escaping () -> Void) -> some View {
        HStack(spacing: 0) {
            stepButton("minus", enabled: canDecrease, action: decrease)
            VStack(spacing: 0) {
                Text(text).font(.body(20, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(Color.appForeground)
                Text(unit).font(.body(10)).foregroundStyle(Color.mutedForeground)
            }
            .frame(minWidth: 52)
            stepButton("plus", enabled: true, action: increase)
        }
        .background(Color.muted, in: .capsule)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(text) \(unit)")
        .accessibilityAdjustableAction { dir in
            if dir == .increment { increase() } else if canDecrease { decrease() }
        }
    }

    private var actionButton: some View {
        Button {
            if isTimed { session.startTimed(exercise) } else { session.logReps(exercise, context: context) }
        } label: {
            Label(isTimed ? "Empezar" : "Hecho", systemImage: isTimed ? "play.fill" : "checkmark.circle")
                .padding(.horizontal, 18)
        }
        .buttonStyle(PrimaryButtonStyle())
        .fixedSize(horizontal: !exercise.usesWeight, vertical: false)
        .disabled(isTimed && session.isTiming)
    }

    private func stepButton(_ icon: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.body(14, weight: .bold))
                .frame(width: Metrics.minHitTarget, height: Metrics.minHitTarget)
        }
        .buttonStyle(.plain)
        .foregroundStyle(enabled ? Color.appForeground : Color.mutedForeground.opacity(0.4))
        .disabled(!enabled)
    }
}

#Preview {
    NavigationStack { PresetRoutineView(session: RoutineSession(routine: .coreHome)) }
}
