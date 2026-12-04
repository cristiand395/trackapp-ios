//
//  TrainingSettingsView.swift
//  TrackApp-IOS
//
//  "Ajustes del entrenamiento": rutina, metas, estilo, estructura, músculos,
//  opciones y herramientas. Cada fila abre su editor. Las opciones que solo
//  tienen sentido al recomendar entrenos llevan la marca "recomendaciones".
//

import SwiftUI
import SwiftData

struct TrainingSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Query(sort: \GymExercise.name) private var bank: [GymExercise]

    var body: some View {
        @Bindable var settings = settings
        let p = settings.training
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                section("Rutina") {
                    row("dumbbell", "Rutina", p.routine.label, future: true) {
                        ChoiceEditor(title: "Rutina", selection: $settings.training.routine,
                                     label: \.label, detail: \.detail)
                    }
                }
                section("Metas") {
                    row("target", "Objetivo", p.goal.label, future: true) {
                        ChoiceEditor(title: "Objetivo", selection: $settings.training.goal, label: \.label)
                    }
                    row("calendar", "Objetivo semanal", "\(p.weeklySessions) sesiones") {
                        NumberEditor(title: "Objetivo semanal", value: $settings.training.weeklySessions,
                                     range: 1...7, step: 1, unit: "sesiones por semana",
                                     note: "Se muestra en «Semana por músculo» para ver cuántas llevas.")
                    }
                }
                section("Estilo de entrenamiento") {
                    row("chart.bar", "Experiencia", p.experience.label, future: true) {
                        ChoiceEditor(title: "Experiencia", selection: $settings.training.experience, label: \.label)
                    }
                    row("shuffle", "Nivel de variedad", p.variety.label, future: true) {
                        ChoiceEditor(title: "Nivel de variedad", selection: $settings.training.variety,
                                     label: \.label, detail: \.detail)
                    }
                }
                section("Estructura") {
                    row("timer", "Duración", "\(p.durationMin) min", future: true) {
                        NumberEditor(title: "Duración", value: $settings.training.durationMin,
                                     range: 15...120, step: 5, unit: "minutos por sesión")
                    }
                    row("square.stack.3d.up", "Número de series", "\(p.setsPerExercise)") {
                        NumberEditor(title: "Número de series", value: $settings.training.setsPerExercise,
                                     range: 1...8, step: 1, unit: "series por ejercicio",
                                     note: "Al añadir un ejercicio a la sesión se crean estas series.")
                    }
                    row("list.number", "Rangos de repeticiones",
                        p.repRanges.isEmpty ? "Ninguno" : RepRange.allCases.filter { p.repRanges.contains($0) }.map(\.label).joined(separator: ", ")) {
                        MultiChoiceEditor(title: "Rangos de repeticiones", selection: $settings.training.repRanges,
                                          options: RepRange.allCases, label: \.label,
                                          note: "El primero marcado es el rango de la progresión: llega al tope en todas las series y la app te sube el peso.")
                    }
                    row("chart.line.uptrend.xyaxis", "Progresión de repeticiones", p.repProgression.label, future: true) {
                        ChoiceEditor(title: "Progresión de repeticiones", selection: $settings.training.repProgression,
                                     label: \.label, detail: \.detail)
                    }
                    row("arrow.down.right", "Periodos de descarga",
                        p.deloadEveryWeeks.map { "Cada \($0) semanas" } ?? "Solo si bajas de rendimiento") {
                        DeloadEditor(value: $settings.training.deloadEveryWeeks)
                    }
                    row("sparkles", "Variación de favoritos", p.favoriteVariation.label, future: true) {
                        ChoiceEditor(title: "Variación de favoritos", selection: $settings.training.favoriteVariation,
                                     label: \.label, detail: \.detail)
                    }
                    toggleRow("calendar.badge.clock", "Próximos entrenamientos", p.upcomingWorkouts, future: true) {
                        ToggleEditor(title: "Próximos entrenamientos", isOn: $settings.training.upcomingWorkouts,
                                     text: "Planifica las próximas sesiones de la semana según tu objetivo semanal.")
                    }
                    row("list.bullet", "Ejercicios en cola", queuedSummary(p), future: true) {
                        QueueEditor(selection: $settings.training.queuedExerciseIDs, bank: bank)
                    }
                }
                section("Músculos") {
                    row("scope", "Músculos enfocados", muscleSummary(p.focusedMuscles)) {
                        MuscleEditor(title: "Músculos enfocados", selection: $settings.training.focusedMuscles,
                                     note: "Se marcan con ★ en «Semana por músculo».")
                    }
                    row("minus.circle", "Músculos excluidos", muscleSummary(p.excludedMuscles)) {
                        MuscleEditor(title: "Músculos excluidos", selection: $settings.training.excludedMuscles,
                                     note: "Al elegir un ejercicio que los trabaja verás un aviso.")
                    }
                    row("bandage", "Lesiones", p.injuries.isEmpty ? "Ninguna" : p.injuries.map(\.label).joined(separator: ", ")) {
                        MultiChoiceEditor(title: "Lesiones", selection: $settings.training.injuries,
                                          options: InjuryArea.allCases, label: \.label,
                                          note: "Los ejercicios que cargan esas zonas muestran un aviso al elegirlos.")
                    }
                }
                section("Opcional") {
                    toggleRow("figure.run", "Calentamiento", p.warmup, future: true) {
                        ToggleEditor(title: "Calentamiento", isOn: $settings.training.warmup,
                                     text: "Añade movilidad y cardio suave al principio de la sesión recomendada.")
                    }
                    toggleRow("figure.flexibility", "Estiramiento", p.stretching, future: true) {
                        ToggleEditor(title: "Estiramiento", isOn: $settings.training.stretching,
                                     text: "Añade estiramientos al final de la sesión recomendada.")
                    }
                    toggleRow("arrow.triangle.2.circlepath", "Superseries", p.supersets) {
                        ToggleEditor(title: "Superseries", isOn: $settings.training.supersets,
                                     text: "Muestra el botón «Superserie» al añadir ejercicios a una sesión.")
                    }
                    toggleRow("arrow.down.circle", "Dropsets", p.dropsets, future: true) {
                        ToggleEditor(title: "Dropsets", isOn: $settings.training.dropsets,
                                     text: "Permite series descendentes (bajar el peso sin descanso) en la última serie.")
                    }
                    toggleRow("flame", "Sets de calentamiento", p.warmupSets) {
                        ToggleEditor(title: "Sets de calentamiento", isOn: $settings.training.warmupSets,
                                     text: "Al añadir un ejercicio de pesas se crea primero una serie de calentamiento.")
                    }
                }
                section("Herramientas") {
                    toggleRow("stopwatch", "Tiempo de descanso", p.restTimer) {
                        RestEditor(prefs: $settings.training)
                    }
                    row("mappin.and.ellipse", "Sitios y material",
                        "Ahora: \(p.activePlace?.name ?? "–") · \(p.places.count) sitio\(p.places.count == 1 ? "" : "s")") {
                        PlacesEditor(prefs: $settings.training, bank: bank)
                    }
                }
                Label("Marcadas con \(Image(systemName: "sparkles")): se usarán cuando pidas que te recomiende un entreno.",
                      systemImage: "info.circle")
                    .font(.body(12)).foregroundStyle(Color.mutedForeground)
            }
            .frame(maxWidth: Metrics.contentMaxWidth)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Metrics.hPadding)
            .padding(.vertical, 20)
        }
        .screenBackground()
        .navigationTitle("Ajustes del entrenamiento")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Filas

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.body(17, weight: .semibold)).foregroundStyle(Color.appForeground)
            VStack(spacing: 0) { content() }
                .background(Color.card, in: .rect(cornerRadius: Radius.card))
        }
    }

    private func row<D: View>(_ icon: String, _ title: String, _ value: String, future: Bool = false,
                              @ViewBuilder destination: @escaping () -> D) -> some View {
        NavigationLink(destination: destination) {
            HStack(spacing: 16) {
                Image(systemName: icon).font(.body(18)).foregroundStyle(Color.appForeground).frame(width: 28)
                VStack(alignment: .leading, spacing: 4) {
                    titleText(title, future: future)
                    Text(value).font(.body(14)).foregroundStyle(Color.mutedForeground)
                        .lineLimit(2).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.body(15, weight: .semibold)).foregroundStyle(Color.mutedForeground)
            }
            .padding(.horizontal, 18).padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func toggleRow<D: View>(_ icon: String, _ title: String, _ on: Bool, future: Bool = false,
                                    @ViewBuilder destination: @escaping () -> D) -> some View {
        NavigationLink(destination: destination) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.body(18)).foregroundStyle(Color.appForeground).frame(width: 28)
                titleText(title, future: future).layoutPriority(1)
                Spacer(minLength: 4)
                Text(on ? "Habilitado" : "Deshabilitado")
                    .font(.body(12, weight: .semibold))
                    .foregroundStyle(on ? Color.brandText : Color.mutedForeground)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(on ? Color.accentTinted : Color.muted, in: .capsule)
                    .fixedSize()
                Image(systemName: "chevron.right").font(.body(15, weight: .semibold)).foregroundStyle(Color.mutedForeground)
            }
            .padding(.horizontal, 18).padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func titleText(_ title: String, future: Bool) -> some View {
        HStack(spacing: 6) {
            Text(title).font(.body(16, weight: .semibold)).foregroundStyle(Color.appForeground)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            if future {
                Image(systemName: "sparkles").font(.body(11)).foregroundStyle(Color.mutedForeground)
            }
        }
    }

    private func muscleSummary(_ m: [Muscle]) -> String {
        m.isEmpty ? "Ninguno" : Muscle.allCases.filter { m.contains($0) }.map(\.label).joined(separator: ", ")
    }

    private func queuedSummary(_ p: TrainingPreferences) -> String {
        let names = p.queuedExerciseIDs.compactMap { id in bank.first { $0.id == id }?.name }
        return names.isEmpty ? "Ninguno" : names.joined(separator: ", ")
    }
}

// MARK: - Editores

private struct EditorScreen<C: View>: View {
    let title: String
    @ViewBuilder var content: C
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) { content }
                .frame(maxWidth: Metrics.contentMaxWidth)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, Metrics.hPadding)
                .padding(.vertical, 20)
        }
        .screenBackground()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct CheckRow: View {
    let title: String
    var detail: String? = nil
    let checked: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.body(16, weight: .medium)).foregroundStyle(Color.appForeground)
                    if let detail {
                        Text(detail).font(.body(13)).foregroundStyle(Color.mutedForeground)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer()
                Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                    .font(.body(20)).foregroundStyle(checked ? Color.brand : Color.mutedForeground)
            }
            .padding(.horizontal, 16).padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct ListCard<C: View>: View {
    @ViewBuilder var content: C
    var body: some View {
        VStack(spacing: 0) { content }
            .background(Color.card, in: .rect(cornerRadius: Radius.card))
    }
}

private struct Note: View {
    let text: String?
    var body: some View {
        if let text { Text(text).font(.body(13)).foregroundStyle(Color.mutedForeground) }
    }
}

struct ChoiceEditor<T: CaseIterable & Identifiable & Hashable>: View where T.AllCases: RandomAccessCollection {
    let title: String
    @Binding var selection: T
    let label: KeyPath<T, String>
    var detail: KeyPath<T, String>? = nil
    var body: some View {
        EditorScreen(title: title) {
            ListCard {
                ForEach(T.allCases) { option in
                    CheckRow(title: option[keyPath: label], detail: detail.map { option[keyPath: $0] },
                             checked: option == selection) { selection = option }
                }
            }
        }
    }
}

struct MultiChoiceEditor<T: Identifiable & Hashable>: View {
    let title: String
    @Binding var selection: [T]
    let options: [T]
    let label: KeyPath<T, String>
    var note: String? = nil
    var body: some View {
        EditorScreen(title: title) {
            ListCard {
                ForEach(options) { option in
                    CheckRow(title: option[keyPath: label], checked: selection.contains(option)) {
                        if let i = selection.firstIndex(of: option) { selection.remove(at: i) }
                        else { selection = options.filter { selection.contains($0) || $0 == option } }
                    }
                }
            }
            Note(text: note)
        }
    }
}

struct MuscleEditor: View {
    let title: String
    @Binding var selection: [Muscle]
    var note: String? = nil
    var body: some View {
        EditorScreen(title: title) {
            Note(text: note)
            ForEach(MuscleGroup.allCases) { group in
                VStack(alignment: .leading, spacing: 8) {
                    Text(group.label.uppercased())
                        .font(.body(12, weight: .semibold)).tracking(1).foregroundStyle(Color.mutedForeground)
                    ListCard {
                        ForEach(group.muscles) { m in
                            CheckRow(title: m.label, checked: selection.contains(m)) {
                                if let i = selection.firstIndex(of: m) { selection.remove(at: i) }
                                else { selection.append(m) }
                            }
                        }
                    }
                }
            }
        }
    }
}

struct NumberEditor: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    let step: Int
    let unit: String
    var note: String? = nil
    var body: some View {
        EditorScreen(title: title) {
            HStack(spacing: 20) {
                Button { value = max(range.lowerBound, value - step) } label: {
                    Image(systemName: "minus").font(.body(20, weight: .semibold))
                        .frame(width: 56, height: 56).background(Color.muted, in: .circle)
                }
                VStack(spacing: 2) {
                    Text("\(value)").font(.display(44)).monospacedDigit()
                    Text(unit).font(.body(13)).foregroundStyle(Color.mutedForeground)
                }
                .frame(maxWidth: .infinity)
                Button { value = min(range.upperBound, value + step) } label: {
                    Image(systemName: "plus").font(.body(20, weight: .semibold))
                        .frame(width: 56, height: 56).background(Color.muted, in: .circle)
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.appForeground)
            .padding(20)
            .background(Color.card, in: .rect(cornerRadius: Radius.card))
            Note(text: note)
        }
    }
}

struct ToggleEditor: View {
    let title: String
    @Binding var isOn: Bool
    let text: String
    var body: some View {
        EditorScreen(title: title) {
            Toggle(isOn: $isOn) {
                Text(isOn ? "Habilitado" : "Deshabilitado").font(.body(16, weight: .medium))
            }
            .tint(Color.brand)
            .padding(16)
            .background(Color.card, in: .rect(cornerRadius: Radius.card))
            Note(text: text)
        }
    }
}

private struct DeloadEditor: View {
    @Binding var value: Int?
    var body: some View {
        EditorScreen(title: "Periodos de descarga") {
            ListCard {
                CheckRow(title: "Sin calendario", detail: "Solo te la propone si tu 1RM estimado baja y tu HRV también.",
                         checked: value == nil) { value = nil }
                ForEach([4, 5, 6, 8], id: \.self) { w in
                    CheckRow(title: "Cada \(w) semanas", checked: value == w) { value = w }
                }
            }
            Note(text: "Una semana de descarga mantiene el peso y hace la mitad de series lejos del fallo. Te la propone la pestaña Entreno; también si tu 1RM estimado baja 2 semanas y tu HRV está por debajo de tu media.")
        }
    }
}

private struct QueueEditor: View {
    @Binding var selection: [UUID]
    let bank: [GymExercise]
    @State private var query = ""
    var body: some View {
        let shown = query.isEmpty ? bank.filter { selection.contains($0.id) } + bank.filter { !selection.contains($0.id) }
            : GymExercise.search(query, in: bank)
        EditorScreen(title: "Ejercicios en cola") {
            TextField("Buscar ejercicio", text: $query)
                .autocorrectionDisabled()   // el corrector rompe los nombres en inglés
                .font(.body(16))
                .padding(12)
                .background(Color.card, in: .rect(cornerRadius: Radius.base))
            Note(text: "Se incluirán en tu próximo entreno recomendado.")
            ListCard {
                ForEach(shown) { ex in
                    CheckRow(title: ex.name, checked: selection.contains(ex.id)) {
                        if let i = selection.firstIndex(of: ex.id) { selection.remove(at: i) } else { selection.append(ex.id) }
                    }
                }
            }
        }
    }
}

private struct RestEditor: View {
    @Binding var prefs: TrainingPreferences
    var body: some View {
        EditorScreen(title: "Tiempo de descanso") {
            Toggle(isOn: $prefs.restTimer) {
                Text("Cronómetro de descanso").font(.body(16, weight: .medium))
            }
            .tint(Color.brand)
            .padding(16)
            .background(Color.card, in: .rect(cornerRadius: Radius.card))
            if prefs.restTimer {
                HStack {
                    Text("Descanso por defecto").font(.body(16))
                    Spacer()
                    Stepper(value: $prefs.restSeconds, in: 30...300, step: 15) {
                        Text(RestInput.text(prefs.restSeconds))
                            .font(.display(20)).monospacedDigit()
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .frame(width: 190)
                }
                .padding(16)
                .background(Color.card, in: .rect(cornerRadius: Radius.card))
            }
            Note(text: "El cronómetro aparece en cada ejercicio y cuenta atrás desde este tiempo; al pararlo apunta tu descanso real.")
        }
    }
}

private struct PlacesEditor: View {
    @Binding var prefs: TrainingPreferences
    let bank: [GymExercise]

    var body: some View {
        EditorScreen(title: "Sitios y material") {
            Note(text: "Elige dónde entrenas ahora. El objetivo de cada ejercicio, los métodos de serie y los sustitutos usan el material de ese sitio.")
            ListCard {
                ForEach(prefs.places) { place in
                    HStack(spacing: 0) {
                        CheckRow(title: place.name, detail: summary(place),
                                 checked: place.id == prefs.activePlace?.id) { prefs.activePlaceID = place.id }
                        NavigationLink {
                            PlaceEditor(place: binding(place.id), bank: bank, canDelete: prefs.places.count > 1) {
                                prefs.places.removeAll { $0.id == place.id }
                                if prefs.activePlaceID == place.id { prefs.activePlaceID = prefs.places.first?.id }
                            }
                        } label: {
                            Image(systemName: "slider.horizontal.3").font(.body(17))
                                .foregroundStyle(Color.brandText).frame(width: 52, height: 52)
                        }
                        .accessibilityLabel("Editar \(place.name)")
                    }
                }
            }
            Button {
                let place = GymPlace(name: "Sitio \(prefs.places.count + 1)", equipment: [.mancuernas])
                prefs.places.append(place)
            } label: {
                Label("Añadir sitio", systemImage: "plus").frame(maxWidth: .infinity)
            }
            .buttonStyle(SecondaryButtonStyle())
            Toggle(isOn: $prefs.plateCalculator) {
                Text("Mostrar discos por lado en ejercicios con barra").font(.body(15, weight: .medium))
            }
            .tint(Color.brand)
            .padding(16)
            .background(Color.card, in: .rect(cornerRadius: Radius.card))
        }
    }

    private func summary(_ p: GymPlace) -> String {
        var parts: [String] = []
        if p.has(.mancuernas), !p.dumbbellWeights.isEmpty {
            parts.append("mancuernas \(PlateCalculator.kg(p.dumbbellWeights.min() ?? 0))–\(PlateCalculator.kg(p.dumbbellWeights.max() ?? 0)) kg")
        }
        if p.has(.barraDiscos) { parts.append("barra de \(PlateCalculator.kg(p.barKg)) kg") }
        if !p.machines.isEmpty { parts.append("\(p.machines.count) máquina\(p.machines.count == 1 ? "" : "s")") }
        parts.append("\(p.equipment.count) tipos de equipo")
        return parts.joined(separator: " · ")
    }

    private func binding(_ id: UUID) -> Binding<GymPlace> {
        Binding(get: { prefs.places.first { $0.id == id } ?? GymPlace(name: "", equipment: []) },
                set: { v in if let i = prefs.places.firstIndex(where: { $0.id == id }) { prefs.places[i] = v } })
    }
}

private struct PlaceEditor: View {
    @Binding var place: GymPlace
    let bank: [GymExercise]
    let canDelete: Bool
    let onDelete: () -> Void
    @Environment(\.dismiss) private var dismiss

    private static let dumbbellOptions: [Double] = [1, 2, 2.5, 3, 4, 5, 6, 7.5, 8, 10, 12, 12.5, 14, 15, 16, 17.5, 18, 20,
                                                    22, 22.5, 24, 25, 26, 27.5, 28, 30, 32, 32.5, 34, 35, 36, 37.5, 40,
                                                    42.5, 45, 47.5, 50]
    private static let kettlebellOptions: [Double] = [4, 6, 8, 10, 12, 14, 16, 20, 24, 28, 32, 36, 40]
    private static let plateOptions: [Double] = [25, 20, 15, 10, 5, 2.5, 2, 1.25, 1, 0.5]

    var body: some View {
        EditorScreen(title: place.name.isEmpty ? "Sitio" : place.name) {
            TextField("Nombre", text: $place.name)
                .font(.body(17, weight: .semibold))
                .padding(14)
                .background(Color.card, in: .rect(cornerRadius: Radius.base))

            block("Equipo que hay", note: "El peso corporal cuenta siempre.") {
                chips(Equipment.allCases.filter { $0 != .otro && $0 != .pesoCorporal }, label: \.label,
                      isOn: { place.equipment.contains($0) }) { e in
                    if let i = place.equipment.firstIndex(of: e) { place.equipment.remove(at: i) } else { place.equipment.append(e) }
                }
            }
            if place.has(.mancuernas) {
                block("Mancuernas (kg por mancuerna)", note: "Los pesos que puedes montar. La progresión no te pedirá otros.") {
                    Picker("Tipo", selection: Binding(
                        get: { place.hasDiscDumbbells },
                        set: { discs in
                            place.dumbbellHandleKg = discs ? (place.dumbbellHandleKg ?? 0.5) : nil
                            if discs, place.dumbbellDiscCount == nil { place.dumbbellDiscKg = 2.5; place.dumbbellDiscCount = 8 }
                        })) {
                        Text("Peso fijo").tag(false)
                        Text("Barra y discos").tag(true)
                    }
                    .pickerStyle(.segmented)
                    if place.hasDiscDumbbells {
                        discDumbbells
                    } else {
                        weightChips(Self.dumbbellOptions, selection: $place.dumbbellsKg)
                    }
                }
            }
            if place.has(.kettlebell) {
                block("Kettlebells (kg)") { weightChips(Self.kettlebellOptions, selection: $place.kettlebellsKg) }
            }
            if place.has(.barraDiscos) || place.has(.barraEZ) || place.has(.lastre) {
                block("Barra y discos", note: "Discos por parejas. También sirven de lastre en fondos y dominadas.") {
                    Picker("Barra", selection: $place.barKg) {
                        ForEach([20.0, 15, 10, 7, 5], id: \.self) { Text("\(PlateCalculator.kg($0)) kg").tag($0) }
                    }
                    .pickerStyle(.segmented)
                    weightChips(Self.plateOptions, selection: $place.platesKg)
                }
            }
            if place.has(.maquina) || place.has(.polea) {
                block("Máquinas y poleas", note: "La pila de pesos de cada una: la progresión salta de escalón en escalón.") {
                    ForEach($place.machines) { $m in machineRow($m) }
                    let pickable = bank.filter { ($0.equipment == .maquina || $0.equipment == .polea) && place.machine(for: $0.id) == nil }
                    if !pickable.isEmpty {
                        Menu {
                            ForEach(pickable) { ex in
                                Button(ex.name) { place.machines.append(MachineStack(exerciseID: ex.id, name: ex.name)) }
                            }
                        } label: {
                            Label("Añadir máquina", systemImage: "plus")
                        }
                        .buttonStyle(ChipButtonStyle())
                    }
                }
            }
            if canDelete {
                Button(role: .destructive) { onDelete(); dismiss() } label: {
                    Label("Borrar sitio", systemImage: "trash").frame(maxWidth: .infinity)
                }
                .buttonStyle(SecondaryButtonStyle())
                .foregroundStyle(Color.destructive)
            }
        }
    }

    /// Barra, tamaño de disco y discos en total; debajo, los pesos que salen.
    @ViewBuilder
    private var discDumbbells: some View {
        Stepper("Cada barra: \(PlateCalculator.kg(place.dumbbellHandleKg ?? 0)) kg",
                value: Binding(get: { place.dumbbellHandleKg ?? 0 }, set: { place.dumbbellHandleKg = $0 }),
                in: 0...5, step: 0.25)
        Picker("Discos de", selection: Binding(get: { place.dumbbellDiscKg ?? 2.5 }, set: { place.dumbbellDiscKg = $0 })) {
            ForEach([1.0, 1.25, 2, 2.5, 5], id: \.self) { Text("\(PlateCalculator.kg($0)) kg").tag($0) }
        }
        .pickerStyle(.segmented)
        Stepper("Discos en total: \(place.dumbbellDiscCount ?? 0)",
                value: Binding(get: { place.dumbbellDiscCount ?? 0 }, set: { place.dumbbellDiscCount = $0 }),
                in: 0...40, step: 2)
        Text("Un disco suelto en cada mano, o las dos iguales con discos a los lados: " + place.dumbbellWeights.map(PlateCalculator.kg).joined(separator: " · ") + " kg por mancuerna. Apunta siempre el total: barra más discos.")
            .font(.body(13)).foregroundStyle(Color.appForeground)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func block<C: View>(_ title: String, note: String? = nil, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.body(15, weight: .semibold))
            content()
            if let note { Text(note).font(.body(12)).foregroundStyle(Color.mutedForeground) }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.card, in: .rect(cornerRadius: Radius.card))
    }

    private func chips<T: Hashable>(_ options: [T], label: KeyPath<T, String>, isOn: @escaping (T) -> Bool,
                                    toggle: @escaping (T) -> Void) -> some View {
        FlowLayout(spacing: 8) {
            ForEach(options, id: \.self) { o in
                Button(o[keyPath: label]) { toggle(o) }
                    .buttonStyle(ChipButtonStyle(selected: isOn(o)))
            }
        }
    }

    private func weightChips(_ options: [Double], selection: Binding<[Double]>) -> some View {
        let all = Array(Set(options + selection.wrappedValue)).sorted()
        return FlowLayout(spacing: 8) {
            ForEach(all, id: \.self) { w in
                Button("\(PlateCalculator.kg(w))") {
                    if let i = selection.wrappedValue.firstIndex(of: w) { selection.wrappedValue.remove(at: i) }
                    else { selection.wrappedValue.append(w); selection.wrappedValue.sort() }
                }
                .buttonStyle(ChipButtonStyle(selected: selection.wrappedValue.contains(w)))
            }
        }
    }

    private func machineRow(_ m: Binding<MachineStack>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(m.wrappedValue.name).font(.body(14, weight: .semibold))
                Spacer()
                Button { place.machines.removeAll { $0.id == m.wrappedValue.id } } label: {
                    Image(systemName: "minus.circle").foregroundStyle(Color.destructive)
                }
                .buttonStyle(.plain)
            }
            Stepper("Desde \(PlateCalculator.kg(m.wrappedValue.minKg)) kg", value: m.minKg, in: 0...100, step: 2.5)
            Stepper("De \(PlateCalculator.kg(m.wrappedValue.stepKg)) en \(PlateCalculator.kg(m.wrappedValue.stepKg)) kg",
                    value: m.stepKg, in: 0.5...20, step: 0.5)
            Stepper("Hasta \(PlateCalculator.kg(m.wrappedValue.maxKg)) kg", value: m.maxKg, in: 10...400, step: 5)
        }
        .font(.body(14))
        .padding(.vertical, 6)
    }
}
