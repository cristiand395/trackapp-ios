//
//  BuildExpiry.swift
//  TrackApp-IOS
//
//  Cuánto le queda de vida a esta build. Firmada con un Apple ID gratuito, el
//  perfil caduca a los 7 días y la app deja de abrirse sin avisar: saberlo desde
//  dentro evita descubrirlo justo cuando vas a registrar una comida.
//
//  La fecha sale del perfil embebido en el propio bundle, así que es la real de
//  esta copia instalada, no una cuenta atrás calculada aparte.
//

import Foundation

enum BuildExpiry {
    /// Fecha de caducidad de la firma. nil si no hay perfil embebido (simulador,
    /// o una build que no se firmó con uno).
    static let expirationDate: Date? = {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url) else { return nil }
        // El .mobileprovision es un contenedor CMS firmado, pero el plist va en
        // claro dentro: se recorta entre sus marcas y se parsea.
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8)) else { return nil }
        let plistData = data[start.lowerBound..<end.upperBound]
        let parsed = try? PropertyListSerialization.propertyList(from: plistData, format: nil)
        return (parsed as? [String: Any])?["ExpirationDate"] as? Date
    }()

    /// Días naturales que faltan (0 = caduca hoy, negativo = ya caducó).
    static func daysLeft(now: Date = Date()) -> Int? {
        guard let expirationDate else { return nil }
        var cal = Calendar.current
        cal.timeZone = .current
        return cal.dateComponents([.day],
                                  from: cal.startOfDay(for: now),
                                  to: cal.startOfDay(for: expirationDate)).day
    }

    /// A partir de aquí conviene reinstalar ya.
    static let warningThresholdDays = 2
}
