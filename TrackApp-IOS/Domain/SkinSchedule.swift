//
//  SkinSchedule.swift
//  TrackApp-IOS
//
//  Qué toca cada día de la rutina facial, calculado solo con lo que ya se marcó.
//  Sin estado propio: lo que marcas un día mueve lo que toca los siguientes.
//
//  Reglas:
//  - A diario: toca siempre.
//  - Días alternos / por ciclos: descansa el día siguiente a ponerlo.
//  - 2×/semana: descansa 2 días tras ponerlo. Semanal: descansa 6 días.
//  - Por la noche, los activos fuertes (todo lo que no es diario) no se apilan:
//    toca uno por noche. Si ya marcaste uno, el resto descansa. Si no, gana el
//    semanal o 2×/semana que ya toque y, si no hay, el alterno que lleve más
//    tiempo sin ponerse; así el tónico AHA y el Retinoide se turnan solos.
//  - Un semanal o 2×/semana que nunca se ha marcado es opcional: no desplaza a
//    los demás hasta la primera vez que se usa.
//

import Foundation

enum SkinSchedule {
    enum Cadence { case daily, alternate, twiceWeek, weekly, pulse }

    struct Item {
        let key: String
        let cadence: Cadence
        let isMorning: Bool
    }

    enum Status: Equatable {
        case done
        case due
        /// Descansa hoy; `because` = el activo de esta noche que lo desplaza.
        case rest(because: String?)
        /// Periódico que aún no se ha usado nunca: se marca cuando se quiera.
        case optional
    }

    /// `daysAgo[key]`: días que hace que se marcó cada producto, contando desde
    /// el día evaluado (0 = ese mismo día). Sin días futuros.
    static func plan(items: [Item], daysAgo: [String: [Int]]) -> [String: Status] {
        func appliedToday(_ item: Item) -> Bool { daysAgo[item.key]?.contains(0) ?? false }
        /// Días desde la última vez antes del día evaluado; nil = nunca.
        func daysSince(_ item: Item) -> Int? { daysAgo[item.key]?.filter { $0 > 0 }.min() }
        func restDays(_ c: Cadence) -> Int {
            switch c {
            case .daily: 0
            case .alternate, .pulse: 1
            case .twiceWeek: 2
            case .weekly: 6
            }
        }
        func ownRuleDue(_ item: Item) -> Bool {
            guard let since = daysSince(item) else { return true }
            return since > restDays(item.cadence)
        }

        var result: [String: Status] = [:]
        var strong: [Item] = []
        for item in items {
            if appliedToday(item) {
                result[item.key] = .done
            } else if item.cadence != .daily, !item.isMorning {
                strong.append(item)
            } else {
                result[item.key] = ownRuleDue(item) ? .due : .rest(because: nil)
            }
        }

        let doneTonight = items.first { !$0.isMorning && $0.cadence != .daily && appliedToday($0) }
        if let doneTonight {
            for item in strong { result[item.key] = .rest(because: doneTonight.key) }
            return result
        }

        let eligible = strong.filter(ownRuleDue)
        func isPeriodic(_ item: Item) -> Bool { item.cadence == .weekly || item.cadence == .twiceWeek }
        let periodic = eligible.first { isPeriodic($0) && daysSince($0) != nil }
        // `max` se queda con el primero en caso de empate: respeta el orden de la rutina.
        let rotating = eligible.filter { $0.cadence == .alternate || $0.cadence == .pulse }
            .enumerated()
            .max { a, b in
                let sa = daysSince(a.element) ?? .max, sb = daysSince(b.element) ?? .max
                return sa == sb ? a.offset > b.offset : sa < sb
            }?.element
        let chosen = periodic ?? rotating
        for item in strong {
            if item.key == chosen?.key {
                result[item.key] = .due
            } else if isPeriodic(item), daysSince(item) == nil {
                result[item.key] = .optional
            } else {
                result[item.key] = .rest(because: nil)
            }
        }
        return result
    }
}
