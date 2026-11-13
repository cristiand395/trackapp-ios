//
//  EnergyCard.swift
//  TrackApp-IOS
//
//  Tarjeta de energía (§9.2): ring a la izquierda con lo que queda del día
//  debajo, y resumen de macros a la derecha. El balance semanal vive en el
//  modal §9.3, pero la diferencia con el objetivo se queda aquí: es el número
//  que decide la siguiente comida y no debe costar un toque leerlo.
//

import SwiftUI

struct EnergyHint {
    let icon: String
    let text: String
    var isWarning: Bool = false
}

struct EnergyCard: View {
    let eatenKcal: Int
    let baseGoalKcal: Int?
    let adjustedGoalKcal: Int?
    let macros: TodayMacros

    var onTapGoal: () -> Void = {}
    var onConfigureGoal: () -> Void = {}

    private var hasGoal: Bool { baseGoalKcal != nil }

    /// Lo que queda para el objetivo (negativo = pasado). Se deriva aquí en vez
    /// de recibirse: son dos valores que la tarjeta ya tiene.
    private var remaining: Int? {
        guard let goal = adjustedGoalKcal else { return nil }
        return goal - eatenKcal
    }

    var body: some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBackground)
            .overlay(alignment: .topTrailing) {
                Image(systemName: "chevron.right")
                    .font(.body(13, weight: .semibold))
                    .foregroundStyle(Color.mutedForeground)
                    .padding(14)
            }
            .contentShape(RoundedRectangle(cornerRadius: Radius.card))
            .onTapGesture { hasGoal ? onTapGoal() : onConfigureGoal() }
            .accessibilityAddTraits(.isButton)
    }

    private var content: some View {
        HStack(alignment: .center, spacing: 16) {
            // Izquierda: lectura energética inmediata.
            VStack(spacing: 10) {
                EnergyRing(eatenKcal: eatenKcal, goalKcal: adjustedGoalKcal)
                if let remaining, hasGoal {
                    if remaining >= 0 {
                        Pill(text: "\(Fmt.int(remaining)) restantes", color: .brand)
                    } else {
                        Pill(text: "\(Fmt.int(abs(remaining))) de más",
                             color: .destructive, backgroundOpacity: 0.10)
                    }
                }
            }
            .frame(maxWidth: .infinity)

            // Derecha: macros que guían la siguiente comida.
            CompactMacrosSummary(macros: macros)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: Radius.card)
            .fill(Color.card)
            .overlay(alignment: .topLeading) {
                // Halo de marca: degradado radial en vez de un círculo con blur,
                // que el compositor recalculaba en cada fotograma de scroll.
                RadialGradient(
                    stops: [
                        .init(color: Color.brand.opacity(0.15), location: 0),
                        .init(color: Color.brand.opacity(0.11), location: 0.35),
                        .init(color: Color.brand.opacity(0.04), location: 0.7),
                        .init(color: Color.brand.opacity(0), location: 1)
                    ],
                    center: .center, startRadius: 0, endRadius: 150)
                    .frame(width: 300, height: 300)
                    .offset(x: -120, y: -130)
            }
            .clipShape(RoundedRectangle(cornerRadius: Radius.card))
    }
}

#Preview {
    return EnergyCard(eatenKcal: 2287, baseGoalKcal: 1903, adjustedGoalKcal: 2132,
                      macros: {
        var value = TodayMacros()
        value.protein = .init(eaten: 88, goal: 132)
        value.carbs = .init(eaten: 190, goal: 268)
        value.fat = .init(eaten: 36, goal: 59)
        value.fiber = .init(eaten: 17, goal: 30)
        return value
    }())
        .padding()
        .background(Color.appBackground)
}
