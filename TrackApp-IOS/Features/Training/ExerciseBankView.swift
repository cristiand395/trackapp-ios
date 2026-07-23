//
//  ExerciseBankView.swift
//  TrackApp-IOS
//
//  Banco de ejercicios propio: búsqueda por nombre O cualquier alias, creación con
//  reconocimiento IA (nombre canónico + alias + músculos) y edición completa.
//

import SwiftUI
import SwiftData

struct ExerciseBankView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \GymExercise.name) private var exercises: [GymExercise]

    @State private var search = ""
    @State private var isMatching = false
    @State private var errorMessage: String?
    @State private var editing: GymExercise?
    @State private var pendingDelete: GymExercise?

    private var filtered: [GymExercise] {
        let q = search.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return exercises }
        return exercises.filter { $0.matches(q) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Tu banco personal: solo los ejercicios que usas. Busca por cualquier nombre (español, inglés, el de tu gym) — los alias cuentan.")
                    .font(.body(12)).foregroundStyle(Color.mutedForeground)

                TextField("Buscar o escribir uno nuevo…", text: $search)
                    .font(.body(15))
                    .padding(12)
                    .background(Color.card, in: .rect(cornerRadius: Radius.base))
                    .overlay(RoundedRectangle(cornerRadius: Radius.base).strokeBorder(Color.hairline))

                if !search.trimmingCharacters(in: .whitespaces).isEmpty {
                    Button(action: createWithAI) {
                        Label(isMatching ? "Reconociendo…" : "Crear «\(search)» con IA", systemImage: "sparkles")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(isMatching)
                }
                if let errorMessage {
                    Text(errorMessage).font(.body(12)).foregroundStyle(Color.destructive)
                }

                if exercises.isEmpty {
                    Text("Aún no tienes ejercicios. Escribe uno arriba (ej: \"jalón al pecho\") y créalo con IA — o se crearán solos al registrar sesiones.")
                        .font(.body(13)).foregroundStyle(Color.mutedForeground)
                        .padding(.top, 8)
                } else if !filtered.isEmpty {
                    Card(padding: 0) {
                        VStack(spacing: 0) {
                            ForEach(Array(filtered.enumerated()), id: \.element.id) { index, ex in
                                if index > 0 { Divider().overlay(Color.hairline).padding(.leading, 16) }
                                row(ex)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: Metrics.contentMaxWidth)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Metrics.hPadding)
            .padding(.vertical, 20)
        }
        .background(Color.appBackground)
        .scrollDismissesKeyboard(.interactively)
        .keyboardDoneToolbar()
        .navigationTitle("Banco de ejercicios")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { ex in
            ExerciseEditorSheet(exercise: ex, onDone: { editing = nil })
        }
        .confirmationDialog(
            pendingDelete.map { "¿Borrar «\($0.name)»? El historial de sesiones se conserva." } ?? "",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Borrar", role: .destructive) {
                if let ex = pendingDelete { context.delete(ex); try? context.save() }
                pendingDelete = nil
            }
            Button("Cancelar", role: .cancel) { pendingDelete = nil }
        }
    }

    private func row(_ ex: GymExercise) -> some View {
        Button { editing = ex } label: {
            HStack(spacing: 12) {
                Image(systemName: ex.kind.icon)
                    .font(.body(15))
                    .foregroundStyle(Color.brand)
                    .frame(width: 34, height: 34)
                    .background(Color.brand.opacity(0.12), in: .rect(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 2) {
                    Text(ex.name).font(.body(14, weight: .medium)).foregroundStyle(Color.appForeground)
                    Text(subtitle(ex)).font(.body(11)).foregroundStyle(Color.mutedForeground).lineLimit(2)
                }
                Spacer(minLength: 8)
                Button { pendingDelete = ex } label: {
                    Image(systemName: "trash").font(.body(13)).foregroundStyle(Color.destructive)
                }
                .buttonStyle(.plain)
            }
            .padding(14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func subtitle(_ ex: GymExercise) -> String {
        var parts: [String] = []
        if !ex.primaryMuscles.isEmpty { parts.append(ex.primaryMuscles.map(\.label).joined(separator: ", ")) }
        if !ex.aliases.isEmpty { parts.append("alias: " + ex.aliases.joined(separator: ", ")) }
        return parts.isEmpty ? ex.kind.label : parts.joined(separator: " · ")
    }

    private func createWithAI() {
        errorMessage = nil
        guard let gemini = GeminiClient.fromKeychain() else {
            errorMessage = "Configura tu API key de Gemini en Ajustes."
            return
        }
        let name = search.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        // Evitar duplicados obvios.
        if let dup = exercises.first(where: { $0.matches(name) }) {
            errorMessage = "Parece que ya lo tienes: «\(dup.name)». Tócalo para editar sus alias."
            return
        }
        isMatching = true
        Task {
            do {
                let match = try await gemini.matchExercise(name: name)
                var aliases = match.aliases ?? []
                if match.canonical.lowercased() != name.lowercased(),
                   !aliases.contains(where: { $0.lowercased() == name.lowercased() }) {
                    aliases.append(name)
                }
                let ex = GymExercise(
                    name: match.canonical,
                    aliases: aliases,
                    kind: ExerciseKind(rawValue: match.kind ?? "") ?? .pesas,
                    primaryMuscles: (match.primary ?? []).compactMap(MuscleGroup.init),
                    secondaryMuscles: (match.secondary ?? []).compactMap(MuscleGroup.init))
                context.insert(ex)
                try? context.save()
                search = ""
                editing = ex   // revisar/ajustar lo que propuso la IA
            } catch {
                errorMessage = (error as? GeminiError)?.errorDescription ?? "No se pudo reconocer el ejercicio."
            }
            isMatching = false
        }
    }
}

// MARK: - Editor

struct ExerciseEditorSheet: View {
    @Bindable var exercise: GymExercise
    var onDone: () -> Void

    @Environment(\.modelContext) private var context
    @State private var aliasesText = ""
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    labeled("Nombre") {
                        TextField("Nombre", text: $exercise.name)
                            .font(.body(15, weight: .medium))
                    }
                    labeled("Alias (separados por coma)") {
                        TextField("lat pulldown, polea al pecho…", text: $aliasesText, axis: .vertical)
                            .lineLimit(2...4)
                            .font(.body(14))
                            .onChange(of: aliasesText) {
                                exercise.aliases = aliasesText
                                    .split(separator: ",")
                                    .map { $0.trimmingCharacters(in: .whitespaces) }
                                    .filter { !$0.isEmpty }
                            }
                    }

                    Picker("Tipo", selection: Binding(
                        get: { exercise.kind }, set: { exercise.kind = $0 })) {
                        ForEach(ExerciseKind.allCases) { k in Text(k.label).tag(k) }
                    }
                    .pickerStyle(.segmented)

                    muscleSelector("Músculos principales", selection: Binding(
                        get: { exercise.primaryMuscles }, set: { exercise.primaryMuscles = $0 }))
                    muscleSelector("Secundarios", selection: Binding(
                        get: { exercise.secondaryMuscles }, set: { exercise.secondaryMuscles = $0 }))

                    labeled("Incremento de carga (kg)") {
                        TextField("2.5", value: $exercise.incrementKg, format: .number)
                            .keyboardType(.decimalPad)
                            .font(.body(14))
                    }
                    Text("El incremento se usará para proponerte la siguiente carga (progresión).")
                        .font(.body(11)).foregroundStyle(Color.mutedForeground)
                }
                .padding(.horizontal, Metrics.hPadding)
                .padding(.vertical, 16)
            }
            .background(Color.appBackground)
            .scrollDismissesKeyboard(.interactively)
            .keyboardDoneToolbar()
            .navigationTitle("Editar ejercicio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") {
                        try? context.save()
                        onDone()
                    }
                }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                aliasesText = exercise.aliases.joined(separator: ", ")
            }
        }
        .presentationDetents([.large])
    }

    private func labeled<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased())
                .font(.body(11, weight: .semibold)).tracking(0.8)
                .foregroundStyle(Color.mutedForeground)
            content()
                .padding(12)
                .background(Color.card, in: .rect(cornerRadius: Radius.base))
                .overlay(RoundedRectangle(cornerRadius: Radius.base).strokeBorder(Color.hairline))
        }
    }

    private func muscleSelector(_ title: String, selection: Binding<[MuscleGroup]>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased())
                .font(.body(11, weight: .semibold)).tracking(0.8)
                .foregroundStyle(Color.mutedForeground)
            FlowLayout(spacing: 8) {
                ForEach(MuscleGroup.allCases) { m in
                    Button(m.label) {
                        if let i = selection.wrappedValue.firstIndex(of: m) {
                            selection.wrappedValue.remove(at: i)
                        } else {
                            selection.wrappedValue.append(m)
                        }
                    }
                    .buttonStyle(ChipButtonStyle(selected: selection.wrappedValue.contains(m)))
                }
            }
        }
    }
}
