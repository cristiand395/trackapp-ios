//
//  Theme.swift
//  TrackApp-IOS
//
//  Design system: paleta (§7.1), tipografía (§7.2) y formas/radios (§7.3).
//

import SwiftUI

// MARK: - Color helpers

extension Color {
    /// Crea un color desde un entero hexadecimal (0xRRGGBB) con alpha opcional.
    init(hex: UInt, alpha: Double = 1) {
        let r = Double((hex >> 16) & 0xFF) / 255
        let g = Double((hex >> 8) & 0xFF) / 255
        let b = Double(hex & 0xFF) / 255
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }

    /// Color dinámico que resuelve según el modo claro/oscuro del sistema.
    static func dynamic(light: Color, dark: Color) -> Color {
        Color(uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark ? UIColor(dark) : UIColor(light)
        })
    }
}

// MARK: - Paleta semántica (§7.1)

extension Color {
    // Fondos neutros estilo Apple Health (negro neutro + gris de cards en oscuro).
    static let appBackground = dynamic(light: Color(hex: 0xf2f2f7), dark: Color(hex: 0x0b0b0d))
    static let appForeground = dynamic(light: Color(hex: 0x0e1116), dark: Color(hex: 0xf5f5f7))
    static let card = dynamic(light: Color(hex: 0xffffff), dark: Color(hex: 0x1c1c1e))

    static let primaryForeground = Color(hex: 0xffffff)
    // Identidad Apple Health: rosa/rojo del corazón (systemPink oficial de iOS).
    static let brand = dynamic(light: Color(hex: 0xff2d55), dark: Color(hex: 0xff375f))
    /// Texto de acento: tono más profundo y legible en claro; brillante en oscuro.
    static let brandText = dynamic(light: Color(hex: 0xd70040), dark: Color(hex: 0xff6482))

    static let muted = dynamic(light: Color(hex: 0xe9e9ee), dark: Color(hex: 0x2c2c2e))
    static let mutedForeground = dynamic(light: Color(hex: 0x6c6c70), dark: Color(hex: 0x98989f))
    static let accentTinted = dynamic(light: Color(hex: 0xffedf1), dark: Color(hex: 0x2c1219))
    static let destructive = dynamic(light: Color(hex: 0xe5484d), dark: Color(hex: 0xff5c60))
    static let hairline = dynamic(light: Color(hex: 0xe4e8ef), dark: Color(white: 1, opacity: 0.086))

    // Paleta de datos (solo en datos y gráficas, nunca en chrome).
    static let kcal = dynamic(light: Color(hex: 0xff6a2b), dark: Color(hex: 0xff7a3d))
    static let protein = dynamic(light: Color(hex: 0x6d5df6), dark: Color(hex: 0x8b7cff))
    static let carbs = dynamic(light: Color(hex: 0xf5a524), dark: Color(hex: 0xffbe3d))
    static let fat = dynamic(light: Color(hex: 0xff4d8d), dark: Color(hex: 0xff6aa0))

    // Fases del sueño (hipnograma, anillo de puntuación y listas de la pestaña Sueño).
    static let sleepAwake = dynamic(light: Color(hex: 0xff6a55), dark: Color(hex: 0xff7a66))
    static let sleepREM = dynamic(light: Color(hex: 0x36b9e8), dark: Color(hex: 0x5ad1f5))
    static let sleepCore = dynamic(light: Color(hex: 0x3478f6), dark: Color(hex: 0x4a8bff))
    static let sleepDeep = dynamic(light: Color(hex: 0x4b3fc4), dark: Color(hex: 0x7468ff))
}

// MARK: - Tipografía (§7.2)

extension Font {
    /// Fuente "display" para títulos y números grandes.
    /// [NOTA] El SPEC pide Space Grotesk / Manrope (OFL). Hasta empaquetar las fuentes
    /// usamos `.rounded` del sistema como sustituto; cambiar aquí cuando estén disponibles.
    static func display(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }

    static func body(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }
}

// MARK: - Radios y métricas (§7.3)

enum Radius {
    static let base: CGFloat = 17.6
    static let card: CGFloat = 24
}

enum Metrics {
    /// Ancho máximo del contenido de una columna (§9).
    static let contentMaxWidth: CGFloat = 400
    static let hPadding: CGFloat = 20
    static let sectionSpacing: CGFloat = 20
    static let minHitTarget: CGFloat = 44
}
