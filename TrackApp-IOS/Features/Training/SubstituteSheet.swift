//
//  SubstituteSheet.swift
//  TrackApp-IOS
//
//  «Sustituir»: máquina ocupada o material que no hay. Lista los ejercicios del
//  banco que cargan los mismos músculos y se pueden hacer en el sitio activo; al
//  elegir uno se cambia en la sesión conservando las reps.
//

import SwiftUI

struct SubstituteSheet: View {
    let entry: DraftExercise
    let bank: [GymExercise]
    let place: GymPlace?
    let onPick: (GymExercise) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var anywhere = false

    private func candidate(_ ex: GymExercise) -> ExerciseSubstitutes.Candidate {
        .init(id: ex.id, name: ex.name, involvement: ex.involvement, family: ex.family,
              equipment: ex.equipment, extraEquipment: ex.extraEquipment)
    }

    private var matches: [ExerciseSubstitutes.Match] {
        let me = bank.first { $0.id == entry.bankID }
        let target = me.map(candidate) ?? .init(id: entry.bankID ?? UUID(), name: entry.name,
                                                involvement: entry.involvement, family: nil, equipment: entry.equipment)
        return ExerciseSubstitutes.rank(for: target, among: bank.map(candidate), place: anywhere ? nil : place, limit: 10)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let place {
                        Toggle(isOn: $anywhere) {
                            Text("Incluir lo que no hay en \(place.name)").font(.body(15))
                        }
                        .tint(Color.brand)
                    }
                    let list = matches
                    if list.isEmpty {
                        Text("No hay ejercicios parecidos con el material de este sitio.")
                            .font(.body(14)).foregroundStyle(Color.mutedForeground)
                    }
                    ForEach(list) { m in
                        if let ex = bank.first(where: { $0.id == m.id }) {
                            Button { onPick(ex); dismiss() } label: { row(ex, m) }
                                .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, Metrics.hPadding)
                .padding(.vertical, 16)
            }
            .background(Color.appBackground)
            .navigationTitle("Sustituir \(entry.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } } }
        }
    }

    private func row(_ ex: GymExercise, _ m: ExerciseSubstitutes.Match) -> some View {
        HStack(spacing: 12) {
            Image(systemName: ex.equipment.icon).font(.body(18)).foregroundStyle(Color.brand).frame(width: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text(ex.name).font(.body(16, weight: .semibold)).foregroundStyle(Color.appForeground)
                Text(([m.sameFamily ? "Mismo movimiento" : nil,
                       "Parecido \(Int((min(1, m.score - (m.sameFamily ? 0.25 : 0)) * 100).rounded())) %",
                       ex.equipment.label] as [String?]).compactMap { $0 }.joined(separator: " · "))
                    .font(.body(12)).foregroundStyle(Color.mutedForeground)
                Text(ex.involvement.prefix(3).map { "\($0.muscle.label) \($0.pct)%" }.joined(separator: " · "))
                    .font(.body(12)).foregroundStyle(Color.mutedForeground)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").foregroundStyle(Color.mutedForeground)
        }
        .padding(12)
        .background(Color.card, in: .rect(cornerRadius: Radius.base))
    }
}
