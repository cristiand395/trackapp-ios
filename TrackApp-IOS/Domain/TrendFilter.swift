//
//  TrendFilter.swift
//  TrackApp-IOS
//
//  Filtro de tendencia para series ruidosas (peso, %grasa, cintura).
//
//  · slopePerDay: pendiente de Theil–Sen sobre los puntos crudos — la mediana de
//    las pendientes entre cada par de puntos. Sin sesgo de retardo: una EMA corta
//    infraestima la pendiente real (~50% en ventanas de 21 días con semivida 10),
//    lo que empujaba el mantenimiento estimado hacia la ingesta media.
//    Sustituye a una regresión en dos pasadas que recortaba residuos a ±2,5 kg:
//    un solo pesaje 1,5 kg bajo, aislado al principio de la ventana, quedaba
//    dentro del recorte y, por su palanca, cambiaba la tendencia de −0,04 a
//    +0,09 kg/sem (−100 kcal de mantenimiento, 2026-10-24).
//

import Foundation

enum TrendFilter {
    struct Point { var date: Date; var value: Double }

    /// Dos medidas más juntas que esto (p. ej. pesarse dos veces seguidas) no
    /// forman par: su pendiente sería ruido dividido entre casi cero.
    static let minPairGapDays = 0.5

    // MARK: - Pendiente robusta (para mantenimiento/composición)

    /// Pendiente por día de Theil–Sen. Un atípico solo mueve la mediana un
    /// puesto, esté donde esté; hasta ~29 % de puntos atípicos no la arrastran.
    /// nil si no hay ningún par separado al menos `minPairGapDays`.
    static func slopePerDay(_ raw: [Point]) -> Double? {
        let pts = raw.sorted { $0.date < $1.date }
        var slopes: [Double] = []
        slopes.reserveCapacity(pts.count * (pts.count - 1) / 2)
        for i in pts.indices {
            for j in pts.indices where j > i {
                let dx = pts[j].date.timeIntervalSince(pts[i].date) / 86_400
                guard dx >= minPairGapDays else { continue }
                slopes.append((pts[j].value - pts[i].value) / dx)
            }
        }
        guard !slopes.isEmpty else { return nil }
        slopes.sort()
        let mid = slopes.count / 2
        return slopes.count % 2 == 0 ? (slopes[mid - 1] + slopes[mid]) / 2 : slopes[mid]
    }
}
