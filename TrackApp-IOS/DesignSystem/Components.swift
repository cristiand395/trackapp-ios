//
//  Components.swift
//  TrackApp-IOS
//
//  Componentes compartidos del sistema de diseño (§7.3).
//

import SwiftUI

// MARK: - Card

/// Tarjeta base: fondo `Card` + hairline `Border`, sin sombra (§7.3).
struct Card<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.card, in: .rect(cornerRadius: Radius.card))
    }
}

// MARK: - Section header

/// Título de sección: 12pt semibold UPPERCASE tracking amplio muted (§9).
struct SectionHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing

    init(_ title: String, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.title = title
        self.trailing = trailing()
    }

    var body: some View {
        HStack {
            Text(title.uppercased())
                .font(.body(12, weight: .semibold))
                .tracking(1.2)
                .foregroundStyle(Color.mutedForeground)
            Spacer(minLength: 8)
            trailing
        }
    }
}

// MARK: - Pill / chip

/// Cápsula con fondo del color al ~12% y texto del mismo color (patrón de identidad §7.1).
struct Pill: View {
    let text: String
    var systemImage: String? = nil
    var color: Color = .brand
    var backgroundOpacity: Double = 0.12
    var font: Font = .body(12, weight: .semibold)

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage {
                Image(systemName: systemImage)
            }
            Text(text)
        }
        .font(font)
        .foregroundStyle(color)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(color.opacity(backgroundOpacity), in: .capsule)
    }
}

// MARK: - Progress bar (macros §9.5)

struct AppProgressBar: View {
    /// 0...1 (se clampa)
    let fraction: Double
    var color: Color = .brand
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.muted)
                Capsule()
                    .fill(color)
                    .frame(width: max(0, min(1, fraction)) * geo.size.width)
            }
        }
        .frame(height: height)
    }
}

// MARK: - Dashed empty box (§9.7)

struct DashedEmptyBox<Content: View>: View {
    var action: (() -> Void)? = nil
    @ViewBuilder var content: Content

    var body: some View {
        Button {
            action?()
        } label: {
            content
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
                .background(
                    RoundedRectangle(cornerRadius: Radius.base)
                        .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [6, 4]))
                        .foregroundStyle(Color.hairline)
                )
        }
        .buttonStyle(.plain)
        .disabled(action == nil)
    }
}

// MARK: - Button styles (§7.3)

/// Botón primario: cápsula verde, texto sobre primary, hit target ≥ 44pt.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body(16, weight: .semibold))
            .foregroundStyle(Color.primaryForeground)
            .frame(maxWidth: .infinity, minHeight: Metrics.minHitTarget)
            .background(Color.brand.opacity(isEnabled ? 1 : 0.4), in: .capsule)
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}

/// Botón secundario: cápsula con fondo muted + texto foreground.
struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body(16, weight: .medium))
            .foregroundStyle(Color.appForeground)
            .frame(maxWidth: .infinity, minHeight: Metrics.minHitTarget)
            .background(Color.muted, in: .capsule)
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}

/// Chip seleccionable (presets de gramos, etc.).
struct ChipButtonStyle: ButtonStyle {
    var selected: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body(13, weight: .medium))
            .foregroundStyle(selected ? Color.brandText : Color.appForeground)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(selected ? Color.brand.opacity(0.12) : Color.muted, in: .capsule)
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}

// MARK: - Appearance button (§9.1 / §12.7)

/// Botón circular sol/luna que alterna claro/oscuro (paridad web).
struct AppearanceButton: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button {
            settings.appearance = scheme == .dark ? .light : .dark
        } label: {
            Image(systemName: scheme == .dark ? "moon.fill" : "sun.max.fill")
                .font(.body(16, weight: .medium))
                .foregroundStyle(Color.appForeground)
                .frame(width: 40, height: 40)
                .background(Color.muted, in: .circle)
        }
        .accessibilityLabel("Cambiar apariencia")
    }
}
