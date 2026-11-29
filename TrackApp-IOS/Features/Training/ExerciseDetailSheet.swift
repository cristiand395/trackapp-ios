//
//  ExerciseDetailSheet.swift
//  TrackApp-IOS
//
//  Ficha de un ejercicio del banco: monigote animado (si lo tiene), versión con
//  peso de los corporales, músculos con su %, técnica, consejos e historial.
//  Desde aquí se abre el editor.
//

import SwiftUI

struct ExerciseDetailSheet: View {
    @Bindable var exercise: GymExercise
    @Environment(\.dismiss) private var dismiss
    @State private var showHistory = false
    @State private var showEditor = false
    @State private var withWeight = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    let weighted = ExerciseFigure.weightedForSeed(exercise.seedID)
                    if let figure = withWeight ? weighted?.figure : ExerciseFigure.forSeed(exercise.seedID) {
                        StickFigureView(figure: figure)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                            .background(Color.muted.opacity(0.5), in: .rect(cornerRadius: Radius.base))
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text(exercise.name).font(.display(26)).foregroundStyle(Color.appForeground)
                        FlowLayout(spacing: 8) {
                            if exercise.equipment != .otro {
                                Pill(text: exercise.equipment.label, systemImage: exercise.equipment.icon)
                            }
                            ForEach(exercise.extraEquipment) { extra in
                                Pill(text: "+ \(extra.label)", systemImage: extra.icon, color: .mutedForeground)
                            }
                            if let level = exercise.level {
                                Pill(text: level.label, systemImage: "chart.bar", color: .protein)
                            }
                        }
                    }

                    if let weighted {
                        Toggle(isOn: $withWeight) {
                            Label("Con peso", systemImage: "plus.circle").font(.body(15, weight: .medium))
                                .foregroundStyle(Color.appForeground)
                        }
                        .tint(Color.brand)
                        if withWeight {
                            Label(weighted.how, systemImage: "scalemass")
                                .font(.body(14)).foregroundStyle(Color.appForeground)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(12)
                                .background(Color.accentTinted, in: .rect(cornerRadius: Radius.base))
                        }
                    }

                    if !exercise.involvement.isEmpty { muscles }

                    if !exercise.instructions.isEmpty {
                        section("Técnica") {
                            ForEach(Array(exercise.instructions.enumerated()), id: \.offset) { i, step in
                                Text("\(i + 1). \(step)").font(.body(15))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    if !exercise.tips.isEmpty {
                        section("Ojo con") {
                            ForEach(exercise.tips, id: \.self) { tip in
                                Label(tip, systemImage: "exclamationmark.triangle")
                                    .font(.body(15)).foregroundStyle(Color.appForeground)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }

                    Button { showHistory = true } label: {
                        Label("Historial", systemImage: "clock.arrow.circlepath")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
                .padding(.horizontal, Metrics.hPadding)
                .padding(.vertical, 16)
            }
            .screenBackground()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } }
                ToolbarItem(placement: .primaryAction) { Button("Editar") { showEditor = true } }
            }
            .sheet(isPresented: $showHistory) {
                ExerciseHistorySheet(exerciseName: exercise.name, title: exercise.name)
            }
            .sheet(isPresented: $showEditor) {
                ExerciseEditorSheet(exercise: exercise, onDone: { showEditor = false })
            }
        }
        .presentationDetents([.large])
    }

    private var muscles: some View {
        section("Músculos") {
            ForEach(exercise.involvement, id: \.muscle) { share in
                HStack(spacing: 10) {
                    Text(share.muscle.label).font(.body(15))
                        .foregroundStyle(Color.appForeground)
                        .frame(width: 130, alignment: .leading)
                    AppProgressBar(fraction: Double(share.pct) / 100, height: 8)
                    Text("\(share.pct)%").font(.body(14, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(Color.brandText)
                        .frame(width: 40, alignment: .trailing)
                }
            }
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                Text(title).font(.body(17, weight: .semibold)).foregroundStyle(Color.appForeground)
                content()
            }
        }
    }
}
