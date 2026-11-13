//
//  ActivitySection.swift
//  TrackApp-IOS
//
//  Resumen compacto al final de Hoy: pasos, kcal activas, sueño y media de
//  peso de 7 días en una sola tarjeta. Sin dato → "—".
//

import SwiftUI

struct ActivitySection: View {
    let steps: Int?
    let activeKcal: Int?
    let sleepMinutes: Int?
    /// >1 = la noche se durmió en varios tramos (se suman todos).
    var sleepSegments: Int? = nil
    let weighIn: WeighInWeek
    /// Abre el análisis y la recomendación de descanso.
    var onTapSleep: () -> Void = {}

    var body: some View {
        Card(padding: 12) {
            HStack(alignment: .top, spacing: 0) {
                MiniStat(label: "Pasos", icon: "figure.walk", iconColor: .brand,
                         value: steps.map { Fmt.int($0) } ?? Fmt.dash)
                divider
                MiniStat(label: "Kcal act.", icon: "flame.fill", iconColor: .kcal,
                         value: activeKcal.map { Fmt.int($0) } ?? Fmt.dash)
                divider
                Button(action: onTapSleep) {
                    MiniStat(label: "Sueño", icon: "moon.fill", iconColor: .fat,
                             value: Fmt.sleep(minutes: sleepMinutes),
                             detail: (sleepSegments ?? 0) > 1 ? "\(sleepSegments ?? 0) tramos" : nil)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Muestra el análisis y la recomendación de descanso")
                divider
                MiniStat(label: "Peso 7d", icon: "scalemass.fill", iconColor: .protein,
                         value: weighIn.averageKg.map { "\(Fmt.decimal($0, places: 1)) kg" } ?? Fmt.dash,
                         detail: "\(weighIn.daysWeighed)/7 pesajes",
                         detailHighlight: weighIn.daysWeighed >= 5)
            }
        }
    }

    private var divider: some View {
        Rectangle().fill(Color.muted).frame(width: 1, height: 36).padding(.top, 4)
    }
}

private struct MiniStat: View {
    let label: String
    let icon: String
    let iconColor: Color
    let value: String
    var detail: String? = nil
    var detailHighlight = false

    var body: some View {
        VStack(spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.body(10, weight: .semibold))
                    .foregroundStyle(iconColor)
                Text(label.uppercased())
                    .font(.body(9, weight: .medium))
                    .tracking(0.4)
                    .foregroundStyle(Color.mutedForeground)
                    .lineLimit(1)
            }
            Text(value)
                .font(.display(17))
                .monospacedDigit()
                .foregroundStyle(Color.appForeground)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let detail {
                Text(detail)
                    .font(.body(9))
                    .foregroundStyle(detailHighlight ? Color.brandText : Color.mutedForeground)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    ActivitySection(steps: 6875, activeKcal: 176, sleepMinutes: 380, sleepSegments: 2,
                    weighIn: WeighInWeek(weighedDays: [true, false, true, true, false, true, false],
                                         averageKg: 65.7, previousAverageKg: 65.5),
                    onTapSleep: {})
        .padding()
        .background(Color.appBackground)
}
