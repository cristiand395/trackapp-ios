//
//  EnergyCard.swift
//  TrackApp-IOS
//
//  Tarjeta de energía (§9.2): ring a la izquierda + mini balance 7 días a la
//  derecha, con decoración de círculo verde difuso en la esquina superior
//  izquierda. Tappable (abre §9.3) si hay objetivo.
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
    let activityBonus: Int
    let remaining: Int?
    let balance: WeekBalance

    /// Aviso opcional bajo el anillo (caminata para compensar, o nota de objetivo bajo).
    var hint: EnergyHint? = nil
    var onTapGoal: () -> Void = {}
    var onConfigureGoal: () -> Void = {}

    private var hasGoal: Bool { baseGoalKcal != nil }

    var body: some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBackground)
            .overlay(alignment: .topTrailing) {
                if hasGoal {
                    Image(systemName: "chevron.right")
                        .font(.body(13, weight: .semibold))
                        .foregroundStyle(Color.mutedForeground)
                        .padding(14)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: Radius.card))
            .onTapGesture { if hasGoal { onTapGoal() } }
            .accessibilityAddTraits(hasGoal ? .isButton : [])
    }

    private var content: some View {
        VStack(spacing: 12) {
            HStack(alignment: .top, spacing: 16) {
                // Izquierda: ring + pills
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

                    if activityBonus > 0 {
                        Pill(text: "\(Fmt.signedInt(activityBonus)) por actividad",
                             systemImage: "flame.fill",
                             color: .brand,
                             font: .body(10, weight: .semibold))
                    }
                }
                .frame(maxWidth: .infinity)

                // Derecha: mini balance 7 días
                WeeklyBalanceView(balance: balance, hasGoal: hasGoal, onConfigureGoal: onConfigureGoal)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            // Aviso informativo bajo el anillo (compensar exceso / objetivo bajo).
            if let hint {
                HStack(spacing: 6) {
                    Image(systemName: hint.icon)
                    Text(hint.text)
                    Spacer(minLength: 0)
                }
                .font(.body(12))
                .foregroundStyle(hint.isWarning ? Color.destructive : Color.mutedForeground)
                .padding(.top, 2)
            }
        }
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: Radius.card)
            .fill(Color.card)
            .overlay(alignment: .topLeading) {
                Circle()
                    .fill(Color.brand.opacity(0.15))
                    .frame(width: 160, height: 160)
                    .blur(radius: 48)
                    .offset(x: -50, y: -60)
            }
            .clipShape(RoundedRectangle(cornerRadius: Radius.card))
    }
}

#Preview {
    var wb = WeekBalance()
    wb.status = .onTrack
    wb.net = 300
    wb.loggedDays = 6
    wb.days = [
        .init(weekdayIndex: 6, net: 300), .init(weekdayIndex: 0, net: -450),
        .init(weekdayIndex: 1, net: 120), .init(weekdayIndex: 2, net: nil),
        .init(weekdayIndex: 3, net: 200), .init(weekdayIndex: 4, net: -150),
        .init(weekdayIndex: 5, net: 80)
    ]

    return EnergyCard(eatenKcal: 419, baseGoalKcal: 1903, adjustedGoalKcal: 2023,
                      activityBonus: 120, remaining: 1604, balance: wb)
        .padding()
        .background(Color.appBackground)
}
