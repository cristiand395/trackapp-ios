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

    /// Gramos sin ",0" si son enteros ("28", "1,2").
    static func grams(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)).locale(locale))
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

    /// Un DateFormatter por formato, creado una vez: crearlo en cada llamada
    /// costaba más que el propio render de la fila que lo pedía.
    static func dateFormatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = locale
        f.dateFormat = format
        return f
    }
    private static let longDateFormatter = dateFormatter("EEEE, d 'de' MMMM")
    private static let shortDateFormatter = dateFormatter("d MMM")
    private static let timeFormatter = dateFormatter("HH:mm")
    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.locale = locale
        f.unitsStyle = .full
        return f
    }()

    /// Fecha larga capitalizada: "Viernes, 4 de julio".
    static func longDate(_ date: Date) -> String {
        longDateFormatter.string(from: date).capitalizedFirst
    }

    /// Fecha corta: "4 jul".
    static func shortDate(_ date: Date) -> String { shortDateFormatter.string(from: date) }

    /// Hora "HH:MM".
    static func time(_ date: Date) -> String { timeFormatter.string(from: date) }

    /// Relativo ("hace 5 minutos", "ayer").
    static func relative(_ date: Date, to now: Date = .now) -> String {
        relativeFormatter.localizedString(for: date, relativeTo: now)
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
