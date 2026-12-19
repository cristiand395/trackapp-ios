//
//  RunView.swift
//  TrackAppWatch
//
//  Entreno en curso. Dos páginas como la app Entreno: a la izquierda los
//  controles (Terminar, Pausa, Saltar bloque); a la derecha la serie, el
//  descanso o el resumen. La corona cambia las reps o el peso.
//

import HealthKit
import SwiftUI
import WatchKit

struct RunView: View {
    @Environment(WatchStore.self) private var store
    @State private var model: RunModel
    @State private var workout = WorkoutManager()
    @State private var tab = 1
    @State private var saving = false
    @State private var confirmDiscard = false
    @State private var showRM = false
    /// La corona mueve el número marcado en cuanto sale la serie, sin tocar antes.
    @FocusState private var crownFocused: Bool

    /// Vuelve a la lista de rutinas (al guardar o descartar).
    let onClose: () -> Void

    init(routine: SavedRoutine, defaultRest: Int, onClose: @escaping () -> Void) {
        self.onClose = onClose
        _model = State(initialValue: RunModel(routine: routine, defaultRest: defaultRest))
    }

    var body: some View {
        TabView(selection: $tab) {
            controls.tag(0)
            main.tag(1)
        }
        .tabViewStyle(.page)
        .task {
            await workout.requestAuthorization()
            await workout.start()
        }
        .task(id: model.phase) { await autoEndRest() }
        .task(id: model.autoUntil) { await autoCompleteSet() }
        .sheet(isPresented: $showRM) {
            if let item = model.current?.item, let rm = item.plan?.oneRM {
                RepMaxList(name: item.name, oneRM: rm, grid: item.plan?.grid) { kg in
                    model.setWeight(kg)
                    showRM = false
                    tab = 1
                }
            }
        }
        // Si la app se cierra a mitad, las series no se pierden (ver WatchStore.leftover).
        .onChange(of: model.results) { _, _ in
            store.saveInProgress(model.result(start: workout.startDate ?? .now, end: .now, healthKitID: nil,
                                              kcal: workout.activeKcal > 0 ? workout.activeKcal : nil,
                                              avgHR: workout.avgHeartRate, maxHR: workout.maxHeartRate))
        }
        .confirmationDialog("¿Descartar el entreno?", isPresented: $confirmDiscard) {
            Button("Descartar", role: .destructive) {
                workout.discard()
                store.saveInProgress(nil)
                onClose()
            }
        } message: { Text("No se guarda en Salud ni en el iPhone.") }
    }

    // MARK: Páginas

    @ViewBuilder
    private var main: some View {
        switch model.phase {
        case .set: setScreen
        case let .rest(until, total): restScreen(until: until, total: total)
        case .blockDone: blockDoneScreen
        case .finished: summaryScreen
        }
    }

    private var controls: some View {
        VStack(spacing: 10) {
            HStack(spacing: 14) {
                FitCircleButton(icon: "xmark", label: "Terminar", tint: .fitMove) {
                    model.finishEarly()
                    tab = 1
                }
                FitCircleButton(icon: workout.isPaused ? "arrow.clockwise" : "pause.fill",
                                label: workout.isPaused ? "Reanudar" : "Pausa", tint: .fitTimer) {
                    workout.togglePause()
                }
            }
            if isWorking {
                HStack(spacing: 14) {
                    FitCircleButton(icon: "forward.end.fill", label: "Saltar bloque", tint: .fitExercise) {
                        model.skipBlock()
                        tab = 1
                    }
                    if model.current?.item.plan?.oneRM != nil {
                        FitCircleButton(icon: "percent", label: "% RM", tint: .fitStand) { showRM = true }
                    }
                }
            }
        }
    }

    private var isWorking: Bool {
        if case .rest = model.phase { return true }
        return model.phase == .set
    }

    private var header: some View {
        HStack {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                Text(RunText.clock(Int(workout.elapsed(at: ctx.date))))
                    .font(.metric(18)).foregroundStyle(Color.fitTimer)
            }
            Spacer()
            HStack(spacing: 3) {
                Image(systemName: "heart.fill").font(.system(size: 13)).foregroundStyle(Color.fitMove)
                Text(workout.heartRate.map(String.init) ?? "--").font(.metric(16))
            }
        }
    }

    // MARK: Serie

    @ViewBuilder
    private var setScreen: some View {
        if let c = model.current {
            let block = model.block
            VStack(alignment: .leading, spacing: 4) {
                header
                HStack(spacing: 6) {
                    Text(block.tag(c.index))
                        .font(.system(size: 13, weight: .heavy, design: .rounded)).foregroundStyle(Color.fitExercise)
                    Text(roundText(c, block: block)).font(.system(size: 12, weight: .medium)).foregroundStyle(Color.fitSecondary)
                }
                Text(c.item.name)
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .lineLimit(2).minimumScaleFactor(0.8)
                Text(RunText.target(c.item, set: max(0, c.round - (c.item.warmup ? 1 : 0))))
                    .font(.system(size: 12)).foregroundStyle(Color.fitSecondary).lineLimit(1)
                if let best = c.item.plan?.lastBest {
                    Text("Última vez: " + RunText.best(best))
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(Color.fitExercise).lineLimit(1)
                } else if let hint = c.item.plan?.hint {
                    Text(hint).font(.system(size: 11, weight: .medium)).foregroundStyle(Color.fitExercise).lineLimit(1)
                }
                HStack(spacing: 6) {
                    valueChip(String(Int(model.reps.rounded())), unit: model.isHold ? "SEG" : "REPS",
                              delta: model.repsDelta.map { Double($0) },
                              selected: !model.editingWeight) { model.editingWeight = false; crownFocused = true }
                    if let w = model.weight {
                        let pct = c.item.plan?.oneRM.map { " · \(RepMax.percent(of: w, oneRM: $0)) %" } ?? ""
                        valueChip(RunText.kg(w), unit: "KG" + pct, delta: model.weightDelta,
                                  selected: model.editingWeight) { model.editingWeight = true; crownFocused = true }
                    }
                }
                .focusable()
                .focused($crownFocused)
                .onAppear { crownFocused = true }
                .digitalCrownRotation(model.editingWeight ? $model.weightIndex : $model.reps,
                                      from: 0, through: crownMax, by: 1, sensitivity: .medium,
                                      isContinuous: false, isHapticFeedbackEnabled: true)
                Button {
                    WKInterfaceDevice.current().play(.click)
                    model.completeSet()
                } label: {
                    // Escalera automática: cuenta atrás hasta que el tramo se da por hecho solo.
                    if let until = model.autoUntil {
                        TimelineView(.periodic(from: .now, by: 1)) { ctx in
                            Text("Hecho · \(Int(max(0, until.timeIntervalSince(ctx.date)).rounded(.up))) s")
                                .monospacedDigit()
                        }
                    } else {
                        Text("Hecho")
                    }
                }
                .buttonStyle(FitButtonStyle())
                .padding(.horizontal, 14)   // dentro de las esquinas redondas de la pantalla
            }
        }
    }

    private var crownMax: Double {
        if model.editingWeight { return Double(max(0, model.weightOptions.count - 1)) }
        return model.isHold ? 600 : 100
    }

    private func roundText(_ c: (item: SavedRoutine.Item, index: Int, round: Int), block: SavedRoutine.Block) -> String {
        if c.item.isWarmup(round: c.round) { return "Calentamiento" }
        return block.isSuperset ? "Ronda \(c.round + 1)/\(block.rounds)" : "Serie \(c.round + 1)/\(c.item.totalSets)"
    }

    /// Número grande; `delta` = diferencia con la serie anterior de hoy (+2, −2,5, =).
    private func valueChip(_ value: String, unit: String, delta: Double?, selected: Bool,
                           onTap: @escaping () -> Void) -> some View {
        VStack(spacing: 0) {
            Text(value).font(.metric(30))
            Text(unit).font(.system(size: 10, weight: .semibold)).foregroundStyle(Color.fitSecondary)
        }
        .frame(maxWidth: .infinity, minHeight: 58)
        .overlay(alignment: .topTrailing) {
            if let delta {
                Text(RunText.delta(delta))
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(delta > 0 ? Color.fitExercise : Color.fitSecondary)
                    .padding(.top, 4).padding(.trailing, 7)
            }
        }
        .background(Color.fitPlatter, in: .rect(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(selected ? Color.fitExercise : .clear, lineWidth: 2))
        .contentShape(.rect)
        .onTapGesture(perform: onTap)
    }

    // MARK: Descanso

    private func restScreen(until: Date, total: Int) -> some View {
        ScrollView {
            VStack(spacing: 8) {
                header
                TimelineView(.periodic(from: .now, by: 0.25)) { ctx in
                    let left = max(0, until.timeIntervalSince(ctx.date))
                    ZStack {
                        Circle().stroke(Color.fitStand.opacity(0.22), lineWidth: 8)
                        Circle()
                            .trim(from: 0, to: total > 0 ? left / Double(total) : 0)
                            .stroke(Color.fitStand, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        VStack(spacing: 0) {
                            Text(RunText.clock(Int(left.rounded(.up)))).font(.metric(30))
                            Text("DESCANSO").font(.system(size: 10, weight: .semibold)).foregroundStyle(Color.fitStand)
                        }
                    }
                    .frame(width: 100, height: 100)
                }
                HStack(spacing: 6) {
                    Button("+30 s") { model.addRest(30) }.buttonStyle(FitButtonStyle(tint: .fitStand, filled: false))
                    Button("Saltar") { model.endRest() }.buttonStyle(FitButtonStyle(tint: .fitExercise, filled: false))
                }
                if let next = model.nextSet {
                    Text("Siguiente: \(next.tag) \(next.name)")
                        .font(.system(size: 12)).foregroundStyle(Color.fitSecondary)
                        .multilineTextAlignment(.center).lineLimit(2)
                }
                rirRows
            }
        }
    }

    private func autoEndRest() async {
        guard case let .rest(until, _) = model.phase else { return }
        let wait = until.timeIntervalSinceNow
        if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
        guard !Task.isCancelled, case .rest = model.phase else { return }
        WKInterfaceDevice.current().play(.notification)
        model.endRest()
    }

    /// Escalera automática: al acabar el tiempo del tramo se apunta solo y empieza el descanso.
    private func autoCompleteSet() async {
        guard let until = model.autoUntil else { return }
        let wait = until.timeIntervalSinceNow
        if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
        guard !Task.isCancelled, model.autoUntil == until, model.phase == .set else { return }
        WKInterfaceDevice.current().play(.click)
        model.completeSet()
    }

    // MARK: RIR

    @ViewBuilder
    private var rirRows: some View {
        let pending = Array(model.pendingRIR.suffix(4))
        if !pending.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("¿Cuántas te quedaban? (RIR)")
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.fitSecondary)
                ForEach(pending, id: \.self) { i in
                    let r = model.results[i]
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(model.tags[i]) \(r.name) · \(setText(r))")
                            .font(.system(size: 12, weight: .medium)).lineLimit(1)
                        HStack(spacing: 4) {
                            ForEach(0..<5, id: \.self) { v in
                                Button(v == 4 ? "4+" : "\(v)") { model.setRIR(i, v) }
                                    .buttonStyle(RIRChipStyle())
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func setText(_ r: WatchSessionResult.SetResult) -> String {
        let main = r.holdSeconds.map { "\($0) s" } ?? "\(r.reps ?? 0)"
        return r.weightKg.map { "\(main) × \(RunText.kg($0)) kg" } ?? main
    }

    // MARK: Fin de bloque

    private var blockDoneScreen: some View {
        ScrollView {
            VStack(spacing: 8) {
                header
                Image(systemName: "checkmark.circle.fill").font(.system(size: 34)).foregroundStyle(Color.fitExercise)
                Text(model.block.isSuperset ? "Superserie \(model.block.letter) hecha"
                     : "\(model.block.letter) · \(model.block.items.first?.name ?? "") hecho")
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .multilineTextAlignment(.center)
                rirRows
                if let next = model.remaining.first {
                    Button("Siguiente: \(model.blocks[next].letter) · \(blockName(next))") { model.start(block: next) }
                        .buttonStyle(FitButtonStyle())
                    ForEach(model.remaining.dropFirst(), id: \.self) { b in
                        Button("Ir a \(model.blocks[b].letter) · \(blockName(b))") { model.start(block: b) }
                            .buttonStyle(FitButtonStyle(tint: .fitExercise, filled: false))
                    }
                }
                Button("Terminar") { model.finishEarly() }
                    .buttonStyle(FitButtonStyle(tint: .fitMove, filled: false))
            }
        }
        .onAppear { WKInterfaceDevice.current().play(.success) }
    }

    private func blockName(_ index: Int) -> String {
        model.blocks[index].items.map(\.name).joined(separator: " + ")
    }

    // MARK: Resumen

    private var summaryScreen: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text(model.remaining.isEmpty ? "Rutina hecha" : "Terminar entreno")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                metric("TIEMPO", RunText.clock(Int(workout.elapsed(at: .now))), .fitTimer)
                metric("KCAL ACTIVAS", "\(workout.activeKcal)", .fitMove)
                metric("PULSO MEDIO", workout.avgHeartRate.map { "\($0) ppm" } ?? "--", .fitMove)
                metric("SERIES", "\(model.workSetsDone)", .fitExercise)
                rirRows
                if let error = workout.error {
                    Text(error).font(.system(size: 11)).foregroundStyle(Color.fitMove)
                }
                if saving {
                    ProgressView().frame(maxWidth: .infinity)
                } else {
                    Button("Guardar") { Task { await save() } }
                        .buttonStyle(FitButtonStyle())
                        .disabled(model.results.isEmpty)
                    if model.canResume {
                        Button("Seguir entrenando") { model.resume() }
                            .buttonStyle(FitButtonStyle(tint: .fitExercise, filled: false))
                    }
                    Button("Descartar") { confirmDiscard = true }
                        .buttonStyle(FitButtonStyle(tint: .fitMove, filled: false))
                }
            }
        }
    }

    private func metric(_ label: String, _ value: String, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label).font(.system(size: 10, weight: .semibold)).foregroundStyle(Color.fitSecondary)
            Text(value).font(.metric(24)).foregroundStyle(tint)
        }
    }

    private func save() async {
        saving = true
        let start = workout.startDate ?? .now
        let hk = await workout.finish()
        let result = model.result(start: start, end: hk?.endDate ?? .now, healthKitID: hk?.uuid,
                                  kcal: workout.activeKcal > 0 ? workout.activeKcal : nil,
                                  avgHR: workout.avgHeartRate, maxHR: workout.maxHeartRate)
        store.send(result)
        store.saveInProgress(nil)
        WKInterfaceDevice.current().play(.success)
        onClose()
    }
}

/// Pesos por % del RM del ejercicio en curso; tocar uno lo pone en la serie.
private struct RepMaxList: View {
    let name: String
    let oneRM: Double
    let grid: [Double]?
    let onPick: (Double) -> Void

    var body: some View {
        List {
            Text("1RM \(RunText.kg(oneRM)) kg").font(.metric(20)).foregroundStyle(Color.fitStand)
                .listRowBackground(Color.clear)
            ForEach(RepMax.percents, id: \.self) { pct in
                let kg = RepMax.nearest(oneRM * Double(pct) / 100, grid: grid)
                Button { onPick(kg) } label: {
                    HStack {
                        Text("\(pct) %").font(.system(size: 16, weight: .semibold, design: .rounded))
                        Spacer()
                        Text("\(RunText.kg(kg)) kg").font(.metric(16)).foregroundStyle(Color.fitExercise)
                    }
                }
            }
        }
        .navigationTitle(name)
    }
}

private struct RIRChipStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold, design: .rounded))
            .foregroundStyle(Color.fitExercise)
            .frame(maxWidth: .infinity, minHeight: 30)
            .background(Color.fitExercise.opacity(configuration.isPressed ? 0.45 : 0.22), in: .capsule)
    }
}
