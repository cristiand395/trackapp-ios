//
//  CompositionHistoryCard.swift
//  TrackApp-IOS
//
//  Ajustes › Objetivo y nutrición: peso, masa magra y grasa en 3, 6 y 12 meses.
//  Responde a "¿estoy ganando músculo o solo grasa?" con la escala de tiempo en
//  la que la báscula de bioimpedancia sirve para algo.
//

import SwiftUI

struct CompositionHistoryCard: View {
    let periods: [CompositionPeriod]

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "chart.line.uptrend.xyaxis")
                        .font(.body(15, weight: .medium))
                        .foregroundStyle(Color.brand)
                    Text("Composición a largo plazo")
                        .font(.body(14, weight: .semibold))
                        .foregroundStyle(Color.appForeground)
                }
                HStack {
                    Text("").frame(width: 70, alignment: .leading)
                    column("Peso"); column("Músculo"); column("Grasa")
                }
                .font(.body(11, weight: .medium))
                .foregroundStyle(Color.mutedForeground)

                ForEach(periods, id: \.months) { p in
                    HStack {
                        Text(p.months == 12 ? "12 meses" : "\(p.months) meses")
                            .font(.body(13, weight: .medium))
                            .foregroundStyle(Color.appForeground)
                            .frame(width: 70, alignment: .leading)
                        if p.hasData {
                            value(p.weightChangeKg, color: .appForeground)
                            value(p.leanChangeKg, color: .protein)
                            value(p.fatChangeKg, color: .fat)
                        } else {
                            Text("Faltan pesajes (\(p.points))")
                                .font(.body(12))
                                .foregroundStyle(Color.mutedForeground)
                                .frame(maxWidth: .infinity, alignment: .trailing)
                        }
                    }
                }

                Text("La báscula estima la grasa por bioimpedancia, con 1-2 puntos de error según cómo estés de hidratado. Fíate de la tendencia de varios meses, no de cambios de medio kilo.")
                    .font(.body(11))
                    .foregroundStyle(Color.mutedForeground)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func column(_ title: String) -> some View {
        Text(title).frame(maxWidth: .infinity, alignment: .trailing)
    }

    /// Color de la métrica (paleta de datos). Por debajo de 0,3 kg va en gris:
    /// es ruido de la báscula, no un cambio.
    private func value(_ kg: Double?, color: Color) -> some View {
        let text = kg.map { "\(Fmt.signed($0, places: 1)) kg" } ?? Fmt.dash
        let isNoise = abs(kg ?? 0) < 0.3
        return Text(text)
            .font(.body(13, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(isNoise ? Color.mutedForeground : color)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }
}
