//
//  FitnessPalette.swift
//  TrackAppWatch
//
//  Paleta de la app Entreno y de los anillos de Fitness del Apple Watch:
//  fondo negro, verde Ejercicio para la acción principal, rojo Moverse para el
//  pulso y terminar, cian De pie para el descanso y amarillo para el tiempo.
//  Valores aproximados a ojo; Apple no publica los hex.
//

import SwiftUI

extension Color {
    /// Anillo Moverse.
    static let fitMove = Color(red: 250 / 255, green: 17 / 255, blue: 79 / 255)
    /// Anillo Ejercicio: acción principal.
    static let fitExercise = Color(red: 166 / 255, green: 1, blue: 0)
    /// Anillo De pie: descanso.
    static let fitStand = Color(red: 30 / 255, green: 234 / 255, blue: 239 / 255)
    /// Tiempo transcurrido (amarillo de la app Entreno).
    static let fitTimer = Color(red: 1, green: 230 / 255, blue: 32 / 255)
    static let fitPlatter = Color(white: 0.13)
    static let fitSecondary = Color(white: 0.62)
}

extension Font {
    /// Números grandes redondeados, como en la app Entreno.
    static func metric(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .rounded).monospacedDigit()
    }
}

/// Botón de cápsula: relleno (acción principal, texto negro) o tintado al 20 %.
struct FitButtonStyle: ButtonStyle {
    var tint: Color = .fitExercise
    var filled = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold, design: .rounded))
            .lineLimit(2)
            .minimumScaleFactor(0.7)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 40)
            .foregroundStyle(filled ? Color.black : tint)
            .background(filled ? tint : tint.opacity(0.22), in: .capsule)
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// Botón redondo de los controles (Terminar, Pausa…), como en la app Entreno.
struct FitCircleButton: View {
    let icon: String
    let label: String
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(tint)
                    .frame(width: 60, height: 60)
                    .background(tint.opacity(0.22), in: .circle)
                Text(label).font(.system(size: 12, weight: .medium)).foregroundStyle(.white)
            }
        }
        .buttonStyle(.plain)
    }
}
