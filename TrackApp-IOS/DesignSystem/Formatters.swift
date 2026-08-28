//
//  Formatters.swift
//  TrackApp-IOS
//
//  Formato de números y fechas en español (§7.4).
//

import Foundation

enum Fmt {
    static let locale = Locale(identifier: "es_ES")

    /// Dato ausente: em dash.
    static let dash = "—"

    // MARK: Números

    /// Entero con separador de miles ("1.234").
    static func int(_ value: Int?) -> String {
        guard let value else { return dash }
        return value.formatted(.number.grouping(.automatic).locale(locale))
    }

    /// Número con N decimales, coma decimal ("72,5").
    static func decimal(_ value: Double?, places: Int = 1) -> String {
        guard let value else { return dash }
        return value.formatted(
            .number.precision(.fractionLength(places)).locale(locale)
        )
    }

    /// Delta con signo salvo cero ("+250", "−0,3").
    static func signed(_ value: Double?, places: Int = 1) -> String {
        guard let value else { return dash }
        return value.formatted(
            .number.precision(.fractionLength(places)).sign(strategy: .always(includingZero: false)).locale(locale)
        )
    }

    static func signedInt(_ value: Int?) -> String {
        guard let value else { return dash }
        return value.formatted(.number.sign(strategy: .always(includingZero: false)).locale(locale))
    }

    // MARK: Fechas

    /// Fecha larga capitalizada: "Viernes, 4 de julio".
    static func longDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = locale
        f.setLocalizedDateFormatFromTemplate("EEEE d 'de' MMMM")
        f.dateFormat = "EEEE, d 'de' MMMM"
        return f.string(from: date).capitalizedFirst
    }

    /// Fecha corta: "4 jul".
    static func shortDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = locale
        f.dateFormat = "d MMM"
        return f.string(from: date)
    }

    /// Hora "HH:MM".
    static func time(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = locale
        f.dateFormat = "HH:mm"
        return f.string(from: date)
    }

    /// Relativo ("hace 5 minutos", "ayer").
    static func relative(_ date: Date, to now: Date = .now) -> String {
        let f = RelativeDateTimeFormatter()
        f.locale = locale
        f.unitsStyle = .full
        return f.localizedString(for: date, relativeTo: now)
    }

    /// Peso de compra: gramos hasta 1 kg, luego kilos ("850 g", "1,4 kg").
    static func weight(_ grams: Int?) -> String {
        guard let grams else { return dash }
        if grams >= 1000 { return "\(decimal(Double(grams) / 1000, places: grams % 1000 == 0 ? 0 : 1)) kg" }
        return "\(int(grams)) g"
    }

    /// Duración de sueño "{h}h {m}m".
    static func sleep(minutes: Int?) -> String {
        guard let minutes, minutes > 0 else { return dash }
        return "\(minutes / 60)h \(minutes % 60)m"
    }
}

extension String {
    var capitalizedFirst: String {
        guard let first else { return self }
        return first.uppercased() + dropFirst()
    }
}
