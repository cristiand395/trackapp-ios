//
//  RoutineListView.swift
//  TrackAppWatch
//
//  Inicio del reloj: las rutinas guardadas en el iPhone y, al tocar una, sus
//  bloques con el objetivo de hoy y el botón «Empezar».
//

import SwiftUI

struct RoutineListView: View {
    @Environment(WatchStore.self) private var store
    @State private var running: SavedRoutine?

    var body: some View {
        // El entreno ocupa toda la pantalla, sin el botón de cerrar de una hoja.
        if let r = running {
            RunView(routine: r, defaultRest: store.defaultRest) { running = nil }
        } else {
            list
        }
    }

    private var list: some View {
        NavigationStack {
            List {
                if let left = store.leftover {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Sesión a medias").font(.system(size: 15, weight: .semibold, design: .rounded))
                        Text("\(left.name) · \(left.sets.filter { !$0.isWarmup }.count) series sin guardar")
                            .font(.system(size: 12)).foregroundStyle(Color.fitSecondary)
                        Button("Enviar al iPhone") { store.resolveLeftover(send: true) }
                            .buttonStyle(FitButtonStyle())
                        Button("Borrar") { store.resolveLeftover(send: false) }
                            .buttonStyle(FitButtonStyle(tint: .fitMove, filled: false))
                    }
                    .listRowBackground(Color.fitPlatter.clipShape(.rect(cornerRadius: 14)))
                }
                if store.routines.isEmpty {
                    Text("Crea una rutina en el iPhone: Entreno › Nueva rutina. Llega sola aquí.")
                        .font(.system(size: 14)).foregroundStyle(Color.fitSecondary)
                        .listRowBackground(Color.clear)
                }
                ForEach(store.routines) { r in
                    NavigationLink(value: r.id) { RoutineRow(routine: r) }
                        .listRowBackground(Color.fitPlatter.clipShape(.rect(cornerRadius: 14)))
                }
                if let last = store.lastSession {
                    NavigationLink { SessionSummaryView(result: last) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Última sesión").font(.system(size: 15, weight: .semibold, design: .rounded))
                            Text("\(last.name) · \(last.start.formatted(.dateTime.day().month(.abbreviated))) · \(last.sets.filter { !$0.isWarmup }.count) series")
                                .font(.system(size: 12)).foregroundStyle(Color.fitSecondary).lineLimit(2)
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowBackground(Color.fitPlatter.clipShape(.rect(cornerRadius: 14)))
                }
                if store.pendingTransfers > 0 {
                    Label("\(store.pendingTransfers) sesión\(store.pendingTransfers == 1 ? "" : "es") esperando al iPhone",
                          systemImage: "iphone.and.arrow.forward")
                        .font(.system(size: 12)).foregroundStyle(Color.fitSecondary)
                        .listRowBackground(Color.clear)
                }
            }
            .navigationTitle("Rutinas")
            .navigationDestination(for: UUID.self) { id in
                if let r = store.routines.first(where: { $0.id == id }) {
                    RoutineDetailView(routine: r, defaultRest: store.defaultRest) { running = r }
                }
            }
        }
        .tint(.fitExercise)
    }
}

private struct RoutineRow: View {
    let routine: SavedRoutine

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "figure.strengthtraining.traditional")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color.fitExercise)
                .frame(width: 36, height: 36)
                .background(Color.fitExercise.opacity(0.22), in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                Text(routine.name).font(.system(size: 16, weight: .semibold, design: .rounded)).lineLimit(2)
                Text("\(routine.oneOff == true ? "Hoy · " : "")\(routine.blocks.count) bloque\(routine.blocks.count == 1 ? "" : "s") · \(routine.workSets) series")
                    .font(.system(size: 12)).foregroundStyle(Color.fitSecondary)
            }
        }
        .padding(.vertical, 6)
    }
}

struct RoutineDetailView: View {
    let routine: SavedRoutine
    let defaultRest: Int
    let onStart: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(routine.blocks) { block in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(block.letter)
                                .font(.system(size: 13, weight: .heavy, design: .rounded))
                                .foregroundStyle(.black)
                                .frame(width: 22, height: 22)
                                .background(Color.fitExercise, in: .circle)
                            Text(block.isSuperset ? "Superserie · \(block.rounds) rondas" : "\(block.rounds) series")
                                .font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.fitSecondary)
                        }
                        ForEach(Array(block.items.enumerated()), id: \.element.id) { i, item in
                            VStack(alignment: .leading, spacing: 1) {
                                Text("\(block.isSuperset ? block.tag(i) + " " : "")\(item.name)")
                                    .font(.system(size: 15, weight: .semibold)).lineLimit(2)
                                Text(RunText.target(item, set: 0))
                                    .font(.system(size: 12)).foregroundStyle(Color.fitSecondary)
                            }
                        }
                        Text(block.items[0].plan?.rests != nil && !block.isSuperset
                             ? (block.items[0].plan?.tramos != nil ? "Tramos seguidos" : "15 s entre tramos") + " · 2:30 entre escaleras"
                             : "Descanso \(RunText.clock(block.rest(default: defaultRest)))\(block.isSuperset ? " al acabar la ronda" : " entre series")")
                            .font(.system(size: 11)).foregroundStyle(Color.fitStand)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.fitPlatter, in: .rect(cornerRadius: 14))
                }
                Button("Empezar", action: onStart)
                    .buttonStyle(FitButtonStyle())
                    .padding(.top, 4)
            }
        }
        .navigationTitle(routine.name)
    }
}

/// Lo que se hizo en una sesión: cada ejercicio con sus series.
struct SessionSummaryView: View {
    let result: WatchSessionResult

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("\(result.durationMin) min\(result.activeKcal.map { " · \($0) kcal" } ?? "")")
                    .font(.metric(16)).foregroundStyle(Color.fitTimer)
                ForEach(Array(result.byExercise.enumerated()), id: \.offset) { _, x in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(x.name).font(.system(size: 15, weight: .semibold)).lineLimit(2)
                        ForEach(Array(x.sets.enumerated()), id: \.offset) { _, s in
                            Text(RunText.setLine(s))
                                .font(.system(size: 13)).foregroundStyle(s.isWarmup ? Color.fitSecondary : .white)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.fitPlatter, in: .rect(cornerRadius: 12))
                }
            }
        }
        .navigationTitle(result.name)
    }
}

/// Textos compartidos de las pantallas del reloj.
enum RunText {
    static func clock(_ seconds: Int) -> String {
        let s = max(0, seconds)
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
            : String(format: "%d:%02d", s / 60, s % 60)
    }

    static func kg(_ v: Double) -> String {
        v.rounded() == v ? String(Int(v)) : String(format: "%.1f", v).replacingOccurrences(of: ".", with: ",")
    }

    /// «110 kg × 3 · RIR 1», «Cal. 20 kg × 12», «45 s».
    static func setLine(_ s: WatchSessionResult.SetResult) -> String {
        let main = s.holdSeconds.map { "\($0) s" } ?? "\(s.reps ?? 0) reps"
        let load = s.weightKg.map { "\(kg($0)) kg × " + (s.holdSeconds.map { "\($0) s" } ?? "\(s.reps ?? 0)") } ?? main
        return (s.isWarmup ? "Cal. " : "") + load + (s.rir.map { " · RIR \($0)" } ?? "")
    }

    /// «+2», «−2,5», «=».
    static func delta(_ v: Double) -> String {
        v == 0 ? "=" : (v > 0 ? "+" : "−") + kg(abs(v))
    }

    /// «22,5 kg × 10», «12 reps», «45 s».
    static func best(_ b: SavedRoutine.Plan.Best) -> String {
        if let hold = b.holdSeconds, (b.reps ?? 0) == 0 {
            return b.kg.map { "\(kg($0)) kg × \(hold) s" } ?? "\(hold) s"
        }
        let reps = b.reps.map(String.init) ?? "–"
        return b.kg.map { "\(kg($0)) kg × \(reps)" } ?? "\(reps) reps"
    }

    /// «20 kg · 8-12 reps», «Corporal · 6-10 reps», «30 s».
    static func target(_ item: SavedRoutine.Item, set: Int) -> String {
        guard let p = item.plan else { return "\(item.sets) series" }
        let load = p.weight(forSet: set).map { "\(kg($0)) kg" } ?? (p.usesWeight ? "Peso a elegir" : "Corporal")
        if let hold = p.holdSeconds { return "\(load) · \(hold) s" }
        if let tramos = p.tramos { return "\(load) · escalera \(tramos.map(String.init).joined(separator: "-")) seguida" }
        if let ladder = p.reps { return "\(load) · escalera \(ladder.prefix(5).map(String.init).joined(separator: "-"))" }
        let reps = p.repMin == p.repMax ? "\(p.repMin)" : "\(p.repMin)-\(p.repMax)"
        return "\(load) · \(reps) reps"
    }
}
