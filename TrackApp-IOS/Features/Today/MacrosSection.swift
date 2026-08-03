//
//  MacrosSection.swift
//  TrackApp-IOS
//
//  Grid de 3 tarjetas de macros (§9.5): puntito de color + label, "{eaten}/{goal}g"
//  y barra de progreso animada.
//

import SwiftUI

struct MacrosSection: View {
    let macros: TodayMacros

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                MacroCard(label: "Proteína", color: .protein, macro: macros.protein)
                MacroCard(label: "Carbohidratos", color: .carbs, macro: macros.carbs)
                MacroCard(label: "Grasas", color: .fat, macro: macros.fat)
            }
            // Fibra: objetivo de salud (30-40 g/día), no un macro energético.
            MacroCard(label: "Fibra", color: .brand, macro: macros.fiber, overIsGood: true)
        }
    }
}

private struct MacroCard: View {
    let label: String
    let color: Color
    let macro: MacroProgress
    /// En fibra, pasarse es BUENO (no se marca en rojo como los macros).
    var overIsGood: Bool = false

    @State private var animatedFraction: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isOver: Bool {
        guard !overIsGood, let goal = macro.goal, goal > 0 else { return false }
        return macro.eaten > goal
    }
    /// Objetivo de fibra alcanzado.
    private var isGoalMet: Bool {
        guard overIsGood, let goal = macro.goal, goal > 0 else { return false }
        return macro.eaten >= goal
    }

    private var fraction: Double {
        guard let goal = macro.goal, goal > 0 else { return 0 }
        return min(1, Double(macro.eaten) / Double(goal))
    }

    var body: some View {
        Card(padding: 12) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Circle().fill(color).frame(width: 8, height: 8)
                    Text(label)
                        .font(.body(12, weight: .medium))
                        .foregroundStyle(Color.appForeground)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    if let goal = macro.goal {
                        Text("\(macro.eaten)")
                            .font(.body(15, weight: .semibold))
                            .foregroundStyle(isOver ? Color.destructive : (isGoalMet ? Color.protein : Color.appForeground))
                        Text(" / \(goal)g")
                            .font(.body(13))
                            .foregroundStyle(Color.mutedForeground)
                    } else {
                        Text("\(macro.eaten)g")
                            .font(.body(15, weight: .semibold))
                            .foregroundStyle(Color.appForeground)
                    }
                }
                .monospacedDigit()

                AppProgressBar(fraction: animatedFraction, color: isOver ? .destructive : color)
            }
        }
        .onAppear {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.7)) {
                animatedFraction = fraction
            }
        }
        .onChange(of: fraction) { _, new in
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.7)) { animatedFraction = new }
        }
    }
}

#Preview {
    var m = TodayMacros()
    m.protein = .init(eaten: 42, goal: 150)
    m.carbs = .init(eaten: 60, goal: 200)
    m.fat = .init(eaten: 55, goal: 50)
    return MacrosSection(macros: m)
        .padding()
        .background(Color.appBackground)
}
