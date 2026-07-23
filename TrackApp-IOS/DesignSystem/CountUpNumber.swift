//
//  CountUpNumber.swift
//  TrackApp-IOS
//
//  Número con animación count-up (0 → valor). Usado en el centro del energy
//  ring (§9.2). Respeta Reduce Motion vía el llamador (que pasa animación nil).
//

import SwiftUI

/// Texto de un entero cuyo valor es `Animatable`: al animar `value`, SwiftUI
/// interpola y re-renderiza los pasos intermedios (efecto count-up).
struct CountUpNumber: View, Animatable {
    var value: Double
    var font: Font
    var color: Color = .appForeground

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        Text(Fmt.int(Int(value.rounded())))
            .font(font)
            .monospacedDigit()
            .foregroundStyle(color)
    }
}
