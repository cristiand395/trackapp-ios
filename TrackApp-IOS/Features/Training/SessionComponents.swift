//
//  SessionComponents.swift
//  TrackApp-IOS
//
//  Piezas compartidas por la sesión en edición (WorkoutPreviewSheet) y la sesión
//  guardada (WorkoutDetailSheet): fila de músculos trabajados con su % del
//  trabajo, filas de ejercicio con miniatura y resumen "4 series · 8 reps · 17,5 kg".
//

import SwiftUI

// MARK: - Datos

/// Serie reducida a lo que necesitan los resúmenes.
struct SessionSetInfo {
    var reps: Int?
    var weightKg: Double?
    var holdSeconds: Int?
    var isWarmup: Bool
}

enum SessionSummary {
    /// % del trabajo de la sesión por grupo muscular (series × % de implicación),
    /// de mayor a menor, redondeado para sumar 100.
    static func groupShares(_ items: [(involvement: [MuscleShare], workSets: Int)]) -> [(group: MuscleGroup, pct: Int)] {
        var work: [MuscleGroup: Double] = [:]
        for item in items {
            let sets = Double(max(1, item.workSets))
            for share in item.involvement { work[share.muscle.group, default: 0] += sets * Double(share.pct) }
        }
        let total = work.values.reduce(0, +)
        guard total > 0 else { return [] }
        var out = work.map { (group: $0.key, pct: Int(($0.value * 100 / total).rounded())) }
            .sorted { $0.pct != $1.pct ? $0.pct > $1.pct : $0.group.rawValue < $1.group.rawValue }
        let drift = 100 - out.reduce(0) { $0 + $1.pct }
        if drift != 0, !out.isEmpty { out[0].pct += drift }
        return out.filter { $0.pct > 0 }
    }

    /// "4 series · 8 reps · 17,5 kg": reps como rango si cambian, carga máxima.
    static func line(_ sets: [SessionSetInfo]) -> String {
        let work = sets.filter { !$0.isWarmup }
        var parts = ["\(work.count) serie\(work.count == 1 ? "" : "s")"]
        let reps = work.compactMap(\.reps)
        if let first = reps.first, let last = reps.last {
            parts.append(first == last && reps.allSatisfy { $0 == first } ? "\(first) reps" : "\(first)–\(last) reps")
        }
        let holds = work.compactMap(\.holdSeconds)
        if let h = holds.max() { parts.append("\(h) s") }
        if let kg = work.compactMap(\.weightKg).filter({ $0 > 0 }).max() { parts.append("\(Fmt.decimal(kg)) kg") }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Músculos a entrenar

struct SessionMuscleTiles: View {
    var title = "Músculos a entrenar"
    let shares: [(group: MuscleGroup, pct: Int)]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.display(20)).foregroundStyle(Color.appForeground)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 16) {
                    ForEach(shares, id: \.group) { item in
                        HStack(spacing: 10) {
                            Image(systemName: item.group.icon)
                                .font(.body(22, weight: .semibold))
                                .foregroundStyle(Color.brand)
                                .frame(width: 48, height: 48)
                                .background(Color.brand.opacity(0.12), in: .rect(cornerRadius: 12))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.group.label)
                                    .font(.body(15, weight: .medium)).foregroundStyle(Color.appForeground)
                                Text("\(item.pct)%")
                                    .font(.body(15, weight: .semibold)).monospacedDigit()
                                    .foregroundStyle(Color.brandText)
                            }
                        }
                    }
                }
            }
            .scrollClipDisabled()
        }
    }
}

// MARK: - Fila de ejercicio

/// Miniatura: icono del equipo y, en la esquina, el grupo muscular principal.
struct ExerciseThumb: View {
    let equipment: Equipment
    let kind: ExerciseKind
    let group: MuscleGroup?

    var body: some View {
        RoundedRectangle(cornerRadius: 14)
            .fill(Color.muted)
            .frame(width: 72, height: 84)
            .overlay {
                Image(systemName: equipment == .otro ? kind.icon : equipment.icon)
                    .font(.body(24, weight: .semibold))
                    .foregroundStyle(Color.mutedForeground)
            }
            .overlay(alignment: .bottomTrailing) {
                if let group {
                    Image(systemName: group.icon)
                        .font(.body(11, weight: .bold))
                        .foregroundStyle(Color.brand)
                        .frame(width: 26, height: 26)
                        .background(Color.card, in: .rect(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.hairline))
                        .offset(x: 6, y: 6)
                }
            }
            .padding(.trailing, 6).padding(.bottom, 6)
    }
}

struct SessionExerciseRow<Menu: View>: View {
    let name: String
    let summary: String
    let equipment: Equipment
    let kind: ExerciseKind
    let group: MuscleGroup?
    var tag: String? = nil
    var isNew = false
    var onTap: () -> Void
    @ViewBuilder var menu: Menu

    var body: some View {
        // El menú va fuera del botón: dentro de la etiqueta de un Button no recibe toques.
        HStack(spacing: 14) {
            Button(action: onTap) { content }
                .buttonStyle(.plain)
            menu
        }
    }

    private var content: some View {
        HStack(spacing: 14) {
            ExerciseThumb(equipment: equipment, kind: kind, group: group)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    if let tag {
                        Text(tag).font(.body(13, weight: .bold)).foregroundStyle(Color.mutedForeground)
                    }
                    if isNew {
                        Text("NUEVO")
                            .font(.body(10, weight: .bold)).tracking(0.5)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Color.brand.opacity(0.15), in: .capsule)
                            .foregroundStyle(Color.brandText)
                    }
                }
                Text(name)
                    .font(.body(19, weight: .semibold)).foregroundStyle(Color.appForeground)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    Image(systemName: "chart.bar.fill").font(.body(11))
                    Text(summary).font(.body(15)).monospacedDigit()
                }
                .foregroundStyle(Color.mutedForeground)
            }
            Spacer(minLength: 4)
        }
        .contentShape(Rectangle())
    }
}

/// Botón redondo "•••" para el menú de una fila o de la sesión.
struct EllipsisCircle: View {
    var body: some View {
        Image(systemName: "ellipsis")
            .font(.body(15, weight: .bold))
            .foregroundStyle(Color.appForeground)
            .frame(width: 40, height: 40)
            .background(Color.muted, in: .circle)
    }
}
