//
//  WorkoutPreviewSheet.swift
//  TrackApp-IOS
//
//  Sesión de entreno: resumen de bloques (ejercicio único o superserie) y, al
//  tocar uno, su propia pantalla para registrar series (ExerciseLogView). Sirve
//  para revisar lo parseado por la IA, registrar a mano o repetir la última.
//  El nombre de la sesión se genera solo con los grupos musculares trabajados.
//

import SwiftUI
import SwiftData

struct WorkoutPreviewSheet: View {
    @Bindable var draft: WorkoutDraft
    var onSaved: () -> Void
    var onDiscard: () -> Void

    @Environment(\.modelContext) private var context
    @Environment(AppSettings.self) private var settings
    @State private var errorMessage: String?
    @State private var notice: String?
    @State private var picker: PickerMode?
    /// Ejercicio que se cambia por otro del banco (conserva sus series).
    @State private var replacing: DraftExercise?
    @State private var path: [UUID] = []

    enum PickerMode: String, Identifiable {
        case single, superset
        var id: String { rawValue }
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if draft.isRoutine { routineFields } else { headerFields }

                    if draft.newExerciseCount > 0 { newExercisesBanner }

                    if draft.kind == .movilidad { mobilityFields }

                    let shares = SessionSummary.groupShares(draft.entries.map {
                        ($0.involvement, $0.sets.filter { !$0.isWarmup }.count)
                    })
                    if !shares.isEmpty { SessionMuscleTiles(shares: shares) }

                    exercisesSection

                    if let errorMessage {
                        Text(errorMessage).font(.body(14)).foregroundStyle(Color.destructive)
                    }
                    if let notice {
                        Label(notice, systemImage: "checkmark.circle.fill")
                            .font(.body(14, weight: .medium)).foregroundStyle(Color.protein)
                    }
                }
                .padding(.horizontal, Metrics.hPadding)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .background(Color.appBackground)
            .scrollDismissesKeyboard(.interactively)
            .keyboardDoneToolbar()
            .safeAreaInset(edge: .bottom) {
                Button(action: draft.isRoutine ? saveRoutine : save) {
                    Text(draft.isRoutine ? "Guardar rutina" : draft.editing == nil ? "Guardar sesión" : "Guardar cambios")
                        .font(.body(17, weight: .semibold))
                }
                .buttonStyle(PrimaryButtonStyle())
                .frame(maxWidth: 280)
                .controlSize(.large)
                .disabled(!draft.canSave)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar", action: onDiscard) }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Picker("Tipo", selection: $draft.kind) {
                            ForEach(WorkoutKind.allCases) { k in Text(k.label).tag(k) }
                        }
                        if !draft.isRoutine, draft.editing == nil, !draft.entries.isEmpty {
                            Button("Hacer en el reloj", systemImage: "applewatch") { sendToWatch() }
                        }
                        if !draft.isRoutine, !draft.entries.isEmpty {
                            let from = RoutineStore.shared.routine(draft.routineID)
                            Button(from.map { "Actualizar rutina «\($0.name)»" } ?? "Guardar como rutina",
                                   systemImage: "square.and.arrow.down") { saveAsRoutine() }
                        }
                        Divider()
                        Button(draft.isRoutine ? "Descartar cambios" : draft.editing == nil ? "Descartar sesión" : "Descartar cambios",
                               systemImage: "trash", role: .destructive, action: onDiscard)
                    } label: {
                        Image(systemName: "ellipsis")
                    }
                }
            }
            .navigationDestination(for: UUID.self) { blockID in
                ExerciseLogPager(draft: draft, startID: blockID)
            }
            .sheet(item: $replacing) { old in
                ExercisePickerSheet { picked in
                    if let new = picked.first {
                        draft.mutateEntry(old.id) { e in
                            e.name = new.name
                            e.kind = new.kind
                            e.involvement = new.involvement
                            e.equipment = new.equipment
                            e.bankID = new.bankID
                            e.aliases = new.aliases
                            e.family = new.family
                            e.isCompound = new.isCompound
                            e.instructions = new.instructions
                            e.tips = new.tips
                            e.suggestions = []
                            e.learnAlias = nil
                        }
                    }
                    replacing = nil
                }
            }
            .sheet(item: $picker) { mode in
                ExercisePickerSheet(superset: mode == .superset) { picked in
                    let prefs = settings.training
                    draft.append(picked, asSuperset: mode == .superset, sets: prefs.setsPerExercise,
                                 warmupSet: prefs.warmupSets, rest: prefs.restSeconds)
                    picker = nil
                    // Abrir directamente la pantalla del bloque recién añadido.
                    if let last = draft.blocks.last { path.append(last.id) }
                }
            }
        }
    }

    private var title: String {
        if draft.isRoutine { return RoutineStore.shared.routine(draft.routineID) == nil ? "Nueva rutina" : "Editar rutina" }
        if draft.editing != nil { return "Corregir sesión" }
        return draft.entries.isEmpty ? "Nueva sesión" : draft.autoName
    }

    // MARK: - Cabecera

    /// Rutina guardada: nombre y cómo se usa (sin fecha ni duración).
    private var routineFields: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField(draft.entries.isEmpty ? "Nombre de la rutina" : draft.autoName, text: $draft.name)
                .font(.body(17, weight: .semibold))
                .padding(12)
                .background(Color.card, in: .rect(cornerRadius: Radius.base))
            Text("Añade ejercicios y únelos en superseries con ··· › Superserie con el anterior. Los pesos de cada día los pone tu progresión. Se manda sola al Apple Watch.")
                .font(.body(12)).foregroundStyle(Color.mutedForeground)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Fecha y duración en una línea compacta; el tipo va en el menú "•••".
    private var headerFields: some View {
        HStack(spacing: 10) {
            DatePicker("Fecha", selection: $draft.date, in: ...Date(), displayedComponents: .date)
                .labelsHidden()
            Spacer()
            HStack(spacing: 6) {
                Image(systemName: "stopwatch").foregroundStyle(Color.mutedForeground)
                TextField("0", value: Binding(
                    get: { draft.durationMin ?? 0 },
                    set: { draft.durationMin = $0 > 0 ? $0 : nil }
                ), format: .number)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .font(.body(16, weight: .medium))
                    .frame(width: 44)
                Text("min").font(.body(15)).foregroundStyle(Color.mutedForeground)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Color.muted, in: .capsule)
            .fixedSize()
        }
    }

    private var newExercisesBanner: some View {
        let n = draft.newExerciseCount
        return HStack(spacing: 12) {
            Image(systemName: "sparkles").font(.body(17)).foregroundStyle(Color.brandText)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(n) ejercicio\(n == 1 ? "" : "s") nuevo\(n == 1 ? "" : "s")")
                    .font(.body(16, weight: .medium)).foregroundStyle(Color.appForeground)
                Text("Se añadirá\(n == 1 ? "" : "n") a tu banco al guardar")
                    .font(.body(12)).foregroundStyle(Color.mutedForeground)
            }
            Spacer()
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .background(Color.card, in: .rect(cornerRadius: Radius.base))
    }

    private var mobilityFields: some View {
        Card(padding: 14) {
            VStack(alignment: .leading, spacing: 12) {
                TextField("Zonas trabajadas (ej: cadera, hombros)", text: Binding(
                    get: { draft.areas.joined(separator: ", ") },
                    set: { draft.areas = $0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
                ))
                .font(.body(16))
                Picker("Intensidad", selection: Binding(
                    get: { draft.intensity ?? "media" },
                    set: { draft.intensity = $0 }
                )) {
                    Text("Suave").tag("suave")
                    Text("Media").tag("media")
                    Text("Fuerte").tag("fuerte")
                }
                .pickerStyle(.segmented)
            }
        }
    }

    // MARK: - Ejercicios

    private var exercisesSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                let n = draft.entries.count
                Text(n == 0 ? "Ejercicios" : "\(n) ejercicio\(n == 1 ? "" : "s")")
                    .font(.display(22)).foregroundStyle(Color.appForeground)
                Spacer()
                Menu {
                    Button("Ejercicio", systemImage: "plus") { picker = .single }
                    if settings.training.supersets {
                        Button("Superserie", systemImage: "arrow.triangle.2.circlepath") { picker = .superset }
                    }
                } label: {
                    Image(systemName: "plus")
                        .font(.body(20, weight: .semibold))
                        .foregroundStyle(Color.brandText)
                        .frame(width: 48, height: 48)
                        .background(Color.card, in: .rect(cornerRadius: 14))
                }
            }

            if draft.entries.isEmpty {
                HStack(spacing: 12) {
                    addButton("Ejercicio", icon: "plus", mode: .single)
                    if settings.training.supersets {
                        addButton("Superserie", icon: "arrow.triangle.2.circlepath", mode: .superset)
                    }
                }
            }

            ForEach(draft.blocks) { block in
                blockRows(block)
            }
        }
    }

    private func addButton(_ title: String, icon: String, mode: PickerMode) -> some View {
        Button { picker = mode } label: {
            Label(title, systemImage: icon)
                .font(.body(16, weight: .semibold))
                .foregroundStyle(Color.brandText)
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(Color.brand.opacity(0.10), in: .rect(cornerRadius: Radius.base))
                .overlay(RoundedRectangle(cornerRadius: Radius.base)
                    .strokeBorder(Color.brand.opacity(0.35), style: StrokeStyle(lineWidth: 1.2, dash: [5, 4])))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Bloques

    @ViewBuilder
    private func blockRows(_ block: WorkoutDraft.Block) -> some View {
        let group = block.entryIDs.compactMap(draft.entry)
        VStack(alignment: .leading, spacing: 12) {
            if block.isSuperset {
                Text("SUPERSERIE · \(group.map(\.sets.count).max() ?? 0) rondas · descanso \(ExerciseLogFormat.rest(draft.restSeconds[block.id] ?? WorkoutDraft.defaultSupersetRest))")
                    .font(.body(11, weight: .bold)).tracking(0.6)
                    .foregroundStyle(Color.brandText)
            }
            ForEach(Array(group.enumerated()), id: \.element.id) { i, e in
                    SessionExerciseRow(
                        name: e.name,
                        summary: SessionSummary.line(e.sets.map {
                            SessionSetInfo(reps: $0.reps, weightKg: $0.weightKg,
                                           holdSeconds: $0.holdSeconds, isWarmup: $0.isWarmup)
                        }),
                        equipment: e.equipment, kind: e.kind,
                        group: e.involvement.first?.muscle.group,
                        tag: block.isSuperset ? ExerciseLogFormat.slot(index: i) : nil,
                        isNew: e.bankID == nil,
                        onTap: { path.append(block.id) }
                    ) {
                        Menu { blockMenu(block, entry: e) } label: { EllipsisCircle() }
                    }
            }
        }
        .padding(block.isSuperset ? 12 : 0)
        .background {
            if block.isSuperset {
                RoundedRectangle(cornerRadius: Radius.base).strokeBorder(Color.brand.opacity(0.35), lineWidth: 1.2)
            }
        }
    }

    @ViewBuilder
    private func blockMenu(_ block: WorkoutDraft.Block, entry e: DraftExercise) -> some View {
        let all = draft.blocks
        let i = all.firstIndex(of: block) ?? 0
        if block.isSuperset {
            Button("Sacar de la superserie", systemImage: "link.badge.plus") { draft.detach(e.id) }
        } else if i > 0 {
            Button("Superserie con el anterior", systemImage: "link") { draft.joinWithPrevious(block) }
        }
        Button("Cambiar ejercicio", systemImage: "arrow.left.arrow.right") { replacing = e }
        if i > 0 { Button("Subir", systemImage: "arrow.up") { draft.move(block, by: -1) } }
        if i < all.count - 1 { Button("Bajar", systemImage: "arrow.down") { draft.move(block, by: 1) } }
        Divider()
        Button(draft.isRoutine ? "Quitar de la rutina" : "Quitar de la sesión", systemImage: "trash", role: .destructive) {
            draft.removeEntry(e.id)
        }
    }

    // MARK: - Guardar

    private func saveRoutine() {
        do {
            RoutineStore.shared.upsert(try draft.asRoutine(context: context))
            onSaved()
        } catch {
            errorMessage = "No se pudo guardar la rutina: \(String(error.localizedDescription.prefix(180)))"
        }
    }

    /// La sesión de hoy al reloj sin guardarla como rutina: se cierra aquí y las
    /// series vuelven del reloj al terminar.
    private func sendToWatch() {
        do {
            var r = try draft.asRoutine(context: context)
            r.id = UUID()
            r.name = draft.autoName
            RoutineStore.shared.setOneOff(r)
            onDiscard()
        } catch {
            errorMessage = "No se pudo mandar al reloj: \(String(error.localizedDescription.prefix(180)))"
        }
    }

    /// La sesión de hoy como rutina nueva (o actualiza la rutina de la que salió).
    private func saveAsRoutine() {
        do {
            var r = try draft.asRoutine(context: context)
            if let existing = RoutineStore.shared.routine(draft.routineID) { r.name = existing.name } else {
                r.id = UUID()
                r.name = draft.autoName
            }
            RoutineStore.shared.upsert(r)
            draft.routineID = r.id
            notice = "Rutina «\(r.name)» guardada en Entreno › Rutinas."
        } catch {
            errorMessage = "No se pudo guardar la rutina: \(String(error.localizedDescription.prefix(180)))"
        }
    }

    private func save() {
        do {
            try draft.save(context: context)
            onSaved()
        } catch {
            errorMessage = "No se pudo guardar: \(String(error.localizedDescription.prefix(180)))"
        }
    }
}

// MARK: - Selector de ejercicio (banco + crear con IA)

struct ExercisePickerSheet: View {
    /// true = elegir 2+ ejercicios para una superserie.
    var superset = false
    var onPick: ([DraftExercise]) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(AppSettings.self) private var settings
    @Query(sort: \GymExercise.name) private var exercises: [GymExercise]
    @State private var search = ""
    @State private var isMatching = false
    @State private var errorMessage: String?
    @State private var duplicate: DuplicatePrompt?
    @State private var selected: [DraftExercise] = []
    /// Solo lo que se puede hacer con el material del sitio activo.
    @State private var onlyHere = true

    var body: some View {
        let place = settings.training.activePlace
        let filtered = GymExercise.search(search, in: exercises)   // una vez por render
            .filter { ex in !onlyHere || place?.allows(ex.equipment, extra: ex.extraEquipment) ?? true }
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if superset {
                        Text(selected.isEmpty ? "Elige 2 o más ejercicios: se harán alternados por rondas."
                             : "Superserie: " + selected.map(\.name).joined(separator: " + "))
                            .font(.body(14, weight: selected.isEmpty ? .regular : .semibold))
                            .foregroundStyle(selected.isEmpty ? Color.mutedForeground : Color.brandText)
                    }
                    TextField("Buscar o escribir nuevo…", text: $search)
                        .font(.body(15))
                        .padding(12)
                        .background(Color.card, in: .rect(cornerRadius: Radius.base))
                        .overlay(RoundedRectangle(cornerRadius: Radius.base).strokeBorder(Color.hairline))
                    if let place {
                        Button { onlyHere.toggle() } label: {
                            Label(onlyHere ? "Solo lo que hay en \(place.name)" : "Todo el banco",
                                  systemImage: onlyHere ? "mappin.and.ellipse" : "square.grid.2x2")
                        }
                        .buttonStyle(ChipButtonStyle(selected: onlyHere))
                        // El sitio activo esconde ejercicios que sí existen (p. ej. la barra en Casa).
                        if onlyHere, !search.trimmingCharacters(in: .whitespaces).isEmpty {
                            let hidden = GymExercise.search(search, in: exercises)
                                .filter { !place.allows($0.equipment, extra: $0.extraEquipment) }
                            if !hidden.isEmpty {
                                Button { onlyHere = false } label: {
                                    Label("Fuera de \(place.name): " + hidden.prefix(2).map(\.name).joined(separator: ", ")
                                          + (hidden.count > 2 ? " y \(hidden.count - 2) más" : ""),
                                          systemImage: "eye")
                                        .font(.body(13)).multilineTextAlignment(.leading)
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(Color.brandText)
                            }
                        }
                    }

                    if !filtered.isEmpty {
                        Card(padding: 0) {
                            VStack(spacing: 0) {
                                ForEach(Array(filtered.prefix(20).enumerated()), id: \.element.id) { index, ex in
                                    if index > 0 { Divider().overlay(Color.hairline).padding(.leading, 16) }
                                    Button {
                                        choose(DraftExercise(bank: ex))
                                    } label: {
                                        HStack {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(ex.name).font(.body(14, weight: .medium))
                                                    .foregroundStyle(Color.appForeground)
                                                Text(ex.primaryMuscles.map(\.label).joined(separator: ", "))
                                                    .font(.body(11)).foregroundStyle(Color.mutedForeground)
                                                if let warning = settings.training.warning(for: ex.involvement) {
                                                    Label(warning, systemImage: "exclamationmark.triangle.fill")
                                                        .font(.body(11, weight: .medium)).foregroundStyle(Color.carbs)
                                                }
                                            }
                                            Spacer()
                                            if superset {
                                                Image(systemName: selected.contains { $0.bankID == ex.id }
                                                      ? "checkmark.circle.fill" : "circle")
                                                    .font(.body(20)).foregroundStyle(Color.brand)
                                            } else {
                                                Image(systemName: ex.kind.icon)
                                                    .font(.body(13)).foregroundStyle(Color.mutedForeground)
                                            }
                                        }
                                        .padding(14)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    if !search.trimmingCharacters(in: .whitespaces).isEmpty {
                        Button { createWithAI() } label: {
                            Label(isMatching ? "Reconociendo…"
                                  : filtered.isEmpty ? "Crear «\(search.trimmingCharacters(in: .whitespaces))» con IA"
                                  : "¿No está? Crear «\(search.trimmingCharacters(in: .whitespaces))» con IA",
                                  systemImage: "sparkles")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        .disabled(isMatching)
                    }
                    if let errorMessage {
                        Text(errorMessage).font(.body(12)).foregroundStyle(Color.destructive)
                    }
                }
                .padding(.horizontal, Metrics.hPadding)
                .padding(.vertical, 16)
            }
            .background(Color.appBackground)
            .navigationTitle(superset ? "Superserie" : "Ejercicio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                if superset {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Listo (\(selected.count))") { onPick(selected) }
                            .disabled(selected.count < 2)
                    }
                }
            }
        }
        .presentationDetents(superset ? [.large] : [.medium, .large])
        .duplicatePrompt($duplicate, onUse: { ex, prompt in
            ex.learnAlias(prompt.typed)
            try? context.save()
            choose(DraftExercise(bank: ex))
        }, onCreate: { prompt in
            if let match = prompt.match {
                choose(ExerciseCreator.draft(from: match, typed: prompt.typed, exercises: exercises))
            } else {
                createWithAI(force: true)
            }
        })
    }

    /// Único: devuelve ya. Superserie: marca/desmarca y sigue eligiendo.
    private func choose(_ entry: DraftExercise) {
        guard superset else { onPick([entry]); return }
        if let bankID = entry.bankID, let i = selected.firstIndex(where: { $0.bankID == bankID }) {
            selected.remove(at: i)
        } else {
            selected.append(entry)
        }
        search = ""
    }

    private func createWithAI(force: Bool = false) {
        errorMessage = nil
        let typed = search.trimmingCharacters(in: .whitespaces)
        // Parecidos locales primero: no necesitan IA ni API key.
        if !force {
            let similar = GymExercise.candidates(for: typed, in: exercises)
            if !similar.isEmpty {
                duplicate = DuplicatePrompt(typed: typed, candidates: similar, aiRecognized: false, match: nil)
                return
            }
        }
        guard let gemini = GeminiClient.fromKeychain() else {
            errorMessage = GeminiError.missingKey.errorDescription
            return
        }
        isMatching = true
        Task {
            do {
                switch try await ExerciseCreator.resolve(typed: typed, force: force,
                                                         exercises: exercises, gemini: gemini) {
                case .askDuplicate(let prompt): duplicate = prompt
                case .created(let entry): choose(entry)
                }
            } catch {
                errorMessage = (error as? GeminiError)?.errorDescription ?? "No se pudo reconocer."
            }
            isMatching = false
        }
    }
}
