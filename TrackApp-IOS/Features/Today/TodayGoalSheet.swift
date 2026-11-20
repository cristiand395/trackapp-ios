//
//  TodayGoalSheet.swift
//  TrackApp-IOS
//
//  Modal "Energía de hoy" (§9.3): desglose de kcal, bonus por actividad, macros
//  y balance semanal. Se abre al tocar la EnergyCard.
//

import SwiftUI

struct TodayGoalSheet<Activity: View>: View {
    let baseGoalKcal: Int
    let activityBonus: Int
    let activeKcalToday: Int?
    let avgActiveKcal: Int?
    let eatenKcal: Int
    let macros: TodayMacros
    let balance: WeekBalance
    let hint: EnergyHint?
    /// Pasos, kcal activas, sueño y pesaje: arriba del detalle.
    @ViewBuilder var activity: Activity

    @Environment(\.dismiss) private var dismiss

    private var adjusted: Int { baseGoalKcal + activityBonus }
    private var remaining: Int { adjusted - eatenKcal }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    SectionHeader("Actividad y peso")
                    activity

                    SectionHeader("Energía de hoy")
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

                    if let hint {
                        Label(hint.text, systemImage: hint.icon)
                            .font(.body(12, weight: hint.isWarning ? .medium : .regular))
                            .foregroundStyle(hint.isWarning ? Color.destructive : Color.mutedForeground)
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

                    SectionHeader("Macros de hoy")
                    MacrosSection(macros: macros)

                    SectionHeader("Balance de 7 días")
                    Card {
                        WeeklyBalanceView(balance: balance)
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color.appBackground)
            .navigationTitle("Detalle del día")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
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
                       activeKcalToday: 296, avgActiveKcal: 176, eatenKcal: 419,
                       macros: {
                           var value = TodayMacros()
                           value.protein = .init(eaten: 88, goal: 132)
                           value.carbs = .init(eaten: 190, goal: 268)
                           value.fat = .init(eaten: 36, goal: 59)
                           value.fiber = .init(eaten: 17, goal: 30)
                           return value
                       }(),
                       balance: {
                           var value = WeekBalance()
                           value.loggedDays = 4
                           value.net = -120
                           value.status = .onTrack
                           return value
                       }(),
                       hint: EnergyHint(icon: "figure.walk", text: "Un paseo suave puede equilibrar el exceso.")) {
            Text("Actividad")
        }
    }
}
