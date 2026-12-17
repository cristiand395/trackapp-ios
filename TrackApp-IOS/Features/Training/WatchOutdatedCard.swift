//
//  WatchOutdatedCard.swift
//  TrackApp-IOS
//
//  Aviso en Entreno cuando TrackApp del reloj no es la versión que lleva la app
//  del iPhone (WatchLink compara los números de build). Pasa cuando el reloj
//  estaba dormido o lejos al reinstalar: el iPhone se actualiza y el reloj no.
//

import SwiftUI

struct WatchOutdatedCard: View {
    var body: some View {
        if WatchLink.shared.watchOutdated {
            VStack(alignment: .leading, spacing: 10) {
                Label("El reloj no está al día", systemImage: "applewatch.slash")
                    .font(.body(16, weight: .semibold)).foregroundStyle(Color.appForeground)
                Text("TrackApp del reloj tiene otra versión que la del iPhone. Reinstálala con el reloj desbloqueado y cerca del Mac; el aviso se va al abrirla en el reloj.")
                    .font(.body(14)).foregroundStyle(Color.mutedForeground)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.carbs.opacity(0.10), in: .rect(cornerRadius: Radius.card))
            .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Color.carbs.opacity(0.35)))
        }
    }
}
