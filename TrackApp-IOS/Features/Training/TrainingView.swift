//
//  TrainingView.swift
//  TrackApp-IOS
//
//  Pestaña "Entreno": rutinas, volumen por músculo, historial y banco de ejercicios.
//  Las sesiones se registran desde el coach de entreno (texto con IA, manual o repetir).
//

import SwiftUI
import SwiftData

struct TrainingView: View {
    @Environment(\.modelContext) private var context

    @Query(sort: \Workout.date, order: .reverse) private var workouts: [Workout]
    @Query private var exercises: [GymExercise]

    @State private var draft: WorkoutDraft?
    @State private var selectedWorkout: Workout?
    @State private var routineToDelete: SavedRoutine?
    @Environment(AppSettings.self) private var settings
    /// Rutinas en curso: viven aquí para no perder las series al salir de la pantalla.
    @State private var routineSessions: [String: RoutineSession] = [:]
    /// Rutina guiada abierta en el editor (nueva o existente).
    @State private var editingRoutine: (routine: GuidedRoutine, isNew: Bool)?
    @State private var editingList = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Metrics.sectionSpacing) {
                header
                PlacePickerChip()
                DeloadCard(workouts: workouts)
                WatchOutdatedCard()

                PendingWorkoutRows { draft = $0 }

                // Entreno libre: eliges los ejercicios del banco y apuntas las series.
                Button { draft = WorkoutDraft(name: "Entreno", kind: .fuerza) } label: {
                    Label("Nuevo entreno", systemImage: "plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButtonStyle())

                SectionHeader("Mis rutinas") {
                    if !GuidedRoutineStore.shared.routines.isEmpty {
                        Button(editingList ? "Listo" : "Editar") { editingList.toggle() }
                            .font(.body(15, weight: .medium)).foregroundStyle(Color.brandText)
                    }
                }
                if let today = RoutineStore.shared.oneOff { oneOffRow(today) }
                ForEach(GuidedRoutineStore.shared.routines) { guidedRow($0) }
                ForEach(RoutineStore.shared.routines) { savedRoutineRow($0) }
                ForEach([RoutineStore.shared.error, GuidedRoutineStore.shared.error].compactMap { $0 }, id: \.self) {
                    Text($0).font(.body(13)).foregroundStyle(Color.destructive)
                }
                Button {
                    editingRoutine = (GuidedRoutine(name: "", placeID: settings.training.activePlace?.id,
                                                    placeName: settings.training.activePlace?.name), true)
                } label: {
                    Label("Nueva rutina", systemImage: "plus").frame(maxWidth: .infinity)
                }
                .buttonStyle(SecondaryButtonStyle())

                if !workouts.isEmpty {
                    SectionHeader("Semana por músculo")
                    WeeklyMuscleCard(workouts: workouts, exercises: exercises)

                    SectionHeader("Historial")
                    historyList
                }

                SectionHeader("Progreso")
                NavigationLink { BodyPhotosView() } label: {
                    Card {
                        HStack(spacing: 12) {
                            Image(systemName: "person.crop.rectangle.stack").font(.body(20)).foregroundStyle(Color.brand)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Fotos del cuerpo").font(.body(16, weight: .semibold)).foregroundStyle(Color.appForeground)
                                Text(bodyPhotosSubtitle).font(.body(13)).foregroundStyle(Color.mutedForeground)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(Color.mutedForeground)
                        }
                    }
                }
                .buttonStyle(.plain)

                NavigationLink { StrengthView() } label: {
                    Card {
                        HStack(spacing: 12) {
                            Image(systemName: "chart.bar.xaxis").font(.body(20)).foregroundStyle(Color.brand)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Nivel y equilibrio").font(.body(16, weight: .semibold)).foregroundStyle(Color.appForeground)
                                Text("Tu 1RM estimado frente a tu peso y entre levantamientos")
                                    .font(.body(13)).foregroundStyle(Color.mutedForeground)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(Color.mutedForeground)
                        }
                    }
                }
                .buttonStyle(.plain)

                NavigationLink { MyRMsView() } label: {
                    Card {
                        HStack(spacing: 12) {
                            Image(systemName: "percent").font(.body(20)).foregroundStyle(Color.brand)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Mis RM").font(.body(16, weight: .semibold)).foregroundStyle(Color.appForeground)
                                Text("El 1RM de cada ejercicio, con su tabla de porcentajes e historial")
                                    .font(.body(13)).foregroundStyle(Color.mutedForeground)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(Color.mutedForeground)
                        }
                    }
                }
                .buttonStyle(.plain)

                SectionHeader("Mi banco")
                bankLink
            }
            .frame(maxWidth: Metrics.contentMaxWidth)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, Metrics.hPadding)
            .padding(.vertical, 20)
        }
        .screenBackground()
        .onAppear {
            WatchLink.shared.publish() // estado del reloj al día y rutinas reenviadas
            GuidedRoutineStore.shared.seedIfNeeded(places: settings.training.places)
            GuidedRoutineStore.shared.addLowBackIfNeeded()
            syncSessions()
        }
        .onChange(of: GuidedRoutineStore.shared.routines) { syncSessions() }
        .onChange(of: GuidedRoutineStore.shared.tips) { syncSessions() }
        .sheet(isPresented: Binding(get: { editingRoutine != nil }, set: { if !$0 { editingRoutine = nil } })) {
            if let e = editingRoutine {
                GuidedRoutineEditor(routine: e.routine, isNew: e.isNew) { editingRoutine = nil }
            }
        }
        // "Nuevo entreno", y "Repetir" o "Corregir" desde el detalle de una sesión del historial.
        .sheet(item: $draft) { d in
            WorkoutPreviewSheet(draft: d, onSaved: { draft = nil }, onDiscard: { draft = nil })
        }
        .confirmationDialog("¿Borrar la rutina?", isPresented: Binding(get: { routineToDelete != nil },
                                                                     set: { if !$0 { routineToDelete = nil } }),
                            titleVisibility: .visible, presenting: routineToDelete) { r in
            Button("Borrar «\(r.name)»", role: .destructive) { RoutineStore.shared.delete(r.id) }
        } message: { _ in Text("Las sesiones que ya hiciste con ella se quedan en el historial.") }
        .sheet(item: $selectedWorkout) { w in
            WorkoutDetailSheet(workout: w,
                               onRepeat: {
                                   selectedWorkout = nil
                                   draft = WorkoutDraft.repeating(w, context: context)
                               },
                               onEdit: {
                                   selectedWorkout = nil
                                   draft = WorkoutDraft.editing(w, context: context)
                               },
                               onDeleted: { selectedWorkout = nil })
        }
    }

    private var bank: [String: GymExercise] {
        Dictionary(exercises.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
    }

    /// Una sesión por rutina guiada. La que está a medias se queda como está; el resto
    /// se rehace con la rutina, el banco y los consejos de ahora.
    private func syncSessions() {
        let store = GuidedRoutineStore.shared
        let bank = bank
        var out: [String: RoutineSession] = [:]
        for r in store.routines {
            if let s = routineSessions[r.id], s.hasLogs || s.timer != nil {
                out[r.id] = s
            } else {
                out[r.id] = RoutineSession(routine: r.preset(bank: bank, tips: store.tips))
            }
        }
        routineSessions = out
    }

    /// Rutina guiada: tocar la abre para hacerla; en modo Editar, abre el editor.
    @ViewBuilder
    private func guidedRow(_ r: GuidedRoutine) -> some View {
        let figure = (r.items.first ?? r.warmup.first).flatMap { item in
            ExerciseDefaults.figure(bankName: item.bankName, seedID: bank[item.bankName]?.seedID)
        }
        let session = routineSessions[r.id]
        let row = GuidedRoutineRow(routine: r, figure: figure,
                                   inProgress: session.map { $0.hasLogs || $0.timer != nil } ?? false,
                                   editing: editingList)
        if editingList || session == nil {
            Button { editingRoutine = (r, false) } label: { row }.buttonStyle(.plain)
        } else if let session {
            NavigationLink { PresetRoutineView(session: session) } label: { row }
                .buttonStyle(.plain)
                .contextMenu {
                    Button("Editar", systemImage: "pencil") { editingRoutine = (r, false) }
                }
        }
    }

    /// Sesión del día mandada al reloj (no es una rutina guardada).
    private func oneOffRow(_ r: SavedRoutine) -> some View {
        Card {
            HStack(spacing: 12) {
                Image(systemName: "applewatch")
                    .font(.body(18)).foregroundStyle(Color.brand)
                    .frame(width: 40, height: 40)
                    .background(Color.brand.opacity(0.12), in: .rect(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Hoy en el reloj: \(r.name)").font(.body(15, weight: .semibold)).foregroundStyle(Color.appForeground)
                    Text(WatchLink.shared.watchProblem.map { "\($0) · \(r.summary)" } ?? r.summary)
                        .font(.body(12)).foregroundStyle(Color.mutedForeground).lineLimit(2)
                }
                Spacer()
                Menu {
                    Button("Hacer en el iPhone", systemImage: "iphone") { draft = WorkoutDraft.from(r, context: context) }
                    Button("Quitar del reloj", systemImage: "xmark", role: .destructive) { RoutineStore.shared.setOneOff(nil) }
                } label: { EllipsisCircle() }
            }
        }
    }

    /// Rutina guardada: tocar la empieza; ··· para editarla o borrarla.
    private func savedRoutineRow(_ r: SavedRoutine) -> some View {
        Button { draft = WorkoutDraft.from(r, context: context) } label: {
            Card {
                HStack(spacing: 12) {
                    Image(systemName: "figure.strengthtraining.traditional")
                        .font(.body(18)).foregroundStyle(Color.brand)
                        .frame(width: 40, height: 40)
                        .background(Color.brand.opacity(0.12), in: .rect(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(r.name).font(.body(15, weight: .semibold)).foregroundStyle(Color.appForeground)
                        Text("\(r.blocks.count) bloque\(r.blocks.count == 1 ? "" : "s") · \(r.workSets) series · \(r.summary)")
                            .font(.body(12)).foregroundStyle(Color.mutedForeground).lineLimit(2)
                        if WatchLink.shared.watchReady {
                            Label("En el reloj", systemImage: "applewatch")
                                .font(.body(11, weight: .medium)).foregroundStyle(Color.brandText)
                        }
                    }
                    Spacer()
                    Menu {
                        Button("Empezar", systemImage: "play.fill") { draft = WorkoutDraft.from(r, context: context) }
                        Button("Editar", systemImage: "pencil") {
                            draft = WorkoutDraft.from(r, context: context, asTemplate: true)
                        }
                        Button("Borrar", systemImage: "trash", role: .destructive) { routineToDelete = r }
                    } label: { EllipsisCircle() }
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var bodyPhotosSubtitle: String {
        guard let n = BodyPhotoStore.daysSinceLast() else { return "De frente, perfil y espaldas cada 4 semanas" }
        if n >= BodyPhotoStore.intervalDays { return "Hace \(n) días: toca sesión" }
        return n == 0 ? "Sesión de hoy hecha" : "Última sesión hace \(n) días"
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 6) {
                Text("ENTRENO")
                    .font(.body(12, weight: .medium)).tracking(1.2)
                    .foregroundStyle(Color.mutedForeground)
                Text("Entrenamiento")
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
        case .marcas: "trophy.fill"
        }
    }

    private func subtitleFor(_ w: Workout, workSets: Int) -> String {
        var parts: [String] = [Fmt.shortDate(w.date), w.kind.label]
        if workSets > 0 { parts.append("\(workSets) series") }
        if let d = w.durationMin { parts.append("\(d) min") }
        if let k = w.activeKcal { parts.append("\(k) kcal") }
        if let score = w.classResults.lazy.compactMap({ r in r.score.map { "\(r.format.label) \($0)" } }).first {
            parts.append(score)
        }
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

// MARK: - Detalle de sesión guardada

struct WorkoutDetailSheet: View {
    let workout: Workout
    var onRepeat: () -> Void
    var onEdit: () -> Void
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

                    if workout.kind != .movilidad {
                        ClassResultsCard(workout: workout)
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
                        Button("Corregir sesión", systemImage: "pencil") { onEdit() }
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
                    Text("El reloj no sabe qué ejercicios hiciste. Para seguir tu fuerza, añádelos en ··· › Corregir sesión; si fue un WOD, apunta abajo su marca.")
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
