//
//  WeeklyBalanceView.swift
//  TrackApp-IOS
//
//  Mini balance de 7 días (§9.2, bloque derecho de la EnergyCard): número neto,
//  línea de estado y barras divergentes por día. Estados insuficientes sustituyen
//  todo el bloque.
//

import SwiftUI

struct WeeklyBalanceView: View {
    let balance: WeekBalance
    let hasGoal: Bool
    /// Acción del link "Configura tu objetivo" (→ Ajustes).
    var onConfigureGoal: () -> Void = {}

    var body: some View {
        if !hasGoal {
            noGoalState
        } else if balance.loggedDays < 3 {
            fewDaysState
        } else {
            fullState
        }
    }

    // MARK: - Estado completo

    private var fullState: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("BALANCE 7 DÍAS")
                    .font(.body(11, weight: .medium))
                    .tracking(0.6)
                    .foregroundStyle(Color.mutedForeground)
                Spacer(minLength: 4)
                Text("\(balance.loggedDays)/\(balance.totalDays) d")
                    .font(.body(10))
                    .monospacedDigit()
                    .foregroundStyle(Color.mutedForeground)
            }

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(balance.net.map { Fmt.signedInt($0) } ?? Fmt.dash)
                    .font(.display(24))
                    .monospacedDigit()
                    .foregroundStyle(balance.status == .onTrack ? Color.brandText : Color.appForeground)
                Text("kcal")
                    .font(.body(12))
                    .foregroundStyle(Color.mutedForeground)
            }

            Text(statusText)
                .font(.body(12, weight: .medium))
                .foregroundStyle(balance.status == .onTrack ? Color.brandText : Color.appForeground)

            BalanceBars(days: balance.days)
        }
    }

    private var statusText: String {
        let text = switch balance.status {
        case .onTrack: "En plan esta semana"
        case .over: "Por encima del plan"
        case .under: "Por debajo del plan"
        case .insufficient: ""
        }
        return balance.loggedDays < balance.totalDays ? text + " · parcial" : text
    }

    // MARK: - Estados insuficientes

    private var noGoalState: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Configura tu objetivo para ver el balance")
                .font(.body(12))
                .foregroundStyle(Color.mutedForeground)
            Button(action: onConfigureGoal) {
                Text("Configura tu objetivo")
                    .font(.body(12, weight: .medium))
                    .foregroundStyle(Color.brandText)
                    .underline()
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var fewDaysState: some View {
        let remaining = max(0, 3 - balance.loggedDays)
        return Text("Registra \(remaining) día\(remaining == 1 ? "" : "s") más para ver el balance")
            .font(.body(12))
            .foregroundStyle(Color.mutedForeground)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Barras divergentes

private struct BalanceBars: View {
    let days: [DayBalance]

    private let trackHeight: CGFloat = 32
    private let barWidth: CGFloat = 8
    private let maxBarHeight: CGFloat = 14

    private var maxAbs: Int {
        max(1, days.compactMap { $0.net.map(abs) }.max() ?? 1)
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(days) { day in
                VStack(spacing: 4) {
                    ZStack {
                        // Línea central
                        Rectangle()
                            .fill(Color.hairline)
                            .frame(height: 1)
                        bar(for: day)
                    }
                    .frame(height: trackHeight)

                    Text(initial(for: day.weekdayIndex))
                        .font(.body(9, weight: .medium))
                        .foregroundStyle(isWeekend(day.weekdayIndex) ? Color.brandText : Color.mutedForeground)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    @ViewBuilder
    private func bar(for day: DayBalance) -> some View {
        if let net = day.net {
            let height = max(2, (CGFloat(abs(net)) / CGFloat(maxAbs) * maxBarHeight).rounded())
            // net ≥ 0 → arriba (brand sólido); net < 0 → abajo (brand 55%).
            VStack(spacing: 0) {
                if net >= 0 {
                    Capsule()
                        .fill(Color.brand)
                        .frame(width: barWidth, height: height)
                    Spacer(minLength: 0)
                } else {
                    Spacer(minLength: 0)
                    Capsule()
                        .fill(Color.brand.opacity(0.55))
                        .frame(width: barWidth, height: height)
                }
            }
        } else {
            // Día sin registro → puntito centrado.
            Circle()
                .fill(Color.muted)
                .frame(width: 5, height: 5)
        }
    }

    private func initial(for weekdayIndex: Int) -> String {
        let initials = WeekBalance.weekdayInitials
        guard weekdayIndex >= 0 && weekdayIndex < initials.count else { return "" }
        return initials[weekdayIndex]
    }

    private func isWeekend(_ weekdayIndex: Int) -> Bool {
        weekdayIndex == 0 || weekdayIndex == 6
    }
}

#Preview {
    let sample: [DayBalance] = [
        .init(weekdayIndex: 6, net: 300),
        .init(weekdayIndex: 0, net: -450),
        .init(weekdayIndex: 1, net: 120),
        .init(weekdayIndex: 2, net: nil),
        .init(weekdayIndex: 3, net: 200),
        .init(weekdayIndex: 4, net: -150),
        .init(weekdayIndex: 5, net: 80)
    ]
    var wb = WeekBalance()
    wb.status = .onTrack
    wb.net = 300
    wb.loggedDays = 6
    wb.days = sample

    return WeeklyBalanceView(balance: wb, hasGoal: true)
        .padding()
        .frame(width: 200)
        .background(Color.card)
}
