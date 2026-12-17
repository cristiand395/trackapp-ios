//
//  PresetRoutineView.swift
//  TrackApp-IOS
//
//  Rutina predefinida: bloques, ejercicios con monigote animado, series que se
//  marcan una a una (reps o aguante cronometrado), descansos con pitidos y
//  guardado final en el historial.
//

import Charts
import SwiftUI
import SwiftData

struct PresetRoutineView: View {
    @Bindable var session: RoutineSession
    @Environment(\.modelContext) private var context
    @Environment(AppSettings.self) private var settings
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
        .task {
            session.loadLastWeights(context: context)
            session.loadHistory(context: context, prefs: settings.training)
        }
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
    @State private var showHistory = false
    @State private var rmExerciseID: UUID?

    private var logs: [SetLog] { session.done(exercise) }
    private var finished: Bool { session.isFinished(exercise) }
    private var isTimed: Bool {
        if case .seconds = exercise.target { return true }
        return false
    }
    private var withWeight: Bool { session.usesWeight(exercise) }
    /// La versión con peso activada en un ejercicio corporal.
    private var weightedVariant: PresetRoutine.Weighted? {
        guard let w = exercise.weighted, session.weightedOn.contains(exercise.id) else { return nil }
        return w
    }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                if let figure = weightedVariant?.figure ?? exercise.figure {
                    StickFigureView(figure: figure)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                        .background(Color.muted.opacity(0.5), in: .rect(cornerRadius: Radius.base))
                }

                HStack(alignment: .firstTextBaseline) {
                    Text(exercise.name).font(.body(18, weight: .semibold))
                        .foregroundStyle(Color.appForeground)
                    Spacer(minLength: 8)
                    Button { showHistory = true } label: {
                        Image(systemName: "clock.arrow.circlepath").font(.body(17, weight: .semibold))
                            .foregroundStyle(Color.brandText)
                            .frame(width: Metrics.minHitTarget, height: Metrics.minHitTarget)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Histórico de \(exercise.name)")
                }
                HStack(spacing: 6) {
                    Pill(text: exercise.dose, font: .body(13, weight: .semibold))
                    if exercise.restSeconds > 0 {
                        Pill(text: "descanso \(exercise.restSeconds) s", systemImage: "pause",
                             color: .mutedForeground, font: .body(13, weight: .semibold))
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(exercise.cues.enumerated()), id: \.offset) { i, cue in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("\(i + 1)").font(.body(14, weight: .semibold))
                                .foregroundStyle(Color.brandText)
                            Text(cue).font(.body(15)).foregroundStyle(Color.appForeground)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                if let shares = session.muscles[exercise.id], !shares.isEmpty { ExerciseMuscleMap(shares: shares) }

                if !exercise.why.isEmpty {
                    Text(exercise.why).font(.body(14)).foregroundStyle(Color.mutedForeground)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let swap = exercise.swap {
                    Label(swap, systemImage: "arrow.triangle.swap")
                        .font(.body(14)).foregroundStyle(Color.brandText)
                }

                if exercise.weighted != nil { weightToggle }
                if let how = weightedVariant?.how {
                    Label(how, systemImage: "scalemass")
                        .font(.body(14)).foregroundStyle(Color.appForeground)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(12)
                        .background(Color.accentTinted, in: .rect(cornerRadius: Radius.base))
                }

                if let t = session.target(exercise) {
                    TodayTargetCard(target: t, last: session.history[exercise.id]?.last,
                                    placeName: withWeight ? session.place?.name : nil, withWeight: withWeight,
                                    nextStep: session.nextStep[exercise.id] ?? [],
                                    onHistory: { showHistory = true })
                }

                Divider().overlay(Color.hairline)
                setRow
                if let last = logs.last, last.reps != nil, !isTimed {
                    RIRPicker(number: logs.count, rir: Binding(get: { session.done(exercise).last?.rir },
                                                               set: { session.setRIR(exercise, $0) }))
                }
                if !finished {
                    if withWeight, let rm = session.history[exercise.id].flatMap({ ExerciseRecords.tableRM($0) }) {
                        Button {
                            rmExerciseID = (try? WorkoutDraft.exactName(exercise.bank.name, context: context))?.id
                        } label: { Label("RM \(Fmt.decimal(rm.kg)) kg", systemImage: "percent") }
                        .buttonStyle(ChipButtonStyle())
                    }
                    controls
                }
            }
        }
        .sheet(isPresented: $showHistory) {
            ExerciseHistorySheet(exerciseName: exercise.bank.name, title: exercise.name)
        }
        .sheet(item: Binding(get: { rmExerciseID.map(IdentifiedUUID.init) }, set: { rmExerciseID = $0?.id })) { ref in
            RepMaxSheet(exerciseID: ref.id, name: exercise.bank.name, grid: session.grid(exercise)) { kg in
                session.pickedWeight[exercise.id] = kg
            }
        }
    }

    /// Interruptor de la versión con peso. Cambia el dibujo, la explicación y el selector.
    private var weightToggle: some View {
        Toggle(isOn: Binding(
            get: { session.weightedOn.contains(exercise.id) },
            set: { on in
                if on { session.weightedOn.insert(exercise.id) } else { session.weightedOn.remove(exercise.id) }
            })) {
            Label("Con peso", systemImage: "plus.circle").font(.body(15, weight: .medium))
                .foregroundStyle(Color.appForeground)
        }
        .tint(Color.brand)
    }

    /// Un círculo por serie con lo que hiciste debajo. Tocar la última hecha la deshace.
    private var setRow: some View {
        HStack(alignment: .top, spacing: 14) {
            // Escalera (10 tramos): en dos filas de 5, una por escalera.
            if exercise.sets > 5 {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(Metrics.minHitTarget), spacing: 12), count: 5),
                          alignment: .leading, spacing: 8) {
                    ForEach(0..<exercise.sets, id: \.self) { setCircle($0) }
                }
            } else {
                ForEach(0..<exercise.sets, id: \.self) { setCircle($0) }
            }
            Spacer(minLength: 0)
            if finished {
                Label("Listo", systemImage: "checkmark").font(.body(14, weight: .semibold))
                    .foregroundStyle(Color.protein)
            }
        }
    }

    private func setCircle(_ i: Int) -> some View {
                let log = i < logs.count ? logs[i] : nil
                let pending = exercise.ladder ? "\(SetMethods.ladderPattern[i % SetMethods.ladderPattern.count]) reps" : "Serie \(i + 1)"
                return Button {
                    if i == logs.count - 1 { session.undoLast(exercise) }
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: log == nil ? "circle" : "checkmark.circle.fill")
                            .font(.body(24))
                            .foregroundStyle(log == nil ? Color.mutedForeground : Color.protein)
                        Text(log.map(label) ?? pending)
                            .font(.body(12, weight: log == nil ? .regular : .semibold))
                            .foregroundStyle(log == nil ? Color.mutedForeground : Color.appForeground)
                        if let kg = log?.weightKg {
                            Text("\(Fmt.grams(kg)) kg").font(.body(12)).foregroundStyle(Color.mutedForeground)
                        }
                        if log != nil, !records(i).isEmpty {
                            Image(systemName: "trophy.fill").font(.body(11)).foregroundStyle(Color.carbs)
                                .accessibilityLabel("Récord: " + records(i).map(\.label).joined(separator: ", "))
                        }
                    }
                    .frame(minWidth: Metrics.minHitTarget, minHeight: Metrics.minHitTarget)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(log.map { "Serie \(i + 1): \(label($0)). Toca para deshacer" } ?? "Serie \(i + 1), pendiente")
    }

    /// Récords de la serie `i` frente al historial y a las series anteriores de hoy.
    private func records(_ i: Int) -> [ExerciseRecords.Kind] {
        guard i < logs.count, let reps = logs[i].reps, !session.routine.isWarmup(exercise.id) else { return [] }
        let prior = TrainingHistory.points((session.history[exercise.id] ?? []).flatMap(\.sets))
        let earlier = logs[..<i].compactMap { l in l.reps.map { ExerciseRecords.Point(weightKg: l.weightKg ?? 0, reps: $0) } }
        return ExerciseRecords.records(.init(weightKg: logs[i].weightKg ?? 0, reps: reps), against: prior + earlier)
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
        if withWeight {
            // No caben dos selectores y el botón en una fila: el botón baja.
            let kg = session.weight(exercise)
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    amount
                    stepper(Fmt.grams(kg), unit: exercise.usesWeight ? "kg por mancuerna" : "kg de lastre", canDecrease: session.canStepWeight(exercise, up: false),
                            decrease: { session.stepWeight(exercise, up: false) },
                            increase: { session.stepWeight(exercise, up: true) })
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
        .fixedSize(horizontal: !withWeight, vertical: false)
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

// MARK: - Histórico de un ejercicio

/// Series guardadas de un ejercicio del banco (de esta rutina o de cualquier sesión),
/// agrupadas por entreno, de la más reciente a la más antigua.
struct ExerciseHistorySheet: View {
    let exerciseName: String
    let title: String
    @Query private var sets: [WorkoutSetEntry]
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(AppSettings.self) private var settings

    init(exerciseName: String, title: String) {
        self.exerciseName = exerciseName
        self.title = title
        _sets = Query(filter: #Predicate<WorkoutSetEntry> { $0.exerciseName == exerciseName },
                      sort: \.createdAt, order: .reverse)
    }

    private var sessions: [(date: Date, sets: [WorkoutSetEntry])] {
        Dictionary(grouping: sets) { $0.workout?.id }.values
            .map { group in
                let ordered = group.sorted { $0.order < $1.order }
                return (ordered[0].workout?.date ?? ordered[0].createdAt, ordered)
            }
            .sorted { $0.date > $1.date }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if sets.isEmpty {
                        Text("Aún no hay series de este ejercicio. Se guardan al terminar la rutina o al registrar una sesión.")
                            .font(.body(15)).foregroundStyle(Color.mutedForeground)
                    } else {
                        recordsCard
                    }
                    ForEach(sessions, id: \.date) { session in
                        Card {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(Fmt.longDate(session.date))
                                    .font(.body(14, weight: .semibold)).foregroundStyle(Color.appForeground)
                                Text(session.sets.map(Self.text).joined(separator: "   "))
                                    .font(.body(15)).monospacedDigit().foregroundStyle(Color.appForeground)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
                .padding(.horizontal, Metrics.hPadding)
                .padding(.vertical, 16)
            }
            .background(Color.appBackground)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Cerrar") { dismiss() } }
        }
        .halfSheet()
    }

    /// Mejor 1RM estimado de cada sesión, de la más antigua a la más reciente.
    private var e1rmBySession: [(date: Date, value: Double)] {
        sessions.compactMap { s in
            let points = s.sets.filter { !$0.isWarmup }.compactMap { x -> ExerciseRecords.Point? in
                guard let r = x.reps, let w = x.weightKg else { return nil }
                return .init(weightKg: w, reps: r)
            }
            return ExerciseRecords.best1RM(points).map { (s.date, $0) }
        }
        .sorted { $0.date < $1.date }
    }

    @ViewBuilder private var recordsCard: some View {
        let work = sets.filter { !$0.isWarmup }
        let heaviest = work.compactMap(\.weightKg).max()
        let bestE1 = e1rmBySession.max { $0.value < $1.value }
        let bodyweightReps = work.filter { $0.weightKg == nil }.compactMap(\.reps).max()
        if heaviest != nil || bodyweightReps != nil {
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    Label("Récords", systemImage: "trophy.fill").font(.body(15, weight: .semibold))
                        .foregroundStyle(Color.carbs)
                    HStack(alignment: .top, spacing: 18) {
                        if let heaviest { stat("Peso máximo", "\(Fmt.grams(heaviest)) kg") }
                        if let bestE1 { stat("1RM estimado", "\(Fmt.grams(bestE1.value.rounded())) kg") }
                        if let bodyweightReps { stat("Reps sin peso", "\(bodyweightReps)") }
                    }
                    let points = e1rmBySession
                    if points.count >= 2 {
                        Chart(points, id: \.date) { p in
                            LineMark(x: .value("Fecha", p.date), y: .value("1RM", p.value))
                                .foregroundStyle(Color.brand)
                            PointMark(x: .value("Fecha", p.date), y: .value("1RM", p.value))
                                .foregroundStyle(Color.brand)
                        }
                        .chartYScale(domain: .automatic(includesZero: false))
                        .frame(height: 140)
                        Text("1RM estimado (Epley) de cada sesión: si sube, estás ganando fuerza aunque cambien reps y peso.")
                            .font(.body(11)).foregroundStyle(Color.mutedForeground)
                    }
                    if heaviest != nil, let ex = try? WorkoutDraft.exactName(exerciseName, context: context) {
                        NavigationLink {
                            RepMaxView(exerciseID: ex.id, name: ex.name,
                                       grid: LoadGrid.weights(equipment: ex.equipment, exerciseID: ex.id,
                                                              isBodyweight: ex.kind == .calistenia,
                                                              at: settings.training.activePlace))
                        } label: {
                            Label("Tabla de porcentajes del RM", systemImage: "percent")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                    }
                }
            }
        }
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.display(20)).monospacedDigit().foregroundStyle(Color.appForeground)
            Text(label).font(.body(11)).foregroundStyle(Color.mutedForeground)
        }
    }

    /// "12 × 7,5 kg", "12 rep", "30 s", "30 s · 5 kg"; el calentamiento entre paréntesis.
    static func text(_ set: WorkoutSetEntry) -> String {
        var t: String
        switch (set.reps, set.holdSeconds, set.weightKg) {
        case let (r?, _, w?): t = "\(r) × \(Fmt.grams(w)) kg"
        case let (r?, _, nil): t = "\(r) rep"
        case let (nil, h?, w?): t = "\(h) s · \(Fmt.grams(w)) kg"
        case let (nil, h?, nil): t = "\(h) s"
        default: t = "hecha"
        }
        if set.isWarmup { t = "(\(t))" }
        return t
    }
}

#Preview {
    NavigationStack { PresetRoutineView(session: RoutineSession(routine: .coreHome)) }
}

/// UUID para `.sheet(item:)`.
private struct IdentifiedUUID: Identifiable {
    let id: UUID
}
