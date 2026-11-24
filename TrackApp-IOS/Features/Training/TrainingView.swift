//
//  TrainingView.swift
//  TrackApp-IOS
//
//  Pestaña "Entreno": pasos, registro de sesión (resumen por texto con IA, manual
//  o repetir última), historial y banco de ejercicios propio.
//

import SwiftUI
import SwiftData

struct TrainingView: View {
    @Environment(\.modelContext) private var context
    @Environment(HealthMetricsStore.self) private var health

    @Query(sort: \Workout.date, order: .reverse) private var workouts: [Workout]
    @Query private var exercises: [GymExercise]

    /// Sube al guardar una sesión: vacía el texto del resumen.
    @State private var summaryResets = 0
    @State private var isAnalyzing = false
    @State private var errorMessage: String?
    @State private var draft: WorkoutDraft?
    @State private var selectedWorkout: Workout?
    /// Rutinas en curso: viven aquí para no perder las series al salir de la pantalla.
    @State private var routineSessions = Dictionary(uniqueKeysWithValues:
        PresetRoutine.all.map { ($0.id, RoutineSession(routine: $0)) })

    /// Objetivo de pasos para la recomposición (palanca NEAT).
    private let stepsTarget = 8000

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Metrics.sectionSpacing) {
                header
                stepsCard

                SectionHeader("Registrar sesión")
                SummaryCard(isAnalyzing: isAnalyzing, resetToken: summaryResets, onAnalyze: analyzeSummary)
                actionButtons

                if let errorMessage {
                    Text(errorMessage)
                        .font(.body(13))
                        .foregroundStyle(Color.destructive)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(Color.destructive.opacity(0.10), in: .rect(cornerRadius: Radius.base))
                }

                SectionHeader("Rutinas")
                ForEach(PresetRoutine.all) { r in
                    if let session = routineSessions[r.id] {
                        NavigationLink { PresetRoutineView(session: session) } label: {
                            PresetRoutineRow(routine: r, inProgress: session.hasLogs || session.timer != nil)
                        }
                        .buttonStyle(.plain)
                    }
                }

                if !workouts.isEmpty {
                    SectionHeader("Semana por músculo")
                    WeeklyMuscleCard(workouts: workouts, exercises: exercises)

                    SectionHeader("Historial")
                    historyList
                }

                SectionHeader("Mi banco")
                bankLink
            }
            .frame(maxWidth: Metrics.contentMaxWidth)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, Metrics.hPadding)
            .padding(.vertical, 20)
        }
        .screenBackground()
        .scrollDismissesKeyboard(.interactively)
        .keyboardDoneToolbar()
        .sheet(item: $draft) { d in
            WorkoutPreviewSheet(draft: d,
                                onSaved: {
                                    draft = nil
                                    summaryResets += 1
                                },
                                onDiscard: { draft = nil })
        }
        .sheet(item: $selectedWorkout) { w in
            WorkoutDetailSheet(workout: w,
                               onRepeat: {
                                   selectedWorkout = nil
                                   draft = WorkoutDraft.repeating(w, context: context)
                               },
                               onDeleted: { selectedWorkout = nil })
        }
    }

    // MARK: - Header + pasos

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 6) {
                Text("ENTRENO")
                    .font(.body(12, weight: .medium)).tracking(1.2)
                    .foregroundStyle(Color.mutedForeground)
                Text("Fuerza y movimiento")
                    .font(.display(30))
                    .foregroundStyle(Color.appForeground)
            }
            Spacer()
            NavigationLink { TrainingSettingsView() } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.body(17, weight: .semibold))
                    .foregroundStyle(Color.appForeground)
                    .frame(width: 44, height: 44)
                    .background(Color.card, in: .circle)
            }
            .accessibilityLabel("Ajustes del entrenamiento")
        }
    }

    private var stepsCard: some View {
        let today = health.stepsToday() ?? 0
        let avg = health.avgSteps7d()
        let progress = min(1, Double(today) / Double(stepsTarget))
        return Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Pasos hoy", systemImage: "figure.walk")
                        .font(.body(13, weight: .medium))
                        .foregroundStyle(Color.mutedForeground)
                    Spacer()
                    if let avg {
                        Text("media 7d: \(Fmt.int(avg))")
                            .font(.body(12)).foregroundStyle(Color.mutedForeground)
                    }
                }
                HStack(alignment: .lastTextBaseline, spacing: 6) {
                    Text(Fmt.int(today))
                        .font(.display(28)).monospacedDigit()
                        .foregroundStyle(progress >= 1 ? Color.protein : Color.appForeground)
                    Text("/ \(Fmt.int(stepsTarget))")
                        .font(.body(14)).foregroundStyle(Color.mutedForeground)
                }
                ProgressView(value: progress)
                    .tint(progress >= 1 ? Color.protein : Color.brand)
                Text("El NEAT (pasos) es tu palanca nº1 para que lo que ganes sea magro.")
                    .font(.body(11)).foregroundStyle(Color.mutedForeground)
            }
        }
    }

    // MARK: - Registro

    private var actionButtons: some View {
        HStack(spacing: 10) {
            Button {
                draft = WorkoutDraft(name: "Entreno", kind: .fuerza)
            } label: {
                Label("Manual", systemImage: "plus")
            }
            .buttonStyle(SecondaryButtonStyle())

            if let last = workouts.first(where: { !($0.isFromWatch && $0.sets.isEmpty) }) {
                Button {
                    draft = WorkoutDraft.repeating(last, context: context)
                } label: {
                    Label("Repetir último", systemImage: "arrow.counterclockwise")
                }
                .buttonStyle(SecondaryButtonStyle())
            }
        }
    }

    private func analyzeSummary(_ summary: String) {
        errorMessage = nil
        guard let gemini = GeminiClient.fromKeychain() else {
            errorMessage = GeminiError.missingKey.errorDescription
            return
        }
        let text = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        isAnalyzing = true
        let known = GymExercise.promptList(exercises)
        Task {
            do {
                let parse = try await gemini.parseWorkout(text: text, knownExercises: known)
                draft = WorkoutDraft.fromParse(parse, context: context)
            } catch {
                errorMessage = (error as? GeminiError)?.errorDescription
                    ?? "No se pudo analizar: \(String(error.localizedDescription.prefix(180)))"
            }
            isAnalyzing = false
        }
    }

    // MARK: - Historial

    private var historyList: some View {
        Card(padding: 0) {
            VStack(spacing: 0) {
                ForEach(Array(workouts.prefix(12).enumerated()), id: \.element.id) { index, w in
                    if index > 0 { Divider().overlay(Color.hairline).padding(.leading, 16) }
                    Button { selectedWorkout = w } label: {
                        workoutRow(w)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func workoutRow(_ w: Workout) -> some View {
        let workSets = w.sets.filter { !$0.isWarmup }.count
        return HStack(spacing: 12) {
            Image(systemName: iconFor(w.kind))
                .font(.body(16))
                .foregroundStyle(Color.brand)
                .frame(width: 36, height: 36)
                .background(Color.brand.opacity(0.12), in: .rect(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 2) {
                Text(w.name).font(.body(14, weight: .medium)).foregroundStyle(Color.appForeground)
                Text(subtitleFor(w, workSets: workSets))
                    .font(.body(12)).foregroundStyle(Color.mutedForeground)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right").font(.body(12)).foregroundStyle(Color.mutedForeground)
        }
        .padding(14)
        .contentShape(Rectangle())
    }

    private func iconFor(_ kind: WorkoutKind) -> String {
        switch kind {
        case .fuerza: "dumbbell.fill"
        case .calistenia: "figure.play"
        case .movilidad: "figure.flexibility"
        case .mixto: "square.grid.2x2"
        }
    }

    private func subtitleFor(_ w: Workout, workSets: Int) -> String {
        var parts: [String] = [Fmt.shortDate(w.date), w.kind.label]
        if workSets > 0 { parts.append("\(workSets) series") }
        if let d = w.durationMin { parts.append("\(d) min") }
        if let k = w.activeKcal { parts.append("\(k) kcal") }
        if w.isFromWatch { parts.append("⌚︎") }
        return parts.joined(separator: " · ")
    }

    // MARK: - Banco

    private var bankLink: some View {
        NavigationLink {
            ExerciseBankView()
        } label: {
            Card {
                HStack(spacing: 12) {
                    Image(systemName: "books.vertical.fill")
                        .font(.body(18))
                        .foregroundStyle(Color.brand)
                        .frame(width: 40, height: 40)
                        .background(Color.brand.opacity(0.12), in: .rect(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Banco de ejercicios").font(.body(15, weight: .semibold))
                            .foregroundStyle(Color.appForeground)
                        Text(exercises.isEmpty
                             ? "Vacío: crea ejercicios y la IA los reconoce"
                             : "\(exercises.count) ejercicio\(exercises.count == 1 ? "" : "s") con alias y músculos")
                            .font(.body(12)).foregroundStyle(Color.mutedForeground)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(Color.mutedForeground)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Resumen de la sesión

/// El texto vive aquí y no en TrainingView: así cada tecla repinta solo esta
/// tarjeta, no el volumen semanal ni el historial.
private struct SummaryCard: View {
    let isAnalyzing: Bool
    let resetToken: Int
    var onAnalyze: (String) -> Void

    @State private var text = ""

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                ZStack(alignment: .topLeading) {
                    if text.isEmpty {
                        Text("Ej: press banca 4x10 con 40kg, jalón 3x12 con 50, fondos en anillas 4x8, colgadas 3 de 30 seg…")
                            .font(.body(14))
                            .foregroundStyle(Color.mutedForeground)
                            .padding(.horizontal, 5).padding(.vertical, 8)
                    }
                    TextEditor(text: $text)
                        .font(.body(14))
                        .frame(minHeight: 84)
                        .scrollContentBackground(.hidden)
                }
                Button { onAnalyze(text) } label: {
                    Label(isAnalyzing ? "Analizando…" : "Analizar con IA", systemImage: "sparkles")
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(isAnalyzing || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Text("Escribe (o dicta 🎙️) tu resumen al terminar: la IA lo estructura y cruza con tu banco.")
                    .font(.body(11)).foregroundStyle(Color.mutedForeground)
            }
        }
        .onChange(of: resetToken) { text = "" }
    }
}

// MARK: - Detalle de sesión guardada

struct WorkoutDetailSheet: View {
    let workout: Workout
    var onRepeat: () -> Void
    var onDeleted: () -> Void

    @Environment(\.modelContext) private var context
    @Query private var bank: [GymExercise]
    @State private var confirmDelete = false
    @State private var expanded: Set<String> = []

    /// Series agrupadas por ejercicio en orden.
    private var groups: [(name: String, sets: [WorkoutSetEntry])] {
        var out: [(String, [WorkoutSetEntry])] = []
        for s in workout.sets.sorted(by: { $0.order < $1.order }) {
            if let i = out.firstIndex(where: { $0.0 == s.exerciseName }) {
                out[i].1.append(s)
            } else {
                out.append((s.exerciseName, [s]))
            }
        }
        return out
    }

    private func exercise(for sets: [WorkoutSetEntry]) -> GymExercise? {
        guard let first = sets.first else { return nil }
        return bank.first { $0.id == first.exerciseID }
            ?? bank.first { SeedExercise.key($0.name) == SeedExercise.key(first.exerciseName) }
    }

    var body: some View {
        let groups = self.groups   // una sola agrupación por render
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text("\(Fmt.shortDate(workout.date)) · \(workout.kind.label)" +
                         (workout.durationMin.map { " · \($0) min" } ?? ""))
                        .font(.body(13)).foregroundStyle(Color.mutedForeground)

                    if workout.isFromWatch {
                        watchSummary(noSets: groups.isEmpty)
                    }

                    if workout.kind == .movilidad && groups.isEmpty {
                        mobilitySummary
                    }

                    let shares = SessionSummary.groupShares(groups.map { g in
                        (exercise(for: g.sets)?.involvement ?? [], g.sets.filter { !$0.isWarmup }.count)
                    })
                    if !shares.isEmpty { SessionMuscleTiles(title: "Músculos trabajados", shares: shares) }

                    if !groups.isEmpty {
                        VStack(alignment: .leading, spacing: 16) {
                            Text("\(groups.count) ejercicio\(groups.count == 1 ? "" : "s")")
                                .font(.display(22)).foregroundStyle(Color.appForeground)
                            ForEach(groups, id: \.name) { group in
                                exerciseRow(group)
                            }
                        }
                    }

                    if let notes = workout.notes, !notes.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Notas").font(.body(16, weight: .semibold)).foregroundStyle(Color.appForeground)
                            Text(notes).font(.body(15)).foregroundStyle(Color.mutedForeground)
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.card, in: .rect(cornerRadius: Radius.base))
                    }
                }
                .padding(.horizontal, Metrics.hPadding)
                .padding(.vertical, 16)
            }
            .background(Color.appBackground)
            .safeAreaInset(edge: .bottom) {
                Button { onRepeat() } label: {
                    Label("Repetir hoy", systemImage: "arrow.counterclockwise").font(.body(17, weight: .semibold))
                }
                .buttonStyle(PrimaryButtonStyle())
                .frame(maxWidth: 280)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle(workout.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Listo") { onDeleted() } }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("Borrar sesión", systemImage: "trash", role: .destructive) { confirmDelete = true }
                    } label: { Image(systemName: "ellipsis") }
                }
            }
            .confirmationDialog("¿Borrar esta sesión?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Borrar", role: .destructive) {
                    // Que el reloj no la vuelva a traer en la próxima sincronización.
                    if let hk = workout.healthKitID { WatchWorkoutImporter.forget(hk) }
                    context.delete(workout)
                    try? context.save()
                    onDeleted()
                }
                Button("Cancelar", role: .cancel) {}
            }
        }
    }

    /// Lo que midió el Apple Watch. Sin series, explica cómo añadirlas.
    private func watchSummary(noSets: Bool) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "applewatch")
                        .foregroundStyle(Color.brand)
                    Text("Apple Watch · \(workout.watchActivity ?? workout.kind.label)")
                        .font(.body(14, weight: .semibold))
                        .foregroundStyle(Color.appForeground)
                }
                HStack(spacing: 18) {
                    watchStat("Duración", workout.durationMin.map { "\($0) min" })
                    watchStat("Kcal activas", workout.activeKcal.map { Fmt.int($0) })
                    watchStat("FC media", workout.avgHeartRate.map { "\($0)" })
                    watchStat("FC máx.", workout.maxHeartRate.map { "\($0)" })
                }
                if noSets {
                    Text("El reloj no sabe qué ejercicios hiciste. Si quieres seguir tu fuerza, escribe el resumen en Registrar sesión: las series se guardan dentro de esta sesión.")
                        .font(.body(12))
                        .foregroundStyle(Color.mutedForeground)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func watchStat(_ label: String, _ value: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label.uppercased())
                .font(.body(10, weight: .medium))
                .foregroundStyle(Color.mutedForeground)
            Text(value ?? Fmt.dash)
                .font(.body(15, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Color.appForeground)
        }
    }

    private var mobilitySummary: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                if !workout.areas.isEmpty {
                    Text("Zonas: \(workout.areas.joined(separator: ", "))")
                        .font(.body(14)).foregroundStyle(Color.appForeground)
                }
                if let i = workout.intensity {
                    Text("Intensidad: \(i)").font(.body(13)).foregroundStyle(Color.mutedForeground)
                }
            }
        }
    }

    /// Fila con miniatura y resumen; al tocarla despliega el detalle de cada serie.
    private func exerciseRow(_ group: (name: String, sets: [WorkoutSetEntry])) -> some View {
        let ex = exercise(for: group.sets)
        let isOpen = expanded.contains(group.name)
        return VStack(alignment: .leading, spacing: 10) {
                SessionExerciseRow(
                    name: group.name,
                    summary: SessionSummary.line(group.sets.map {
                        SessionSetInfo(reps: $0.reps, weightKg: $0.weightKg,
                                       holdSeconds: $0.holdSeconds, isWarmup: $0.isWarmup)
                    }),
                    equipment: ex?.equipment ?? .otro, kind: ex?.kind ?? .pesas,
                    group: ex?.involvement.first?.muscle.group,
                    tag: group.sets.contains { $0.supersetGroup != nil } ? "SUPERSERIE" : nil,
                    onTap: {
                        withAnimation(.snappy) {
                            if isOpen { expanded.remove(group.name) } else { expanded.insert(group.name) }
                        }
                    }
                ) {
                    Image(systemName: "chevron.down")
                        .font(.body(14, weight: .semibold))
                        .foregroundStyle(Color.mutedForeground)
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                        .frame(width: 40, height: 40)
                }

            if isOpen {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(group.sets.enumerated()), id: \.element.id) { i, s in
                        HStack(spacing: 10) {
                            Text(s.isWarmup ? "C" : "\(group.sets[..<i].filter { !$0.isWarmup }.count + 1)")
                                .font(.body(13, weight: .semibold))
                                .foregroundStyle(s.isWarmup ? Color.carbs : Color.mutedForeground)
                                .frame(width: 22)
                            Text(setLine(s)).font(.body(14)).monospacedDigit()
                                .foregroundStyle(s.isWarmup ? Color.mutedForeground : Color.appForeground)
                        }
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.card, in: .rect(cornerRadius: Radius.base))
            }
        }
    }

    private func setLine(_ s: WorkoutSetEntry) -> String {
        var parts: [String] = []
        if let w = s.weightKg, w > 0 { parts.append("\(Fmt.decimal(w)) kg") }
        if let r = s.reps { parts.append("\(r) reps") }
        if let h = s.holdSeconds { parts.append("\(h) seg") }
        var line = parts.isEmpty ? "—" : parts.joined(separator: " × ")
        if let tempo = s.tempo { line += " · \(tempo.notation)" }
        if let tut = s.timeUnderTension { line += " · TUT \(tut) s" }
        if s.eccentricMode != .normal { line += " · \(s.eccentricMode.label.lowercased())" }
        if let rest = s.restSeconds { line += " · desc. \(RestInput.text(rest))" }
        return line
    }
}
