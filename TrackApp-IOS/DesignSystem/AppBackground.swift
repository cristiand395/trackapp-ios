//
//  AppBackground.swift
//  TrackApp-IOS
//
//  Fondo de las pantallas principales: color base + degradado superior (violeta→rosa)
//  que se difumina hacia el fondo, al estilo de la app Salud de Apple.
//

import SwiftUI

struct AppGradientBackground: View {
    var body: some View {
        ZStack(alignment: .top) {
            Color.appBackground
            // Barba de color horizontal (cálido → púrpura → frío) difuminada hacia abajo.
            // El difuminado es el color de fondo pintado encima con alfa creciente:
            // da los mismos píxeles que una máscara, sin su pasada fuera de pantalla
            // en cada fotograma de scroll.
            LinearGradient(colors: [Self.warm, Self.mid, Self.cool], startPoint: .leading, endPoint: .trailing)
                .overlay(
                    LinearGradient(
                        stops: [
                            .init(color: Color.appBackground.opacity(0), location: 0),
                            .init(color: Color.appBackground.opacity(0.6), location: 0.45),
                            .init(color: Color.appBackground, location: 1)
                        ],
                        startPoint: .top, endPoint: .bottom
                    )
                )
                .frame(height: 400)
        }
    }

    private static let warm = Color.dynamic(light: Color(hex: 0xffb08a, alpha: 0.7), dark: Color(hex: 0xff6a3d, alpha: 0.55))
    private static let mid = Color.dynamic(light: Color(hex: 0xd9a5f5, alpha: 0.7), dark: Color(hex: 0xb14bf4, alpha: 0.5))
    private static let cool = Color.dynamic(light: Color(hex: 0xa9e0ee, alpha: 0.7), dark: Color(hex: 0x2fb8d9, alpha: 0.5))
}

extension View {
    /// Fondo de pantalla con el degradado superior estilo Apple Health.
    func screenBackground() -> some View {
        background(AppGradientBackground().ignoresSafeArea())
    }

    /// Hoja que se abre a media altura. El fondo va en la presentación: desde iOS 27.2
    /// la hoja tiene márgenes laterales y el fondo del contenido no llega a los bordes.
    func halfSheet(_ detents: Set<PresentationDetent> = [.medium, .large]) -> some View {
        presentationDetents(detents).presentationBackground(Color.appBackground)
    }
}
