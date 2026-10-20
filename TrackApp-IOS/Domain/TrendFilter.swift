//
//  TrendFilter.swift
//  TrackApp-IOS
//
//  Filtro de tendencia para series ruidosas (peso, %grasa, cintura).
//
//  · slopePerDay: regresión robusta en DOS pasADAS sobre los puntos crudos —
//    ajusta una recta, recorta los residuos atípicos (días de agua/glucógeno)
//    respecto a ESA recta y reajusta. Sin sesgo de retardo: una EMA corta
//    infraestima la pendiente real (~50% en ventanas de 21 días con semivida 10),
//    lo que empujaba el mantenimiento estimado hacia la ingesta media.
//

import Foundation

enum TrendFilter {
    struct Point { var date: Date; var value: Double }

    // MARK: - Pendiente robusta (para mantenimiento/composición)

    /// Pendiente por día vía mínimos cuadrados en dos pasadas: la 2ª recorta cada
    /// punto a la recta de la 1ª ± maxJump, neutralizando atípicos sin retardo.
    static func slopePerDay(_ raw: [Point], maxJump: Double = 2.5) -> Double? {
        let pts = raw.sorted { $0.date < $1.date }
        guard pts.count >= 2, let base = pts.first?.date else { return nil }
        let xy = pts.map { (x: $0.date.timeIntervalSince(base) / 86_400, y: $0.value) }
        guard let first = fitLine(xy) else { return nil }
        let clamped = xy.map { p -> (x: Double, y: Double) in
            let pred = first.intercept + first.slope * p.x
            return (x: p.x, y: min(pred + maxJump, max(pred - maxJump, p.y)))
        }
        return fitLine(clamped)?.slope
    }

    /// Recta de mínimos cuadrados. nil si <2 puntos o sin varianza en x.
    private static func fitLine(_ pts: [(x: Double, y: Double)]) -> (slope: Double, intercept: Double)? {
        let n = Double(pts.count)
        guard n >= 2 else { return nil }
        let sumX = pts.reduce(0) { $0 + $1.x }
        let sumY = pts.reduce(0) { $0 + $1.y }
        let sumXY = pts.reduce(0) { $0 + $1.x * $1.y }
        let sumXX = pts.reduce(0) { $0 + $1.x * $1.x }
        let denom = n * sumXX - sumX * sumX
        guard abs(denom) > 1e-9 else { return nil }
        let slope = (n * sumXY - sumX * sumY) / denom
        return (slope, (sumY - slope * sumX) / n)
    }
}
