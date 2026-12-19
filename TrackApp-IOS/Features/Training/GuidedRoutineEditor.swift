//
//  GuidedRoutineEditor.swift
//  TrackApp-IOS
//
//  Rutinas guiadas editables (mockup previews/2026-12-11-rutinas-editables.html):
//  fila de la lista, editor de la rutina, selector de ejercicios del banco y hoja
//  de cada ejercicio dentro de la rutina (método, series, lados, peso y consejos).
//

import SwiftData
import SwiftUI

// MARK: - Miniatura del dibujo

/// Dibujo quieto en su postura final, o «Sin dibujo» si el ejercicio aún no tiene.
struct FigureThumb: View {
    let figure: ExerciseFigure?
    var width: CGFloat = 64
    var height: CGFloat = 48

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12).fill(Color.muted)
            if let figure {
                // Sin animación: en listas largas basta la postura.
                // El dibujo ocupa el centro del lienzo: se amplía para que se lea en pequeño.
                StickFigureView(figure: figure, still: true)
                    .scaleEffect(1.3, anchor: .bottom)
                    .padding(.bottom, 4)
            } else {
                Text("Sin dibujo").font(.body(10, weight: .semibold)).foregroundStyle(Color.mutedForeground)
            }
        }
        .frame(width: width, height: height)
        .clipShape(.rect(cornerRadius: 12))
    }
}

// MARK: - Fila en «Mis rutinas»

struct GuidedRoutineRow: View {
    let routine: GuidedRoutine
    let figure: ExerciseFigure?
    var inProgress = false
    var editing = false

    var body: some View {
        Card {
            HStack(spacing: 12) {
                FigureThumb(figure: figure)
                VStack(alignment: .leading, spacing: 2) {
                    Text(routine.name).font(.body(15, weight: .semibold)).foregroundStyle(Color.appForeground)
                    Text(inProgress ? "En curso · toca para seguir" : routine.subtitle)
                        .font(.body(12)).foregroundStyle(inProgress ? Color.brandText : Color.mutedForeground)
                        .lineLimit(2)
                    HStack(spacing: 6) {
                        if routine.hasLadder {
                            Pill(text: "Escalera", systemImage: "stairs", font: .body(11, weight: .semibold))
                        } else if let first = routine.items.first {
                            Pill(text: first.dose, color: .kcal, font: .body(11, weight: .semibold))
                        }
                        if let place = routine.placeName {
                            Pill(text: place, systemImage: "house.fill", color: .protein, font: .body(11, weight: .semibold))
                        }
                    }
                    .padding(.top, 3)
                }
                Spacer(minLength: 4)
                Image(systemName: editing ? "pencil.circle.fill" : "chevron.right")
                    .font(.body(editing ? 22 : 14))
                    .foregroundStyle(editing ? Color.brand : Color.mutedForeground)
            }
        }
    }
}

// MARK: - Editor de la rutina

struct GuidedRoutineEditor: View {
    @State var routine: GuidedRoutine
    let isNew: Bool
    var onClose: () -> Void

    @Environment(AppSettings.self) private var settings
    @Query(sort: \GymExercise.name) private var exercises: [GymExercise]
    @State private var picking: Bool? // true = calentamiento
    @State private var editingItem: ItemRef?
    @State private var confirmDelete = false

    struct ItemRef: Identifiable, Hashable {
        let id: UUID
        let warmup: Bool
    }

    private var place: GymPlace? {
        settings.training.places.first { $0.id == routine.placeID }
            ?? settings.training.places.first { $0.name == routine.placeName }
    }

    private var bank: [String: GymExercise] {
        Dictionary(exercises.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Nombre").font(.body(13, weight: .medium)).foregroundStyle(Color.mutedForeground)
                        TextField("Espalda en casa", text: $routine.name).font(.body(15))
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Dónde").font(.body(13, weight: .medium)).foregroundStyle(Color.mutedForeground)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(settings.training.places) { p in
                                    Button(p.name) {
                                        routine.placeID = p.id
                                        routine.placeName = p.name
                                    }
                                    .buttonStyle(ChipButtonStyle(selected: p.id == place?.id))
                                }
                                Button("Cualquiera") {
                                    routine.placeID = nil
                                    routine.placeName = nil
                                }
                                .buttonStyle(ChipButtonStyle(selected: place == nil))
                            }
                        }
                        if let place {
                            Text("El banco solo te ofrece lo que se puede hacer con el material de \(place.name).")
                                .font(.body(12)).foregroundStyle(Color.mutedForeground)
                        }
                    }
                }

                itemsSection(warmup: true)
                itemsSection(warmup: false)

                Section {
                    TextField("Una nota por línea", text: Binding(
                        get: { routine.notes.joined(separator: "\n") },
                        set: { routine.notes = $0.components(separatedBy: "\n") }), axis: .vertical)
                        .font(.body(14))
                } header: { Text("Notas de la rutina") }

                if !isNew {
                    Section {
                        Button("Borrar rutina", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.appBackground)
            .navigationTitle(isNew ? "Nueva rutina" : "Editar rutina")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { onClose() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") { save() }
                        .disabled(routine.name.trimmingCharacters(in: .whitespaces).isEmpty || routine.items.isEmpty)
                }
            }
            .sheet(item: Binding(get: { picking.map { PickTarget(warmup: $0) } }, set: { picking = $0?.warmup })) { target in
                RoutineExercisePicker(place: place, already: Set((target.warmup ? routine.warmup : routine.items).map(\.bankName))) { picked in
                    let new = picked.map { ex -> GuidedRoutine.Item in
                        var item = GuidedRoutine.Item(bank: ex)
                        if target.warmup { item.rounds = 1; item.zone = nil; item.low = 10; item.high = 12 }
                        return item
                    }
                    if target.warmup { routine.warmup += new } else { routine.items += new }
                    picking = nil
                }
            }
            .sheet(item: $editingItem) { ref in
                GuidedItemSheet(item: binding(ref), bank: bank[itemValue(ref)?.bankName ?? ""], warmup: ref.warmup,
                                onRemove: {
                                    editingItem = nil
                                    if ref.warmup { routine.warmup.removeAll { $0.id == ref.id } } else {
                                        routine.items.removeAll { $0.id == ref.id }
                                    }
                                },
                                onDone: { editingItem = nil })
            }
            .confirmationDialog("¿Borrar «\(routine.name)»?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Borrar", role: .destructive) {
                    GuidedRoutineStore.shared.delete(routine.id)
                    onClose()
                }
            } message: { Text("Las sesiones que ya hiciste con ella se quedan en el historial.") }
        }
    }

    private struct PickTarget: Identifiable {
        let warmup: Bool
        var id: Bool { warmup }
    }

    private func itemsSection(warmup: Bool) -> some View {
        let list = warmup ? routine.warmup : routine.items
        let secs = list.map { $0.seconds(warmup: warmup) }.reduce(0, +)
        return Section {
            ForEach(list) { item in
                Button { editingItem = ItemRef(id: item.id, warmup: warmup) } label: {
                    HStack(spacing: 12) {
                        FigureThumb(figure: ExerciseDefaults.figure(bankName: item.bankName, seedID: bank[item.bankName]?.seedID))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.name).font(.body(15, weight: .semibold)).foregroundStyle(Color.appForeground)
                            Text(([warmup ? nil : item.zone, item.method == .ladder
                                   ? "Escalera \(item.rounds) × 3-7" + (item.perSide ? " por \(item.sideName)" : "") : item.dose,
                                   item.load == .none ? nil : item.load.label]
                                    .compactMap { $0 }.filter { !$0.isEmpty }).joined(separator: " · "))
                                .font(.body(12)).foregroundStyle(Color.mutedForeground)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .onMove { from, to in
                if warmup { routine.warmup.move(fromOffsets: from, toOffset: to) } else { routine.items.move(fromOffsets: from, toOffset: to) }
            }
            .onDelete { idx in
                if warmup { routine.warmup.remove(atOffsets: idx) } else { routine.items.remove(atOffsets: idx) }
            }
            Button { picking = warmup } label: {
                Label("Añadir del banco", systemImage: "plus.circle").font(.body(15, weight: .semibold))
                    .foregroundStyle(Color.brandText)
            }
        } header: {
            HStack {
                Text(warmup ? "Calentamiento" : "Ejercicios")
                Spacer()
                if !list.isEmpty { Text("\(warmup ? "" : "≈ ")\(max(1, (secs + 30) / 60)) min") }
            }
        } footer: {
            if !warmup {
                Text("Toca un ejercicio para cambiar método, series o peso. Mantén pulsado y arrastra para ordenar; desliza para quitar.")
            }
        }
    }

    private func itemValue(_ ref: ItemRef) -> GuidedRoutine.Item? {
        (ref.warmup ? routine.warmup : routine.items).first { $0.id == ref.id }
    }

    private func binding(_ ref: ItemRef) -> Binding<GuidedRoutine.Item> {
        Binding(get: { itemValue(ref) ?? GuidedRoutine.Item(bankName: "", name: "") },
                set: { new in
                    if ref.warmup, let i = routine.warmup.firstIndex(where: { $0.id == ref.id }) { routine.warmup[i] = new }
                    if !ref.warmup, let i = routine.items.firstIndex(where: { $0.id == ref.id }) { routine.items[i] = new }
                })
    }

    private func save() {
        routine.name = routine.name.trimmingCharacters(in: .whitespaces)
        routine.notes = routine.notes.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        GuidedRoutineStore.shared.upsert(routine)
        onClose()
    }
}

// MARK: - Añadir del banco

struct RoutineExercisePicker: View {
    let place: GymPlace?
    /// Ya están en esa parte de la rutina.
    let already: Set<String>
    var onPick: ([GymExercise]) -> Void

    @Environment(\.dismiss) private var dismiss
    @Query(sort: \GymExercise.name) private var exercises: [GymExercise]
    @State private var search = ""
    @State private var group: MuscleGroup?
    @State private var onlyPlace = true
    @State private var selected: [GymExercise] = []

    /// El banco de pesas no cuenta: en casa hace de banco una silla o el suelo.
    private func gear(_ ex: GymExercise) -> [Equipment] {
        ([ex.equipment] + ex.extraEquipment).filter { $0 != .banco || ex.equipment == .banco }
    }

    private func allowed(_ ex: GymExercise) -> Bool {
        gear(ex).allSatisfy { place?.has($0) ?? true }
    }

    var body: some View {
        let list = GymExercise.search(search, in: exercises).filter { ex in
            (group == nil || ex.involvement.first?.muscle.group == group) && (!onlyPlace || allowed(ex))
        }
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    TextField("Buscar: «remo», «dorsal», «row»…", text: $search)
                        .autocorrectionDisabled()
                        .font(.body(15))
                        .padding(12)
                        .background(Color.card, in: .rect(cornerRadius: Radius.base))
                        .overlay(RoundedRectangle(cornerRadius: Radius.base).strokeBorder(Color.hairline))
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(MuscleGroup.allCases.filter { $0 != .cuello }) { g in
                                Button(g.label) { group = group == g ? nil : g }
                                    .buttonStyle(ChipButtonStyle(selected: group == g))
                            }
                        }
                    }
                    if let place {
                        Toggle("Solo lo que puedo hacer en \(place.name)", isOn: $onlyPlace)
                            .font(.body(15)).tint(Color.brand)
                    }
                    if list.isEmpty {
                        Text("Nada con ese filtro.").font(.body(13)).foregroundStyle(Color.mutedForeground)
                    } else {
                        Card(padding: 0) {
                            LazyVStack(spacing: 0) {
                                ForEach(Array(list.enumerated()), id: \.element.id) { index, ex in
                                    if index > 0 { Divider().overlay(Color.hairline).padding(.leading, 90) }
                                    row(ex)
                                }
                            }
                        }
                    }
                    Text("Cada ejercicio trae su dibujo (si lo tiene), los músculos y el material.")
                        .font(.body(12)).foregroundStyle(Color.mutedForeground)
                }
                .padding(.horizontal, Metrics.hPadding)
                .padding(.vertical, 16)
            }
            .background(Color.appBackground)
            .navigationTitle("Añadir del banco")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo (\(selected.count))") { onPick(selected) }.disabled(selected.isEmpty)
                }
            }
        }
        .halfSheet([.large])
    }

    private func row(_ ex: GymExercise) -> some View {
        let on = selected.contains { $0.id == ex.id }
        let ok = allowed(ex)
        let missing = gear(ex).filter { !(place?.has($0) ?? true) }
        let muscles = ex.involvement.prefix(2).map { "\($0.muscle.label) \($0.pct) %" }
        let gear = ([ex.equipment] + ex.extraEquipment).filter { $0 != .pesoCorporal && $0 != .otro }.map(\.label)
        return Button {
            if on { selected.removeAll { $0.id == ex.id } } else { selected.append(ex) }
        } label: {
            HStack(spacing: 12) {
                FigureThumb(figure: ExerciseDefaults.figure(bankName: ex.name, seedID: ex.seedID))
                VStack(alignment: .leading, spacing: 3) {
                    Text(ex.name).font(.body(15, weight: .semibold)).foregroundStyle(Color.appForeground)
                    Text(ok || place == nil
                         ? (muscles + [gear.isEmpty ? "Sin material" : gear.joined(separator: ", ")]).joined(separator: " · ")
                         : "Falta en \(place?.name ?? ""): " + missing.map { $0.label.lowercased() }.joined(separator: ", "))
                        .font(.body(12)).foregroundStyle(Color.mutedForeground)
                    if already.contains(ex.name) {
                        Text("Ya está en la rutina").font(.body(11, weight: .medium)).foregroundStyle(Color.brandText)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.body(24))
                    .foregroundStyle(on ? Color.brand : Color.mutedForeground.opacity(0.6))
            }
            .padding(12)
            .contentShape(Rectangle())
            .opacity(ok ? 1 : 0.5)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Ejercicio dentro de la rutina

struct GuidedItemSheet: View {
    @Binding var item: GuidedRoutine.Item
    let bank: GymExercise?
    let warmup: Bool
    var onRemove: () -> Void
    var onDone: () -> Void

    @State private var tipsText = ""
    @State private var editingTips = false

    private var cues: [String] {
        ExerciseDefaults.cues(bankName: item.bankName, bank: bank, tips: GuidedRoutineStore.shared.tips)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Metrics.sectionSpacing) {
                    Group {
                        if let figure = ExerciseDefaults.figure(bankName: item.bankName, seedID: bank?.seedID) {
                            StickFigureView(figure: figure).frame(maxWidth: .infinity).padding(.vertical, 8)
                        } else {
                            Text("Este ejercicio aún no tiene dibujo.").font(.body(13))
                                .foregroundStyle(Color.mutedForeground).frame(maxWidth: .infinity, minHeight: 80)
                        }
                    }
                    .background(Color.card, in: .rect(cornerRadius: Radius.card))
                    .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Color.hairline))

                    Card { methodCard }
                    Card { settingsCard }

                    SectionHeader("Cómo se hace · del banco")
                    Card { tipsCard }
                }
                .padding(.horizontal, Metrics.hPadding)
                .padding(.vertical, 16)
            }
            .background(Color.appBackground)
            .navigationTitle(item.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Quitar", role: .destructive) { onRemove() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") {
                        if editingTips { GuidedRoutineStore.shared.setTips(tipsText.components(separatedBy: "\n"), for: item.bankName) }
                        onDone()
                    }
                }
            }
        }
        .halfSheet([.large])
    }

    private var methodCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Método").font(.body(13, weight: .medium)).foregroundStyle(Color.mutedForeground)
            Picker("Método", selection: Binding(get: { item.method }, set: { m in
                guard m != item.method else { return }
                item.method = m
                switch m {
                case .ladder: item.rounds = 2; item.low = 10; item.high = 12
                case .sets: item.rounds = 3; item.low = 10; item.high = 12
                case .time: item.rounds = 2; item.low = 30; item.high = 40
                }
            })) {
                ForEach(GuidedRoutine.Method.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            if item.method == .ladder {
                HStack(alignment: .bottom, spacing: 6) {
                    ForEach(SetMethods.ladderPattern, id: \.self) { n in
                        Text("\(n)").font(.body(12, weight: .semibold)).foregroundStyle(Color.brandText)
                            .padding(.bottom, 3)
                            .frame(maxWidth: .infinity)
                            .frame(height: CGFloat(n) / 7 * 46, alignment: .bottom)
                            .background(Color.brand.opacity(0.22), in: .rect(cornerRadius: 5))
                    }
                    Text("×\(item.rounds)").font(.body(12)).foregroundStyle(Color.mutedForeground)
                }
                .frame(height: 46, alignment: .bottom)
                Text("15 s entre tramos · 2,5 min entre escaleras · peso de \(item.range) reps.")
                    .font(.body(12)).foregroundStyle(Color.mutedForeground)
                Toggle(isOn: Binding(get: { item.ladderAuto == true }, set: { item.ladderAuto = $0 ? true : nil })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Automática en el reloj").font(.body(15, weight: .medium))
                        Text("Cada tramo se da por hecho solo (3 s por rep) y sigue el descanso, sin tocar «Hecho».")
                            .font(.body(12)).foregroundStyle(Color.mutedForeground)
                    }
                }
                .tint(Color.brand)
            }
        }
    }

    private var settingsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Stepper("\(item.method == .ladder ? "Escaleras" : "Series"): \(item.rounds)", value: $item.rounds, in: 1...10)
            Stepper("\(item.method == .time ? "Segundos" : "Reps"): desde \(item.low)",
                    value: Binding(get: { item.low }, set: { item.low = $0; item.high = max(item.high, $0) }),
                    in: 1...(item.method == .time ? 600 : 50), step: item.method == .time ? 5 : 1)
            Stepper("hasta \(item.high)\(item.method == .time ? " s" : " reps")",
                    value: Binding(get: { item.high }, set: { item.high = $0; item.low = min(item.low, $0) }),
                    in: 1...(item.method == .time ? 600 : 50), step: item.method == .time ? 5 : 1)
            if item.method != .ladder {
                Stepper("Descanso: \(item.rest(warmup: warmup)) s",
                        value: Binding(get: { item.rest(warmup: warmup) }, set: { item.restSeconds = $0 }),
                        in: 0...300, step: 15)
            }
            Divider().overlay(Color.hairline)
            Toggle("Por lado", isOn: $item.perSide).tint(Color.brand)
            if item.perSide {
                LabeledContent("Cada lado es") {
                    Picker("Cada lado es", selection: $item.sideName) {
                        ForEach(["lado", "brazo", "pierna"], id: \.self) { Text($0).tag($0) }
                    }
                    .labelsHidden()
                }
            }
            LabeledContent("Con peso") {
                Picker("Con peso", selection: $item.load) {
                    ForEach(GuidedRoutine.Load.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .labelsHidden()
            }
            if item.load == .extra {
                TextField("Cómo poner el lastre", text: Binding(get: { item.loadHow ?? "" },
                                                                set: { item.loadHow = $0.isEmpty ? nil : $0 }),
                          axis: .vertical)
                    .font(.body(14))
                Toggle("Lastre puesto al empezar", isOn: $item.startWeighted).tint(Color.brand)
            }
            Divider().overlay(Color.hairline)
            LabeledContent("Nombre en la rutina") {
                TextField(item.bankName, text: $item.name).multilineTextAlignment(.trailing)
            }
            if !warmup {
                LabeledContent("Zona en esta rutina") {
                    TextField("Dorsal", text: Binding(get: { item.zone ?? "" }, set: { item.zone = $0.isEmpty ? nil : $0 }))
                        .multilineTextAlignment(.trailing)
                }
            }
        }
        .font(.body(15))
    }

    private var tipsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            if editingTips {
                TextField("Un consejo por línea", text: $tipsText, axis: .vertical).font(.body(14))
            } else if cues.isEmpty {
                Text("Sin consejos todavía.").font(.body(14)).foregroundStyle(Color.mutedForeground)
            } else {
                ForEach(Array(cues.enumerated()), id: \.offset) { _, cue in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("•").foregroundStyle(Color.mutedForeground)
                        Text(cue).font(.body(14)).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Divider().overlay(Color.hairline)
            HStack {
                Button {
                    if editingTips {
                        GuidedRoutineStore.shared.setTips(tipsText.components(separatedBy: "\n"), for: item.bankName)
                    } else {
                        tipsText = cues.joined(separator: "\n")
                    }
                    editingTips.toggle()
                } label: {
                    Label(editingTips ? "Ver consejos" : "Editar consejos", systemImage: "pencil")
                        .font(.body(15, weight: .semibold)).foregroundStyle(Color.brandText)
                }
                Spacer()
                Text("Valen en todas las rutinas").font(.body(12)).foregroundStyle(Color.mutedForeground)
            }
        }
    }
}
