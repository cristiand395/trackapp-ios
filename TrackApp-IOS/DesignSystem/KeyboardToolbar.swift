//
//  KeyboardToolbar.swift
//  TrackApp-IOS
//
//  Barra "Listo" sobre el teclado para cerrarlo (esencial en teclados numéricos,
//  que no traen tecla de retorno).
//

import SwiftUI
import UIKit

extension View {
    /// Añade un botón de check (círculo rosa, check blanco) en la barra del teclado
    /// para cerrarlo.
    func keyboardDoneToolbar() -> some View {
        toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button {
                    UIApplication.shared.sendAction(
                        #selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                } label: {
                    Image(systemName: "checkmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(Color.brand, in: .circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Cerrar teclado")
            }
        }
    }
}
