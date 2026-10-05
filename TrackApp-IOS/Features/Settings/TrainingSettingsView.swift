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
                        p.repRanges.isEmpty ? "Ninguno" : RepRange.allCases.filter { p.repRanges.contains($0) }.map(\.label).joined(separator: ", "),
                        future: true) {
                        MultiChoiceEditor(title: "Rangos de repeticiones", selection: $settings.training.repRanges,
                                          options: RepRange.allCases, label: \.label)
                    }
                    row("chart.line.uptrend.xyaxis", "Progresión de repeticiones", p.repProgression.label, future: true) {
                        ChoiceEditor(title: "Progresión de repeticiones", selection: $settings.training.repProgression,
                                     label: \.label, detail: \.detail)
                    }
                    row("arrow.down.right", "Periodos de descarga",
                        p.deloadEveryWeeks.map { "Cada \($0) semanas" } ?? "Sin descargas", future: true) {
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
                    toggleRow("plus.forwardslash.minus", "Calculadora de discos", p.plateCalculator) {
                        PlatesEditor(prefs: $settings.training)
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
                CheckRow(title: "Sin descargas", checked: value == nil) { value = nil }
                ForEach([4, 5, 6, 8], id: \.self) { w in
                    CheckRow(title: "Cada \(w) semanas", checked: value == w) { value = w }
                }
            }
            Note(text: "Una semana de descarga baja el volumen a la mitad para recuperar articulaciones y sistema nervioso.")
        }
    }
}

private struct QueueEditor: View {
    @Binding var selection: [UUID]
    let bank: [GymExercise]
    @State private var query = ""
    var body: some View {
        let shown = query.isEmpty ? bank.filter { selection.contains($0.id) } + bank.filter { !selection.contains($0.id) }
            : ExerciseSearch.rank(query, in: bank.map(\.searchEntry)).compactMap { hit in
                bank.first { $0.persistentModelID == hit.id } }
        EditorScreen(title: "Ejercicios en cola") {
            TextField("Buscar ejercicio", text: $query)
                .font(.body(16))
                .padding(12)
                .background(Color.card, in: .rect(cornerRadius: Radius.base))
            Note(text: "Se incluirán en tu próximo entreno recomendado.")
            ListCard {
                ForEach(shown.prefix(60)) { ex in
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
                        Text(String(format: "%d:%02d", prefs.restSeconds / 60, prefs.restSeconds % 60))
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

private struct PlatesEditor: View {
    @Binding var prefs: TrainingPreferences
    private let allPlates: [Double] = [25, 20, 15, 10, 5, 2.5, 2, 1.25, 1, 0.5]
    var body: some View {
        EditorScreen(title: "Calculadora de discos") {
            Toggle(isOn: $prefs.plateCalculator) {
                Text("Mostrar discos por lado").font(.body(16, weight: .medium))
            }
            .tint(Color.brand)
            .padding(16)
            .background(Color.card, in: .rect(cornerRadius: Radius.card))
            if prefs.plateCalculator {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Barra").font(.body(15, weight: .semibold))
                    Picker("Barra", selection: $prefs.barKg) {
                        ForEach([20.0, 15, 10, 7], id: \.self) { Text("\(PlateCalculator.kg($0)) kg").tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Text("Discos disponibles").font(.body(15, weight: .semibold)).padding(.top, 6)
                    FlowLayout(spacing: 8) {
                        ForEach(allPlates, id: \.self) { p in
                            Button("\(PlateCalculator.kg(p)) kg") {
                                if let i = prefs.platesKg.firstIndex(of: p) { prefs.platesKg.remove(at: i) }
                                else { prefs.platesKg.append(p) }
                            }
                            .buttonStyle(ChipButtonStyle(selected: prefs.platesKg.contains(p)))
                        }
                    }
                }
                .padding(16)
                .background(Color.card, in: .rect(cornerRadius: Radius.card))
            }
            Note(text: "En ejercicios con barra y discos verás qué discos poner a cada lado para el peso de la serie.")
        }
    }
}
