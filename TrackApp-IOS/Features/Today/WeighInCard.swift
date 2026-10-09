//
//  WeighInCard.swift
//  TrackApp-IOS
//
//  Hoy › Peso: media de 7 días, cambio frente a la semana anterior y cuántos
//  de los últimos 7 días hubo pesaje. Empuja a pesarse a diario sin dar
//  importancia al número suelto de hoy.
//

import SwiftUI

struct WeighInCard: View {
    let week: WeighInWeek

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("MEDIA 7 DÍAS")
                            .font(.body(11, weight: .medium))
                            .tracking(0.5)
                            .foregroundStyle(Color.mutedForeground)
                        Text(week.averageKg.map { "\(Fmt.decimal($0, places: 1)) kg" } ?? Fmt.dash)
                            .font(.display(24))
                            .monospacedDigit()
                            .foregroundStyle(Color.appForeground)
                        if let change = week.changeKg {
                            Text("\(Fmt.signed(change, places: 1)) kg vs semana anterior")
                                .font(.body(11))
                                .foregroundStyle(Color.mutedForeground)
                        }
                    }
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 6) {
                        Text("Pesajes \(week.daysWeighed)/7")
                            .font(.body(13, weight: .semibold))
                            .foregroundStyle(week.daysWeighed >= 5 ? Color.brandText : Color.appForeground)
                        HStack(spacing: 5) {
                            ForEach(Array(week.weighedDays.enumerated()), id: \.offset) { _, done in
                                Circle()
                                    .fill(done ? Color.brand : Color.muted)
                                    .frame(width: 9, height: 9)
                            }
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(week.daysWeighed) de los últimos 7 días con pesaje")
                    }
                }
                Text(week.weighedToday
                     ? "Hoy ya te has pesado. Cuenta la media, no el número de hoy."
                     : "Pésate al despertar, después del baño y antes de comer o beber.")
                    .font(.body(12))
                    .foregroundStyle(Color.mutedForeground)
            }
        }
    }
}

#Preview {
    WeighInCard(week: WeighInWeek(weighedDays: [true, false, true, true, false, true, false],
                                  averageKg: 65.7, previousAverageKg: 65.5))
        .padding()
}
