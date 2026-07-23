//
//  WorkoutPreviewSheet.swift
//  TrackApp-IOS
//
//  Editor del borrador de sesión: revisar lo parseado por la IA (o construir a
//  mano), ajustar series y guardar. Los ejercicios no reconocidos se marcan como
//  "nuevo" y se crean en el banco al guardar.
//

import SwiftUI
import SwiftData

struct WorkoutPreviewSheet: View {
    @Bindable var draft: WorkoutDraft
    var onSaved: () -> Void
    var onDiscard: () -> Void

    @Environment(\.modelContext) private var context
    @State private var errorMessage: String?
    @State private var showExercisePicker = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    headerFields

                    if draft.kind == .movilidad { mobilityFields }

                    ForEach(draft.entries) { entry in
                        exerciseCard(entry.id)
                    }

                    DashedEmptyBox(action: { showExercisePicker = true }) {
                        HStack(spacing: 6) {
                            Image(systemName: "plus")
                            Text("Añadir ejercicio")
                        }
                        .font(.body(14, weight: .medium))
                        .foregroundStyle(Color.brandText)
                    }

                    if draft.newExerciseCount > 0 {
                        Text("\(draft.newExerciseCount) ejercicio\(draft.newExerciseCount == 1 ? "" : "s") nuevo\(draft.newExerciseCount == 1 ? "" : "s") se añadirá\(draft.newExerciseCount == 1 ? "" : "n") a tu banco al guardar.")
                            .font(.body(12)).foregroundStyle(Color.brandText)
                    }
                    if let errorMessage {
                        Text(errorMessage).font(.body(13)).foregroundStyle(Color.destructive)
                    }

                    HStack(spacing: 12) {
                        Button("Descartar", role: .cancel, action: onDiscard)
                            .buttonStyle(SecondaryButtonStyle())
                        Button("Guardar", action: save)
                            .buttonStyle(PrimaryButtonStyle())
                            .disabled(!draft.canSave)
                    }
                }
                .padding(.horizontal, Metrics.hPadding)
                .padding(.vertical, 16)
            }
            .background(Color.appBackground)
            .scrollDismissesKeyboard(.interactively)
            .keyboardDoneToolbar()
            .navigationTitle("Revisar sesión")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar", action: onDiscard) }
            }
            .sheet(isPresented: $showExercisePicker) {
                ExercisePickerSheet { picked in
                    draft.entries.append(picked)
                    showExercisePicker = false
                }
            }
        }
    }

    // MARK: - Cabecera

    private var headerFields: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Nombre de la sesión", text: $draft.name)
                .font(.body(16, weight: .semibold))
                .padding(12)
                .background(Color.card, in: .rect(cornerRadius: Radius.base))
                .overlay(RoundedRectangle(cornerRadius: Radius.base).strokeBorder(Color.hairline))

            Picker("Tipo", selection: $draft.kind) {
                ForEach(WorkoutKind.allCases) { k in Text(k.label).tag(k) }
            }
            .pickerStyle(.segmented)

            HStack {
                DatePicker("Fecha", selection: $draft.date, in: ...Date(), displayedComponents: .date)
                    .font(.body(14))
                Spacer()
                HStack(spacing: 6) {
                    Text("Duración").font(.body(13)).foregroundStyle(Color.mutedForeground)
                    TextField("min", value: Binding(
                        get: { draft.durationMin ?? 0 },
                        set: { draft.durationMin = $0 > 0 ? $0 : nil }
                    ), format: .number)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 46)
                        .padding(.horizontal, 6).padding(.vertical, 4)
                        .background(Color.muted, in: .rect(cornerRadius: 8))
                    Text("min").font(.body(12)).foregroundStyle(Color.mutedForeground)
                }
            }
        }
    }

    private var mobilityFields: some View {
        Card(padding: 12) {
            VStack(alignment: .leading, spacing: 10) {
                TextField("Zonas trabajadas (ej: cadera, hombros)", text: Binding(
                    get: { draft.areas.joined(separator: ", ") },
                    set: { draft.areas = $0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
                ))
                .font(.body(14))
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

    // MARK: - Ejercicio

    private func entryIndex(_ id: UUID) -> Int? { draft.entries.firstIndex { $0.id == id } }

    @ViewBuilder
    private func exerciseCard(_ id: UUID) -> some View {
        if let entry = draft.entries.first(where: { $0.id == id }) {
            Card(padding: 12) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: entry.kind.icon)
                            .font(.body(13)).foregroundStyle(Color.brand)
                        Text(entry.name)
                            .font(.body(14, weight: .semibold))
                            .foregroundStyle(Color.appForeground)
                        if entry.bankID == nil {
                            Text("NUEVO")
                                .font(.body(9, weight: .bold)).tracking(0.5)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Color.brand.opacity(0.15), in: .capsule)
                                .foregroundStyle(Color.brandText)
                        }
                        Spacer()
                        Button {
                            if let i = entryIndex(id) { draft.entries.remove(at: i) }
                        } label: {
                            Image(systemName: "trash").font(.body(13)).foregroundStyle(Color.destructive)
                        }
                        .buttonStyle(.plain)
                    }
                    if !entry.primary.isEmpty {
                        Text(entry.primary.map(\.label).joined(separator: ", ") +
                             (entry.secondary.isEmpty ? "" : " · \(entry.secondary.map(\.label).joined(separator: ", "))"))
                            .font(.body(11)).foregroundStyle(Color.mutedForeground)
                    }

                    ForEach(entry.sets) { s in
                        setRow(entryID: id, setID: s.id, kind: entry.kind)
                    }

                    Button {
                        if let i = entryIndex(id) {
                            let last = draft.entries[i].sets.last
                            draft.entries[i].sets.append(DraftSet(
                                reps: last?.reps, weightKg: last?.weightKg,
                                holdSeconds: last?.holdSeconds))
                        }
                    } label: {
                        Label("Añadir serie", systemImage: "plus")
                            .font(.body(12, weight: .medium))
                            .foregroundStyle(Color.brandText)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Serie

    private func setRow(entryID: UUID, setID: UUID, kind: ExerciseKind) -> some View {
        HStack(spacing: 8) {
            // Marcar calentamiento (excluido del volumen/e1RM).
            Button {
                mutateSet(entryID, setID) { $0.isWarmup.toggle() }
            } label: {
                Image(systemName: "flame")
                    .font(.body(13))
                    .foregroundStyle(isWarmup(entryID, setID) ? Color.carbs : Color.mutedForeground.opacity(0.4))
            }
            .buttonStyle(.plain)

            LabeledDecimalField(label: kind == .calistenia ? "lastre" : "kg",
                                value: weightBinding(entryID, setID))
            LabeledIntField(label: "reps", value: intBinding(entryID, setID, \.reps))
            if kind != .pesas {
                LabeledIntField(label: "seg", value: intBinding(entryID, setID, \.holdSeconds))
            }

            Button {
                mutateEntry(entryID) { e in
                    e.sets.removeAll { $0.id == setID }
                }
            } label: {
                Image(systemName: "xmark.circle.fill").font(.body(14)).foregroundStyle(Color.mutedForeground)
            }
            .buttonStyle(.plain)
        }
    }

    private func isWarmup(_ entryID: UUID, _ setID: UUID) -> Bool {
        draft.entries.first { $0.id == entryID }?.sets.first { $0.id == setID }?.isWarmup ?? false
    }

    private func mutateEntry(_ id: UUID, _ transform: (inout DraftExercise) -> Void) {
        guard let i = entryIndex(id) else { return }
        transform(&draft.entries[i])
    }

    private func mutateSet(_ entryID: UUID, _ setID: UUID, _ transform: (inout DraftSet) -> Void) {
        mutateEntry(entryID) { e in
            if let j = e.sets.firstIndex(where: { $0.id == setID }) { transform(&e.sets[j]) }
        }
    }

    private func weightBinding(_ entryID: UUID, _ setID: UUID) -> Binding<Double> {
        Binding(
            get: { draft.entries.first { $0.id == entryID }?.sets.first { $0.id == setID }?.weightKg ?? 0 },
            set: { newVal in mutateSet(entryID, setID) { $0.weightKg = newVal > 0 ? newVal : nil } }
        )
    }

    private func intBinding(_ entryID: UUID, _ setID: UUID,
                            _ keyPath: WritableKeyPath<DraftSet, Int?>) -> Binding<Int> {
        Binding(
            get: { draft.entries.first { $0.id == entryID }?.sets.first { $0.id == setID }?[keyPath: keyPath] ?? 0 },
            set: { newVal in mutateSet(entryID, setID) { $0[keyPath: keyPath] = newVal > 0 ? newVal : nil } }
        )
    }

    // MARK: - Guardar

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
    var onPick: (DraftExercise) -> Void

    @Environment(\.dismiss) private var dismiss
    @Query(sort: \GymExercise.name) private var exercises: [GymExercise]
    @State private var search = ""
    @State private var isMatching = false
    @State private var errorMessage: String?

    private var filtered: [GymExercise] {
        let q = search.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return exercises }
        return exercises.filter { $0.matches(q) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    TextField("Buscar o escribir nuevo…", text: $search)
                        .font(.body(15))
                        .padding(12)
                        .background(Color.card, in: .rect(cornerRadius: Radius.base))
                        .overlay(RoundedRectangle(cornerRadius: Radius.base).strokeBorder(Color.hairline))

                    if !filtered.isEmpty {
                        Card(padding: 0) {
                            VStack(spacing: 0) {
                                ForEach(Array(filtered.prefix(20).enumerated()), id: \.element.id) { index, ex in
                                    if index > 0 { Divider().overlay(Color.hairline).padding(.leading, 16) }
                                    Button {
                                        onPick(DraftExercise(name: ex.name, kind: ex.kind,
                                                             primary: ex.primaryMuscles,
                                                             secondary: ex.secondaryMuscles,
                                                             bankID: ex.id, sets: [DraftSet()]))
                                    } label: {
                                        HStack {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(ex.name).font(.body(14, weight: .medium))
                                                    .foregroundStyle(Color.appForeground)
                                                Text(ex.primaryMuscles.map(\.label).joined(separator: ", "))
                                                    .font(.body(11)).foregroundStyle(Color.mutedForeground)
                                            }
                                            Spacer()
                                            Image(systemName: ex.kind.icon)
                                                .font(.body(13)).foregroundStyle(Color.mutedForeground)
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
                        Button(action: createWithAI) {
                            Label(isMatching ? "Reconociendo…" : "Crear «\(search)» con IA",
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
            .navigationTitle("Ejercicio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func createWithAI(){
        errorMessage = nil
        guard let gemini = GeminiClient.fromKeychain() else {
            errorMessage = "Configura tu API key de Gemini en Ajustes."
            return
        }
        let name = search.trimmingCharacters(in: .whitespaces)
        isMatching = true
        Task {
            do {
                let match = try await gemini.matchExercise(name: name)
                var aliases = match.aliases ?? []
                // El nombre que escribió el usuario también es un alias válido.
                if match.canonical.lowercased() != name.lowercased(),
                   !aliases.contains(where: { $0.lowercased() == name.lowercased() }) {
                    aliases.append(name)
                }
                onPick(DraftExercise(
                    name: match.canonical,
                    kind: ExerciseKind(rawValue: match.kind ?? "") ?? .pesas,
                    primary: (match.primary ?? []).compactMap(MuscleGroup.init),
                    secondary: (match.secondary ?? []).compactMap(MuscleGroup.init),
                    aliases: aliases,
                    bankID: nil,
                    sets: [DraftSet()]))
            } catch {
                errorMessage = (error as? GeminiError)?.errorDescription ?? "No se pudo reconocer."
            }
            isMatching = false
        }
    }
}
