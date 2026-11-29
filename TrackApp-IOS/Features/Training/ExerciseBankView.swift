//
//  ExerciseBankView.swift
//  TrackApp-IOS
//
//  Banco de ejercicios: precargado + propios. Búsqueda por nombre O cualquier alias,
//  filtro por grupo muscular y equipo, creación con IA y edición completa.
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
    @State private var detail: GymExercise?
    @State private var pendingDelete: GymExercise?
    @State private var duplicate: DuplicatePrompt?
    @State private var groupFilter: MuscleGroup?
    @State private var equipmentFilter: Equipment?
    @State private var onlyHere = false
    @Environment(AppSettings.self) private var settings

    private var filtered: [GymExercise] {
        let place = settings.training.activePlace
        return GymExercise.search(search, in: exercises).filter { ex in
            (!onlyHere || place?.allows(ex.equipment, extra: ex.extraEquipment) ?? true)
                && (groupFilter == nil || ex.primaryMuscles.contains { $0.group == groupFilter })
                && (equipmentFilter == nil || ex.equipment == equipmentFilter
                    || ex.extraEquipment.contains { $0 == equipmentFilter })
        }
    }

    private var isSearching: Bool { !search.trimmingCharacters(in: .whitespaces).isEmpty }

    /// Secciones por grupo del músculo con más implicación.
    private func sections(_ items: [GymExercise]) -> [(group: MuscleGroup?, items: [GymExercise])] {
        let grouped = Dictionary(grouping: items) { $0.involvement.first?.muscle.group }
        var out: [(MuscleGroup?, [GymExercise])] = MuscleGroup.allCases.compactMap { g in
            grouped[g].map { (g, $0) }
        }
        if let loose = grouped[nil] { out.append((nil, loose)) }
        return out
    }

    private var usedEquipment: [Equipment] {
        let used = Set(exercises.map(\.equipment))
        return Equipment.allCases.filter(used.contains)
    }

    var body: some View {
        let filtered = self.filtered   // la búsqueda difusa, una vez por render
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("\(exercises.count) ejercicios. Busca por cualquier nombre (español, inglés, el de tu gym): los alias cuentan.")
                    .font(.body(12)).foregroundStyle(Color.mutedForeground)

                TextField("Buscar o escribir uno nuevo…", text: $search)
                    .font(.body(15))
                    .padding(12)
                    .background(Color.card, in: .rect(cornerRadius: Radius.base))
                    .overlay(RoundedRectangle(cornerRadius: Radius.base).strokeBorder(Color.hairline))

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

                if exercises.isEmpty {
                    Text("Aún no tienes ejercicios. Escribe uno arriba (ej: \"jalón al pecho\") y créalo con IA — o se crearán solos al registrar sesiones.")
                        .font(.body(13)).foregroundStyle(Color.mutedForeground)
                        .padding(.top, 8)
                } else {
                    filterChips
                    if filtered.isEmpty {
                        Text("Sin resultados con estos filtros.")
                            .font(.body(13)).foregroundStyle(Color.mutedForeground)
                    }
                    if isSearching {
                        Card(padding: 0) {
                            LazyVStack(spacing: 0) {
                                ForEach(Array(filtered.prefix(40).enumerated()), id: \.element.id) { index, ex in
                                    if index > 0 { Divider().overlay(Color.hairline).padding(.leading, 16) }
                                    row(ex)
                                }
                            }
                        }
                    } else {
                    ForEach(sections(filtered), id: \.group) { section in
                        VStack(alignment: .leading, spacing: 6) {
                            Text("\((section.group?.label ?? "Sin músculos").uppercased()) · \(section.items.count)")
                                .font(.body(11, weight: .semibold)).tracking(0.8)
                                .foregroundStyle(Color.mutedForeground)
                            Card(padding: 0) {
                                LazyVStack(spacing: 0) {
                                    ForEach(Array(section.items.enumerated()), id: \.element.id) { index, ex in
                                        if index > 0 { Divider().overlay(Color.hairline).padding(.leading, 16) }
                                        row(ex)
                                    }
                                }
                            }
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
        .duplicatePrompt($duplicate, onUse: { ex, prompt in
            ex.learnAlias(prompt.typed)
            try? context.save()
            search = ""
            editing = ex
        }, onCreate: { prompt in
            if let match = prompt.match {
                insert(ExerciseCreator.draft(from: match, typed: prompt.typed, exercises: exercises))
            } else {
                createWithAI(force: true)
            }
        })
        .sheet(item: $editing) { ex in
            ExerciseEditorSheet(exercise: ex, onDone: { editing = nil })
        }
        .sheet(item: $detail) { ex in ExerciseDetailSheet(exercise: ex) }
        .confirmationDialog(
            pendingDelete.map { "¿Borrar «\($0.name)»? El historial de sesiones se conserva." } ?? "",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Borrar", role: .destructive) {
                if let ex = pendingDelete {
                    ExerciseSeeder.markDeleted(ex)
                    context.delete(ex)
                    try? context.save()
                }
                pendingDelete = nil
            }
            Button("Cancelar", role: .cancel) { pendingDelete = nil }
        }
    }

    private var filterChips: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Button("Todos") { groupFilter = nil }
                        .buttonStyle(ChipButtonStyle(selected: groupFilter == nil))
                    ForEach(MuscleGroup.allCases) { g in
                        Button(g.label) { groupFilter = groupFilter == g ? nil : g }
                            .buttonStyle(ChipButtonStyle(selected: groupFilter == g))
                    }
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    if let place = settings.training.activePlace {
                        Button { onlyHere.toggle() } label: {
                            Label("Solo \(place.name)", systemImage: "mappin.and.ellipse")
                        }
                        .buttonStyle(ChipButtonStyle(selected: onlyHere))
                    }
                    Button("Cualquier equipo") { equipmentFilter = nil }
                        .buttonStyle(ChipButtonStyle(selected: equipmentFilter == nil))
                    ForEach(usedEquipment) { e in
                        Button { equipmentFilter = equipmentFilter == e ? nil : e } label: {
                            Label(e.label, systemImage: e.icon)
                        }
                        .buttonStyle(ChipButtonStyle(selected: equipmentFilter == e))
                    }
                }
            }
        }
    }

    private func row(_ ex: GymExercise) -> some View {
        Button { detail = ex } label: {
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
        if ex.equipment != .otro { parts.append(ex.equipment.label) }
        if !ex.primaryMuscles.isEmpty { parts.append(ex.primaryMuscles.map(\.label).joined(separator: ", ")) }
        if !ex.aliases.isEmpty { parts.append("alias: " + ex.aliases.joined(separator: ", ")) }
        return parts.isEmpty ? ex.kind.label : parts.joined(separator: " · ")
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
        guard !typed.isEmpty else { return }
        isMatching = true
        Task {
            do {
                switch try await ExerciseCreator.resolve(typed: typed, force: force,
                                                         exercises: exercises, gemini: gemini) {
                case .askDuplicate(let prompt): duplicate = prompt
                case .created(let entry): insert(entry)
                }
            } catch {
                errorMessage = (error as? GeminiError)?.errorDescription ?? "No se pudo reconocer el ejercicio."
            }
            isMatching = false
        }
    }

    private func insert(_ entry: DraftExercise) {
        let ex = entry.makeBankExercise()
        context.insert(ex)
        try? context.save()
        search = ""
        editing = ex   // revisar/ajustar lo que propuso la IA
    }
}

// MARK: - Editor

struct ExerciseEditorSheet: View {
    @Bindable var exercise: GymExercise
    var onDone: () -> Void

    @Environment(\.modelContext) private var context
    @State private var aliasesText = ""
    @State private var loaded = false
    @State private var snapshot: [String] = []

    /// Huella de lo editable: si cambia, el seeder deja de actualizar este ejercicio.
    private var fingerprint: [String] {
        [exercise.name, exercise.aliases.joined(separator: "|"), exercise.kindRaw,
         exercise.equipmentRaw, exercise.family ?? "",
         zip(exercise.involvementMusclesRaw, exercise.involvementPcts).map { "\($0)\($1)" }.joined(separator: ",")]
    }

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

                    labeled("Equipo") {
                        Picker("Equipo", selection: Binding(
                            get: { exercise.equipment }, set: { exercise.equipment = $0 })) {
                            ForEach(Equipment.allCases) { e in Label(e.label, systemImage: e.icon).tag(e) }
                        }
                        .pickerStyle(.menu)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    labeled("Familia (variantes)") {
                        TextField("Press banca, Remo, Sentadilla…", text: Binding(
                            get: { exercise.family ?? "" },
                            set: { exercise.family = $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }))
                            .font(.body(14))
                    }

                    involvementEditor

                    if !exercise.instructions.isEmpty {
                        labeled("Técnica") {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(Array(exercise.instructions.enumerated()), id: \.offset) { i, step in
                                    Text("\(i + 1). \(step)").font(.body(13))
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                ForEach(exercise.tips, id: \.self) { tip in
                                    Label(tip, systemImage: "lightbulb")
                                        .font(.body(12)).foregroundStyle(Color.mutedForeground)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }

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
                    Button("Listo", action: onDone)   // guarda en onDisappear
                }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                aliasesText = exercise.aliases.joined(separator: ", ")
                snapshot = fingerprint
            }
            .onDisappear(perform: commitEdits)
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

    private func commitEdits() {
        exercise.involvement = exercise.involvement   // normaliza a 100
        if !snapshot.isEmpty, fingerprint != snapshot { exercise.userEdited = true }
        try? context.save()
    }

    /// Implicación por músculo con pasos de 5 %. Al guardar se reescala a 100.
    private var involvementEditor: some View {
        let shares = exercise.involvement
        let total = shares.reduce(0) { $0 + $1.pct }
        let unused = Muscle.allCases.filter { m in !shares.contains { $0.muscle == m } }
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("IMPLICACIÓN MUSCULAR")
                    .font(.body(11, weight: .semibold)).tracking(0.8)
                    .foregroundStyle(Color.mutedForeground)
                Spacer()
                Text("total \(total)%")
                    .font(.body(11)).monospacedDigit()
                    .foregroundStyle(total == 100 ? Color.mutedForeground : Color.carbs)
            }
            Card(padding: 12) {
                VStack(spacing: 8) {
                    ForEach(shares) { share in
                        HStack(spacing: 8) {
                            Text(share.muscle.label).font(.body(13))
                            Spacer()
                            Stepper(value: Binding(
                                get: { share.pct },
                                set: { setPct(share.muscle, $0) }
                            ), in: 0...100, step: 5) {
                                Text("\(share.pct)%").font(.body(13, weight: .medium)).monospacedDigit()
                                    .frame(maxWidth: .infinity, alignment: .trailing)
                            }
                            .frame(width: 150)
                        }
                    }
                    Menu {
                        ForEach(unused) { m in
                            Button(m.label) { setPct(m, 10) }
                        }
                    } label: {
                        Label("Añadir músculo", systemImage: "plus")
                            .font(.body(12, weight: .medium)).foregroundStyle(Color.brandText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            Text("Se reescala a 100 % al pulsar Listo. Principal: ≥ \(MuscleShare.primaryThreshold) %.")
                .font(.body(11)).foregroundStyle(Color.mutedForeground)
        }
    }

    /// Cambia el % sin normalizar (para que el stepper no salte); 0 lo quita.
    private func setPct(_ muscle: Muscle, _ pct: Int) {
        var raws = exercise.involvementMusclesRaw
        var pcts = exercise.involvementPcts
        if let i = raws.firstIndex(of: muscle.rawValue) {
            if pct <= 0 { raws.remove(at: i); pcts.remove(at: i) } else { pcts[i] = pct }
        } else if pct > 0 {
            raws.append(muscle.rawValue); pcts.append(pct)
        }
        exercise.involvementMusclesRaw = raws
        exercise.involvementPcts = pcts
    }
}
