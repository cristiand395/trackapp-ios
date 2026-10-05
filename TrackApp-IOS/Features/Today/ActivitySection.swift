//
//  ActivitySection.swift
//  TrackApp-IOS
//
//  Grid de 3 tarjetas stat (§9.6): Pasos, Kcal act., Sueño. Sin dato → "—".
//

import SwiftUI

struct ActivitySection: View {
    let steps: Int?
    let activeKcal: Int?
    let sleepMinutes: Int?
    /// >1 = la noche se durmió en varios tramos (se suman todos).
    var sleepSegments: Int? = nil
    /// Abre el análisis y la recomendación de descanso.
    var onTapSleep: () -> Void = {}

    var body: some View {
        HStack(spacing: 12) {
            StatCard(label: "Pasos", icon: "figure.walk", iconColor: .brand,
                     value: steps.map { Fmt.int($0) } ?? Fmt.dash)
            StatCard(label: "Kcal act.", icon: "flame.fill", iconColor: .kcal,
                     value: activeKcal.map { Fmt.int($0) } ?? Fmt.dash)
            StatCard(label: "Sueño", icon: "moon.fill", iconColor: .fat,
                     value: Fmt.sleep(minutes: sleepMinutes),
                     detail: (sleepSegments ?? 0) > 1 ? "\(sleepSegments ?? 0) tramos" : nil,
                     action: onTapSleep)
        }
    }
}

private struct StatCard: View {
    let label: String
    let icon: String
    let iconColor: Color
    let value: String
    var detail: String? = nil
    var action: (() -> Void)? = nil

    @ViewBuilder
    var body: some View {
        if let action {
            Button(action: action) { cardContent }
                .buttonStyle(.plain)
                .accessibilityHint("Muestra el análisis y la recomendación de descanso")
        } else {
            cardContent
        }
    }

    private var cardContent: some View {
        Card(padding: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: icon)
                        .font(.body(12, weight: .semibold))
                        .foregroundStyle(iconColor)
                    Text(label.uppercased())
                        .font(.body(11, weight: .medium))
                        .tracking(0.5)
                        .foregroundStyle(Color.mutedForeground)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if action != nil {
                        Image(systemName: "chevron.right")
                            .font(.body(9, weight: .semibold))
                            .foregroundStyle(Color.mutedForeground)
                    }
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(value)
                        .font(.display(20))
                        .monospacedDigit()
                        .foregroundStyle(Color.appForeground)
                    if let detail {
                        Text(detail)
                            .font(.body(10))
                            .foregroundStyle(Color.mutedForeground)
                            .lineLimit(1)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(RoundedRectangle(cornerRadius: Radius.card))
    }
}

#Preview {
    ActivitySection(steps: 6875, activeKcal: 176, sleepMinutes: 380,
                    sleepSegments: 2, onTapSleep: {})
        .padding()
        .background(Color.appBackground)
}
