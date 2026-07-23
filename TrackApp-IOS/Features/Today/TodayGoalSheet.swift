//
//  TodayGoalSheet.swift
//  TrackApp-IOS
//
//  Modal "Objetivo de hoy" (§9.3): explica cómo el bonus por actividad ajusta el
//  objetivo base. Se abre al tocar la EnergyCard (solo si hay objetivo).
//

import SwiftUI

struct TodayGoalSheet: View {
    let baseGoalKcal: Int
    let activityBonus: Int
    let activeKcalToday: Int?
    let avgActiveKcal: Int?
    let eatenKcal: Int

    @Environment(\.dismiss) private var dismiss

    private var adjusted: Int { baseGoalKcal + activityBonus }
    private var remaining: Int { adjusted - eatenKcal }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Tu objetivo base ya incluye tu actividad media. Solo se suma lo que hoy te has movido por encima de esa media; el gasto activo nunca se resta.")
                        .font(.body(13))
                        .foregroundStyle(Color.mutedForeground)

                    Card {
                        VStack(spacing: 12) {
                            row("Objetivo base", "\(Fmt.int(baseGoalKcal)) kcal")
                            row("Bonus por actividad", "\(Fmt.signedInt(activityBonus)) kcal")
                            Divider().overlay(Color.hairline)
                            row("Objetivo de hoy", "\(Fmt.int(adjusted)) kcal", emphasized: true)
                        }
                    }

                    Text(contextualNote)
                        .font(.body(11))
                        .foregroundStyle(Color.mutedForeground)

                    Card {
                        VStack(spacing: 12) {
                            row("Comido", "\(Fmt.int(eatenKcal)) kcal")
                            row(remaining >= 0 ? "Restantes" : "De más",
                                "\(Fmt.int(abs(remaining))) kcal",
                                valueColor: remaining >= 0 ? .brandText : .destructive)
                        }
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color.appBackground)
            .navigationTitle("Objetivo de hoy")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var contextualNote: String {
        let hasActive = (activeKcalToday ?? 0) > 0
        guard hasActive else { return "Aún sin actividad registrada hoy: sin bonus por ahora." }
        guard let avg = avgActiveKcal else { return "Sin media de actividad todavía para comparar." }
        let today = activeKcalToday ?? 0
        if activityBonus > 0 {
            return "Bonus = activas hoy − tu media = \(Fmt.int(today)) − \(Fmt.int(avg)) = \(Fmt.signedInt(activityBonus)) kcal."
        } else {
            return "Hoy (\(Fmt.int(today))) ≤ tu media (\(Fmt.int(avg))): sin bonus."
        }
    }

    private func row(_ label: String, _ value: String,
                     emphasized: Bool = false, valueColor: Color? = nil) -> some View {
        HStack {
            Text(label)
                .font(.body(emphasized ? 15 : 14, weight: emphasized ? .semibold : .regular))
                .foregroundStyle(emphasized ? Color.appForeground : Color.mutedForeground)
            Spacer()
            Text(value)
                .font(.body(emphasized ? 15 : 14, weight: emphasized ? .bold : .regular))
                .monospacedDigit()
                .foregroundStyle(valueColor ?? (emphasized ? Color.brandText : Color.appForeground))
        }
    }
}

#Preview {
    Color.clear.sheet(isPresented: .constant(true)) {
        TodayGoalSheet(baseGoalKcal: 1903, activityBonus: 120,
                       activeKcalToday: 296, avgActiveKcal: 176, eatenKcal: 419)
    }
}
