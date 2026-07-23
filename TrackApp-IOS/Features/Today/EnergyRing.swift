//
//  EnergyRing.swift
//  TrackApp-IOS
//
//  Anillo de energía del día (§9.2). Componente nativo propio (no existe uno de
//  sistema): Circle().trim + AngularGradient. Arco animado 0→pct en 1,2 s y
//  número central con count-up en 1,1 s, solo en la primera aparición y
//  respetando Reduce Motion.
//

import SwiftUI

struct EnergyRing: View {
    let eatenKcal: Int
    let goalKcal: Int?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var animatedTrim: CGFloat = 0
    @State private var animatedValue: Double = 0
    @State private var hasAnimated = false

    private let diameter: CGFloat = 128
    private let lineWidth: CGFloat = 12

    /// Fracción real de progreso (clamp 0…1 para el arco).
    private var pct: CGFloat {
        guard let goal = goalKcal, goal > 0 else { return 0 }
        return min(1, CGFloat(eatenKcal) / CGFloat(goal))
    }

    private var isOver: Bool {
        guard let goal = goalKcal, goal > 0 else { return false }
        return eatenKcal > goal
    }

    private var arcColors: [Color] {
        isOver ? [.kcal, .destructive] : [.kcal, .brand]
    }

    var body: some View {
        ZStack {
            // Track completo
            Circle()
                .stroke(Color.muted, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))

            // Arco de progreso
            Circle()
                .trim(from: 0, to: animatedTrim)
                .stroke(
                    AngularGradient(
                        gradient: Gradient(colors: arcColors),
                        center: .center,
                        startAngle: .degrees(0),
                        endAngle: .degrees(360)
                    ),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))

            // Centro: kcal comidas + subtítulo
            VStack(spacing: 2) {
                CountUpNumber(value: animatedValue, font: .display(30), color: .appForeground)
                Text(goalKcal.map { "de \(Fmt.int($0)) kcal" } ?? "kcal hoy")
                    .font(.body(11))
                    .foregroundStyle(Color.mutedForeground)
            }
        }
        .frame(width: diameter, height: diameter)
        .onAppear { animateIfNeeded() }
        .onChange(of: eatenKcal) { _, _ in syncValue() }
        .onChange(of: goalKcal) { _, _ in syncValue() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Energía del día")
        .accessibilityValue(goalKcal.map { "\(eatenKcal) de \($0) kilocalorías" } ?? "\(eatenKcal) kilocalorías")
    }

    private func animateIfNeeded() {
        guard !hasAnimated else { return }
        hasAnimated = true

        if reduceMotion {
            animatedTrim = pct
            animatedValue = Double(eatenKcal)
        } else {
            withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 1.2)) {
                animatedTrim = pct
            }
            withAnimation(.easeOut(duration: 1.1)) {
                animatedValue = Double(eatenKcal)
            }
        }
    }

    /// Si los datos cambian tras la animación inicial, seguir el valor sin re-animar desde 0.
    private func syncValue() {
        guard hasAnimated else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.4)) {
            animatedTrim = pct
            animatedValue = Double(eatenKcal)
        }
    }
}

#Preview {
    HStack(spacing: 24) {
        EnergyRing(eatenKcal: 419, goalKcal: 1903)
        EnergyRing(eatenKcal: 2200, goalKcal: 1903)
        EnergyRing(eatenKcal: 419, goalKcal: nil)
    }
    .padding()
    .background(Color.appBackground)
}
