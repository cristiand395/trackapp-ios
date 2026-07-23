//
//  CoachFab.swift
//  TrackApp-IOS
//
//  Botón flotante de coach: cada dominio (Hoy=general, Comidas=nutrición,
//  Entreno=entreno, Piel=piel) incrusta su propio coach con este modificador.
//

import SwiftUI

struct CoachFab: ViewModifier {
    let domain: CoachDomain
    @State private var show = false

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottomTrailing) {
                Button { show = true } label: {
                    Image(systemName: "message.fill")
                        .font(.body(20, weight: .semibold))
                        .foregroundStyle(Color.primaryForeground)
                        .frame(width: 54, height: 54)
                        .background(Color.brandPrimary, in: .circle)
                        .shadow(color: .black.opacity(0.25), radius: 8, y: 3)
                }
                .padding(.trailing, 16)
                .padding(.bottom, 16)
                .accessibilityLabel(domain.title)
            }
            .sheet(isPresented: $show) {
                // Sin NavigationStack: envolver el chat en uno rompía el ajuste del
                // teclado del safeAreaInset (la barra de entrada quedaba tapada).
                CoachView(domain: domain, onClose: { show = false })
            }
    }
}

extension View {
    /// Añade el botón flotante del coach del dominio indicado.
    func coachButton(_ domain: CoachDomain) -> some View { modifier(CoachFab(domain: domain)) }
}
