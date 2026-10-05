//
//  ExerciseLogView.swift
//  TrackApp-IOS
//
//  Una pantalla por bloque de la sesión: ejercicio único (series) o superserie
//  (rondas alternadas + descanso con temporizador). Se pasa de un bloque a otro
//  deslizando o con "Siguiente". Campos grandes para usarlo en el gimnasio.
//

import SwiftUI
import SwiftData

// MARK: - Formato

enum ExerciseLogFormat {
    /// Etiqueta de posición en una superserie: A1, A2, A3…
    static func slot(index: Int) -> String { "A\(index + 1)" }

    static func rest(_ seconds: Int) -> String {
        seconds >= 60
            ? (seconds % 60 == 0 ? "\(seconds / 60) min" : String(format: "%d:%02d", seconds / 60, seconds % 60))
            : "\(seconds) s"
    }

    /// "3 series · 40 kg × 10" (la serie de trabajo más pesada).
    static func summary(_ e: DraftExercise) -> String {
        let work = e.sets.filter { !$0.isWarmup }
        var parts = ["\(work.count) serie\(work.count == 1 ? "" : "s")"]
        if let top = work.max(by: { ($0.weightKg ?? 0) < ($1.weightKg ?? 0) }) {
            var line: [String] = []
            if let w = top.weightKg, w > 0 { line.append("\(Fmt.decimal(w)) kg") }
            if let r = top.reps { line.append("\(r)") }
            if let h = top.holdSeconds { line.append("\(h) s") }
            if !line.isEmpty { parts.append(line.joined(separator: " × ")) }
        }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Paginador de bloques

struct ExerciseLogPager: View {
    @Bindable var draft: WorkoutDraft
    let startID: UUID

    @Environment(\.dismiss) private var dismiss
    @State private var selection: UUID?

    private var blocks: [WorkoutDraft.Block] { draft.blocks }
    private var index: Int { blocks.firstIndex { $0.id == selection } ?? 0 }

    var body: some View {
        TabView(selection: $selection) {
            ForEach(blocks) { block in
                BlockLogPage(draft: draft, block: block)
                    .tag(Optional(block.id))
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .background(Color.appBackground)
        .navigationTitle(blocks.isEmpty ? "" : "\(index + 1) de \(blocks.count)")
        .navigationBarTitleDisplayMode(.inline)
        .keyboardDoneToolbar()
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 12) {
                if index > 0 {
                    Button { go(-1) } label: { Label("Anterior", systemImage: "chevron.left") }
                        .buttonStyle(SecondaryButtonStyle())
                }
                if index < blocks.count - 1 {
                    Button { go(1) } label: { Label("Siguiente", systemImage: "chevron.right") }
                        .buttonStyle(PrimaryButtonStyle())
                } else {
                    Button("Volver a la sesión") { dismiss() }
                        .buttonStyle(PrimaryButtonStyle())
                }
            }
            .padding(.horizontal, Metrics.hPadding)
            .padding(.vertical, 10)
            .background(.bar)
        }
        .onAppear { if selection == nil { selection = startID } }
    }

    private func go(_ delta: Int) {
        let target = index + delta
        guard blocks.indices.contains(target) else { return }
        withAnimation { selection = blocks[target].id }
    }
}

// MARK: - Página de un bloque

struct BlockLogPage: View {
    @Bindable var draft: WorkoutDraft
    let block: WorkoutDraft.Block

    @Query private var bank: [GymExercise]
    @Environment(AppSettings.self) private var settings
    @State private var showTechnique = false
    @State private var selectedSet: UUID?
    @State private var editingSet: SetTable.Editing?

    private var group: [DraftExercise] { block.entryIDs.compactMap(draft.entry) }
    private var rounds: Int { group.map(\.sets.count).max() ?? 0 }
    private var rest: Int { draft.restSeconds[block.id] ?? WorkoutDraft.defaultSupersetRest }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if block.isSuperset { supersetContent } else if let e = group.first { singleContent(e) }
            }
            .padding(.horizontal, Metrics.hPadding)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .sheet(item: $editingSet) { ed in
            SetOptionsSheet(draft: draft, entryID: ed.entryID, setID: ed.setID, number: ed.number)
                .presentationDetents([.medium, .large])
        }
    }

    // MARK: Ejercicio único

    @ViewBuilder
    private func singleContent(_ e: DraftExercise) -> some View {
        exerciseHeader(e, slot: nil)
        if e.bankID == nil, !e.suggestions.isEmpty { suggestionRow(e) }
        chipsRow(e)
        if showTechnique { techniqueList(e) }

        VStack(alignment: .leading, spacing: 12) {
            Text("Series efectivas").font(.display(20)).foregroundStyle(Color.appForeground)
            Divider().overlay(Color.hairline)
            SetTable(draft: draft, entry: e, selected: $selectedSet, editing: $editingSet)
            plateHint(e)
            Button { draft.addSet(to: e.id); selectedSet = draft.entry(e.id)?.sets.last?.id } label: {
                HStack(spacing: 14) {
                    Image(systemName: "plus")
                        .font(.body(18, weight: .semibold))
                        .foregroundStyle(Color.appForeground)
                        .frame(width: 48, height: 48)
                        .background(Color.muted, in: .circle)
                    Text("Añadir serie").font(.body(16, weight: .semibold)).foregroundStyle(Color.brandText)
                }
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
        }

        notesField
    }

    /// Fila de acciones: técnica y cronómetro de descanso.
    private func chipsRow(_ e: DraftExercise) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                if !techniqueSteps(e).isEmpty {
                    Button { withAnimation { showTechnique.toggle() } } label: {
                        Label("Técnica", systemImage: "sparkles")
                    }
                    .buttonStyle(ChipButtonStyle(selected: showTechnique))
                }
                if settings.training.restTimer {
                    RestChip(planned: e.sets.compactMap(\.restSeconds).last ?? settings.training.restSeconds) { secs in
                        // El descanso cronometrado se apunta en la serie seleccionada (la que acabas de hacer).
                        let target = selectedSet ?? e.sets.last?.id
                        if let target { draft.mutateSet(e.id, target) { $0.restSeconds = secs } }
                    }
                }
                if !e.involvement.isEmpty {
                    Text(e.involvement.prefix(3).map { "\($0.muscle.label) \($0.pct)%" }.joined(separator: " · "))
                        .font(.body(13)).foregroundStyle(Color.mutedForeground)
                        .padding(.horizontal, 6)
                }
            }
        }
        .scrollClipDisabled()
    }

    /// "60 kg: 20 + 10 por lado" para la serie activa en ejercicios con barra y discos.
    @ViewBuilder
    private func plateHint(_ e: DraftExercise) -> some View {
        let prefs = settings.training
        let active = e.sets.first { $0.id == selectedSet } ?? e.sets.last
        if prefs.plateCalculator, e.equipment == .barraDiscos, let kg = active?.weightKg,
           let split = PlateCalculator.perSide(totalKg: kg, barKg: prefs.barKg, plates: prefs.platesKg) {
            HStack(spacing: 8) {
                Image(systemName: "circle.grid.2x1.fill").foregroundStyle(Color.brand)
                Text("\(PlateCalculator.kg(kg)) kg: " + (split.plates.isEmpty ? "solo barra"
                     : split.plates.map(PlateCalculator.kg).joined(separator: " + ") + " por lado")
                     + (split.remainderKg > 0 ?  " (faltan \(PlateCalculator.kg(split.remainderKg)) kg)" : ""))
                    .font(.body(14)).foregroundStyle(Color.appForeground)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.card, in: .rect(cornerRadius: Radius.base))
        }
    }

    private var notesField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Notas").font(.body(16, weight: .semibold)).foregroundStyle(Color.appForeground)
            TextField("Sensaciones, ajustes de máquina…", text: $draft.notes, axis: .vertical)
                .font(.body(15))
                .lineLimit(2...5)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.card, in: .rect(cornerRadius: Radius.base))
    }

    // MARK: Superserie

    @ViewBuilder
    private var supersetContent: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("SUPERSERIE")
                .font(.body(12, weight: .bold)).tracking(1)
                .foregroundStyle(Color.brandText)
            ForEach(Array(group.enumerated()), id: \.element.id) { i, e in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(ExerciseLogFormat.slot(index: i))
                        .font(.body(15, weight: .bold)).foregroundStyle(Color.mutedForeground)
                    Text(e.name).font(.display(22)).foregroundStyle(Color.appForeground)
                }
                if e.bankID == nil, !e.suggestions.isEmpty { suggestionRow(e) }
            }
        }

        restControl

        ForEach(0..<rounds, id: \.self) { r in
            Card(padding: 16) {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Text("Ronda \(r + 1)").font(.body(18, weight: .bold))
                        Spacer()
                        Button { removeRound(r) } label: {
                            Image(systemName: "trash").font(.body(16)).foregroundStyle(Color.destructive)
                        }
                        .buttonStyle(.plain)
                    }
                    ForEach(Array(group.enumerated()), id: \.element.id) { i, e in
                        if r < e.sets.count {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(spacing: 8) {
                                    Text("\(ExerciseLogFormat.slot(index: i)) · \(e.name)")
                                        .font(.body(15, weight: .semibold))
                                        .foregroundStyle(Color.appForeground)
                                    Spacer()
                                    warmupToggle(entryID: e.id, set: e.sets[r])
                                }
                                SetFieldsView(draft: draft, entryID: e.id, setID: e.sets[r].id, kind: e.kind)
                            }
                            if i < group.count - 1 { Divider().overlay(Color.hairline) }
                        }
                    }
                    // El descanso de la ronda se guarda en la última serie de la ronda.
                    if let last = group.last(where: { r < $0.sets.count }) {
                        RestRow(planned: rest, value: restBinding(last.id, last.sets[r].id))
                    }
                }
            }
        }

        Button { for e in group { draft.addSet(to: e.id) } } label: {
            Label("Añadir ronda", systemImage: "plus")
                .font(.body(17, weight: .semibold))
                .frame(maxWidth: .infinity, minHeight: 56)
        }
        .buttonStyle(SecondaryButtonStyle())
    }

    private var restControl: some View {
        Card(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("Descanso previsto", systemImage: "timer")
                        .font(.body(16, weight: .medium))
                    Spacer()
                    Stepper(value: Binding(
                        get: { rest },
                        set: { draft.restSeconds[block.id] = max(0, $0) }
                    ), in: 0...600, step: 15) {
                        Text(ExerciseLogFormat.rest(rest))
                            .font(.display(20)).monospacedDigit()
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .frame(width: 190)
                }
            }
        }
    }

    private func restBinding(_ entryID: UUID, _ setID: UUID) -> Binding<Int?> {
        Binding(get: { draft.entry(entryID)?.sets.first { $0.id == setID }?.restSeconds },
                set: { v in draft.mutateSet(entryID, setID) { $0.restSeconds = v } })
    }

    private func removeRound(_ r: Int) {
        for e in group {
            draft.mutateEntry(e.id) { entry in
                if r < entry.sets.count { entry.sets.remove(at: r) }
            }
        }
    }

    // MARK: Piezas comunes

    private func exerciseHeader(_ e: DraftExercise, slot: String?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(e.name).font(.display(26)).foregroundStyle(Color.appForeground)
                if e.bankID == nil {
                    Text("NUEVO")
                        .font(.body(10, weight: .bold)).tracking(0.5)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color.brand.opacity(0.15), in: .capsule)
                        .foregroundStyle(Color.brandText)
                }
            }
            if !e.involvement.isEmpty {
                Text(e.involvement.prefix(4).map { "\($0.muscle.label) \($0.pct)%" }.joined(separator: " · "))
                    .font(.body(14)).foregroundStyle(Color.mutedForeground)
            }
        }
    }

    private func techniqueSteps(_ e: DraftExercise) -> [String] {
        bank.first { $0.id == e.bankID }?.instructions ?? e.instructions
    }

    private func techniqueList(_ e: DraftExercise) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(techniqueSteps(e).enumerated()), id: \.offset) { i, step in
                Text("\(i + 1). \(step)").font(.body(15))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.card, in: .rect(cornerRadius: Radius.base))
    }

    private func warmupToggle(entryID: UUID, set: DraftSet) -> some View {
        Button {
            draft.mutateSet(entryID, set.id) { $0.isWarmup.toggle() }
        } label: {
            Label("Calent.", systemImage: "flame")
                .font(.body(13, weight: .medium))
                .foregroundStyle(set.isWarmup ? Color.carbs : Color.mutedForeground)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(set.isWarmup ? Color.carbs.opacity(0.15) : Color.muted, in: .capsule)
        }
        .buttonStyle(.plain)
    }

    /// "¿Es alguno de estos?" para un ejercicio que la IA no cruzó con el banco.
    private func suggestionRow(_ entry: DraftExercise) -> some View {
        let options = entry.suggestions.compactMap { id in bank.first { $0.id == id } }
        return VStack(alignment: .leading, spacing: 8) {
            Text("¿Ya lo tienes? Elige uno para no duplicarlo:")
                .font(.body(14)).foregroundStyle(Color.mutedForeground)
            FlowLayout(spacing: 8) {
                ForEach(options) { ex in
                    Button(ex.name) { link(entry.id, to: ex) }
                        .buttonStyle(ChipButtonStyle())
                }
            }
        }
    }

    /// Vincula el borrador a un ejercicio del banco y recuerda el nombre dicho como alias.
    private func link(_ entryID: UUID, to ex: GymExercise) {
        draft.mutateEntry(entryID) { e in
            e.learnAlias = e.name
            e.name = ex.name
            e.kind = ex.kind
            e.involvement = ex.involvement
            e.equipment = ex.equipment
            e.bankID = ex.id
            e.suggestions = []
        }
    }
}

// MARK: - Descanso

/// Descanso tras una serie o ronda: se escribe directamente ("130" → 1:30) o se
/// cronometra. El cronómetro cuenta atrás desde lo previsto, sigue en "+m:ss" si
/// te pasas y, al pararlo, apunta el tiempo real.
struct RestRow: View {
    let planned: Int
    @Binding var value: Int?

    @State private var text = ""
    @State private var startedAt: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("descanso").font(.body(12, weight: .medium)).foregroundStyle(Color.mutedForeground)
                    TextField(RestInput.text(planned), text: $text)
                        .keyboardType(.numberPad)
                        .font(.display(22, weight: .semibold))
                        .monospacedDigit()
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(Color.muted, in: .rect(cornerRadius: 14))
                        .onChange(of: text) { _, new in
                            let formatted = RestInput.typing(new)
                            if formatted != new { text = formatted; return }
                            let secs = RestInput.seconds(formatted)
                            if secs != value { value = secs }
                        }
                }
                Button(action: toggleTimer) {
                    Label(startedAt == nil ? "Cronometrar" : "Parar",
                          systemImage: startedAt == nil ? "timer" : "stop.fill")
                        .font(.body(16, weight: .semibold))
                        .foregroundStyle(startedAt == nil ? Color.appForeground : Color.primaryForeground)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(startedAt == nil ? Color.muted : Color.brandPrimary, in: .rect(cornerRadius: 14))
                }
                .buttonStyle(.plain)
                .padding(.top, 18)
            }
            if let startedAt {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let elapsed = Int(context.date.timeIntervalSince(startedAt))
                    let left = planned - elapsed
                    Text(left >= 0 ? RestInput.text(max(left, 0)).ifEmpty("0:00") : "+" + RestInput.text(-left))
                        .font(.display(40)).monospacedDigit()
                        .foregroundStyle(left > 0 ? Color.appForeground : Color.brandText)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .onAppear { text = RestInput.text(value) }
    }

    private func toggleTimer() {
        if let startedAt {
            let elapsed = Int(Date().timeIntervalSince(startedAt).rounded())
            self.startedAt = nil
            value = elapsed > 0 ? elapsed : nil
            text = RestInput.text(value)
        } else {
            startedAt = Date()
        }
    }
}

private extension String {
    func ifEmpty(_ fallback: String) -> String { isEmpty ? fallback : self }
}

// MARK: - Campos de una serie

struct SetFieldsView: View {
    @Bindable var draft: WorkoutDraft
    let entryID: UUID
    let setID: UUID
    let kind: ExerciseKind

    private var set: DraftSet? { draft.entry(entryID)?.sets.first { $0.id == setID } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                BigNumberField(label: kind == .calistenia ? "lastre kg" : "kg", decimal: true,
                               value: binding(\.weightKg))
                BigNumberField(label: "reps", decimal: false, value: intBinding(\.reps))
                if kind != .pesas {
                    BigNumberField(label: "seg", decimal: false, value: intBinding(\.holdSeconds))
                }
            }
            if kind != .movilidad {
                HStack(spacing: 10) {
                    TempoField(tempo: Binding(
                        get: { set?.tempo },
                        set: { v in draft.mutateSet(entryID, setID) { $0.tempo = v } }))
                    Menu {
                        Picker("Excéntrica", selection: Binding(
                            get: { set?.eccentricMode ?? .normal },
                            set: { v in draft.mutateSet(entryID, setID) { $0.eccentricMode = v } })) {
                            ForEach(EccentricMode.allCases) { m in Text(m.label).tag(m) }
                        }
                    } label: {
                        let mode = set?.eccentricMode ?? .normal
                        VStack(alignment: .leading, spacing: 4) {
                            Text("bajada").font(.body(12, weight: .medium)).foregroundStyle(Color.mutedForeground)
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.down.to.line")
                                Text(mode.label).lineLimit(1).minimumScaleFactor(0.8)
                            }
                            .font(.body(16, weight: .semibold))
                            .foregroundStyle(mode == .normal ? Color.appForeground : Color.brandText)
                            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                            .padding(.horizontal, 12)
                            .background(mode == .normal ? Color.muted : Color.brand.opacity(0.15),
                                        in: .rect(cornerRadius: 14))
                        }
                    }
                }
            }
        }
    }

    private func binding(_ keyPath: WritableKeyPath<DraftSet, Double?>) -> Binding<Double?> {
        Binding(get: { set?[keyPath: keyPath] },
                set: { v in draft.mutateSet(entryID, setID) { $0[keyPath: keyPath] = v } })
    }

    private func intBinding(_ keyPath: WritableKeyPath<DraftSet, Int?>) -> Binding<Double?> {
        Binding(get: { set?[keyPath: keyPath].map(Double.init) },
                set: { v in draft.mutateSet(entryID, setID) { $0[keyPath: keyPath] = v.map { Int($0) } } })
    }
}

/// Campo numérico grande (kg, reps, segundos). Vacío = sin dato.
struct BigNumberField: View {
    let label: String
    let decimal: Bool
    @Binding var value: Double?

    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !label.isEmpty {
                Text(label).font(.body(12, weight: .medium)).foregroundStyle(Color.mutedForeground)
            }
            TextField("–", text: $text)
                .keyboardType(decimal ? .decimalPad : .numberPad)
                .font(.display(26, weight: .semibold))
                .monospacedDigit()
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(Color.muted, in: .rect(cornerRadius: 14))
                .onAppear { text = Self.format(value, decimal: decimal) }
                .onChange(of: text) { _, new in
                    let clean = new.replacingOccurrences(of: ",", with: ".")
                    let parsed = Double(clean).flatMap { $0 > 0 ? $0 : nil }
                    if clean.isEmpty { if value != nil { value = nil } }
                    else if let parsed, parsed != value { value = decimal ? parsed : parsed.rounded() }
                }
                .onChange(of: value) { _, new in
                    // Cambio externo (p. ej. copiar serie): sincronizar el texto.
                    let current = Double(text.replacingOccurrences(of: ",", with: "."))
                    if current != new { text = Self.format(new, decimal: decimal) }
                }
        }
    }

    private static func format(_ v: Double?, decimal: Bool) -> String {
        guard let v else { return "" }
        return decimal ? Fmt.decimal(v) : String(Int(v))
    }
}

/// Tempo "3-1-1-0": un dígito por fase y el guion se pone solo al escribir.
/// 0 en la subida = explosiva (X).
struct TempoField: View {
    @Binding var tempo: Tempo?
    @State private var text = ""
    @State private var loaded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("tempo").font(.body(12, weight: .medium)).foregroundStyle(Color.mutedForeground)
            TextField("3-1-1-0", text: $text)
                .keyboardType(.numberPad)
                .font(.display(22, weight: .semibold))
                .monospacedDigit()
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(Color.muted, in: .rect(cornerRadius: 14))
                .overlay(alignment: .bottom) {
                    // Qué es cada número, bajo los dígitos.
                    HStack(spacing: 0) {
                        ForEach(["baja", "pausa", "sube", "pausa"], id: \.self) { phase in
                            Text(phase).frame(maxWidth: .infinity)
                        }
                    }
                    .font(.body(9, weight: .medium))
                    .foregroundStyle(Color.mutedForeground)
                    .padding(.horizontal, 8)
                    .padding(.bottom, 3)
                }
                .onChange(of: text) { _, new in
                    let formatted = Tempo.typing(new)
                    if formatted != new { text = formatted; return }
                    if formatted.isEmpty { tempo = nil }
                    else if let parsed = Tempo(notation: formatted) { tempo = parsed }
                }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            text = tempo?.editingText ?? ""
        }
    }
}
