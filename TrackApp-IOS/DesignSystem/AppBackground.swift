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
            LinearGradient(colors: [warm, mid, cool], startPoint: .leading, endPoint: .trailing)
                .frame(height: 400)
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .black, location: 0),
                            .init(color: .black.opacity(0.4), location: 0.45),
                            .init(color: .clear, location: 1)
                        ],
                        startPoint: .top, endPoint: .bottom
                    )
                )
        }
    }

    private var warm: Color {
        .dynamic(light: Color(hex: 0xffb08a, alpha: 0.7), dark: Color(hex: 0xff6a3d, alpha: 0.55))
    }
    private var mid: Color {
        .dynamic(light: Color(hex: 0xd9a5f5, alpha: 0.7), dark: Color(hex: 0xb14bf4, alpha: 0.5))
    }
    private var cool: Color {
        .dynamic(light: Color(hex: 0xa9e0ee, alpha: 0.7), dark: Color(hex: 0x2fb8d9, alpha: 0.5))
    }
}

extension View {
    /// Fondo de pantalla con el degradado superior estilo Apple Health.
    func screenBackground() -> some View {
        background(AppGradientBackground().ignoresSafeArea())
    }
}
