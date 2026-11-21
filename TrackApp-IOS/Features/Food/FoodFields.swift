//
//  FoodFields.swift
//  TrackApp-IOS
//
//  Campos numéricos etiquetados para los grids de edición de comida (§10.3/§10.5).
//
//  Comprometen el valor EN CADA PULSACIÓN (no al perder el foco): con
//  TextField(value:format:) el binding solo se actualizaba al terminar la edición,
//  así que "Guardar" con el teclado abierto persistía el valor anterior.
//

import SwiftUI

/// Campo numérico entero con etiqueta arriba (kcal, gramos).
struct LabeledIntField: View {
    /// nil: sin etiqueta, para usarlo en línea con un rótulo propio.
    var label: String? = nil
    @Binding var value: Int

    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let label {
                Text(label)
                    .font(.body(10, weight: .medium))
                    .foregroundStyle(Color.mutedForeground)
            }
            TextField("0", text: $text)
                .keyboardType(.numberPad)
                .focused($focused)
                .font(.body(15, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(Color.appForeground)
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
                .background(Color.muted, in: .rect(cornerRadius: 10))
                .onAppear { text = String(value) }
                .onChange(of: text) { _, new in
                    let filtered = String(new.filter(\.isNumber).prefix(6))
                    if filtered != new { text = filtered }
                    // Solo escribir si de verdad cambió: la sincronización programática
                    // del texto NO debe disparar el setter (rompería el reescalado
                    // proporcional al borrar su base de referencia).
                    let parsed = Int(filtered) ?? 0
                    if parsed != value { value = parsed }
                }
                // Cambios externos (reescalado por ración/gramos) mientras no se edita.
                .onChange(of: value) { _, new in
                    if !focused, String(new) != text { text = String(new) }
                }
        }
    }
}

/// Campo numérico decimal (macros, 1 decimal) con etiqueta arriba.
struct LabeledDecimalField: View {
    /// nil: sin etiqueta, para usarlo en línea con un rótulo propio.
    var label: String? = nil
    @Binding var value: Double

    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let label {
                Text(label)
                    .font(.body(10, weight: .medium))
                    .foregroundStyle(Color.mutedForeground)
            }
            TextField("0", text: $text)
                .keyboardType(.decimalPad)
                .focused($focused)
                .font(.body(15, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(Color.appForeground)
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
                .background(Color.muted, in: .rect(cornerRadius: 10))
                .onAppear { text = Self.format(value) }
                .onChange(of: text) { _, new in
                    let filtered = Self.sanitize(new)
                    if filtered != new { text = filtered }
                    // Solo escribir si de verdad cambió (ver LabeledIntField).
                    let parsed = Double(filtered.replacingOccurrences(of: ",", with: ".")) ?? 0
                    if abs(parsed - value) > 0.0001 { value = parsed }
                }
                .onChange(of: value) { _, new in
                    let current = Double(text.replacingOccurrences(of: ",", with: ".")) ?? 0
                    if !focused, abs(new - current) > 0.001 { text = Self.format(new) }
                }
        }
    }

    /// Dígitos + un único separador decimal (coma o punto), máx. 7 caracteres.
    private static func sanitize(_ s: String) -> String {
        var seenSeparator = false
        let filtered = s.filter { c in
            if c.isNumber { return true }
            if (c == "." || c == ",") && !seenSeparator { seenSeparator = true; return true }
            return false
        }
        return String(filtered.prefix(7))
    }

    private static func format(_ v: Double) -> String {
        v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v)
    }
}

/// Foto del producto de tienda; hueco neutro si no hay URL o no carga.
struct ProductThumb: View {
    var url: String
    var size: CGFloat = 40

    var body: some View {
        AsyncImage(url: URL(string: url)) { image in
            image.resizable().scaledToFit()
        } placeholder: {
            Image(systemName: "basket").foregroundStyle(Color.mutedForeground)
        }
        .frame(width: size, height: size)
        .background(Color.white, in: .rect(cornerRadius: 8))
        .clipShape(.rect(cornerRadius: 8))
    }
}
