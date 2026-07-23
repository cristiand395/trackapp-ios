//
//  WeightTrend.swift
//  TrackApp-IOS
//
//  Tendencia de peso y composición (§6.5) — regresión por mínimos cuadrados, lógica
//  pura. Portada 1:1 de la web.
//

import Foundation

/// Un pesaje: peso siempre; %grasa solo si el mismo pesaje la trae.
struct WeighIn: Equatable {
    var date: Date
    var weightKg: Double
    var bodyFatPct: Double?
}

enum WeightTrendMath {
    static let minPoints = 4
    static let minSpanDays = 18
    static let deadbandKg = 0.5

    /// Pendiente por día (mínimos cuadrados). nil si <2 puntos o sin varianza en x.
    static func slopePerDay(_ points: [(x: Double, y: Double)]) -> Double? {
        let n = Double(points.count)
        guard n >= 2 else { return nil }
        let sumX = points.reduce(0) { $0 + $1.x }
        let sumY = points.reduce(0) { $0 + $1.y }
        let sumXY = points.reduce(0) { $0 + $1.x * $1.y }
        let sumXX = points.reduce(0) { $0 + $1.x * $1.x }
        let denom = n * sumXX - sumX * sumX
        guard abs(denom) > 1e-9 else { return nil }
        return (n * sumXY - sumX * sumY) / denom
    }

    private static func round1(_ x: Double) -> Double { (x * 10).rounded() / 10 }

    /// Calcula la tendencia desde los pesajes (ordenados o no) de los últimos ~30 días.
    static func compute(weighIns raw: [WeighIn]) -> CompositionTrend {
        var trend = CompositionTrend()
        let weighIns = raw.sorted { $0.date < $1.date }
        trend.points = weighIns.count
        guard let first = weighIns.first, let last = weighIns.last, weighIns.count >= 2 else {
            trend.status = .insufficient
            return trend
        }

        let spanDays = last.date.timeIntervalSince(first.date) / 86_400
        trend.spanDays = Int(spanDays.rounded())

        // Serie de peso: pendiente sobre la línea suave (filtra ruido de agua).
        let weightPts = weighIns.map { TrendFilter.Point(date: $0.date, value: $0.weightKg) }

        guard weighIns.count >= minPoints, spanDays >= Double(minSpanDays),
              let wSlope = TrendFilter.slopePerDay(weightPts) else {
            trend.status = .insufficient
            return trend
        }
        let weightChange = wSlope * spanDays
        trend.weightChangeKg = round1(weightChange)

        // Serie de composición (solo pesajes con grasa), también suavizada.
        let fatWeighIns = weighIns.filter { $0.bodyFatPct != nil }
        let fatSpan = (fatWeighIns.last?.date.timeIntervalSince(fatWeighIns.first?.date ?? Date()) ?? 0) / 86_400
        let hasFatTrend = fatWeighIns.count >= minPoints && fatSpan >= Double(minSpanDays)

        var fatChange: Double? = nil
        var leanChange: Double? = nil
        if hasFatTrend {
            let fatMassPts = fatWeighIns.map { TrendFilter.Point(date: $0.date, value: $0.weightKg * ($0.bodyFatPct! / 100)) }
            let leanMassPts = fatWeighIns.map { TrendFilter.Point(date: $0.date, value: $0.weightKg * (1 - $0.bodyFatPct! / 100)) }
            if let fSlope = TrendFilter.slopePerDay(fatMassPts) { fatChange = fSlope * spanDays; trend.fatMassChangeKg = round1(fatChange!) }
            if let lSlope = TrendFilter.slopePerDay(leanMassPts) { leanChange = lSlope * spanDays; trend.leanMassChangeKg = round1(leanChange!) }
        }

        // Estado con deadband ±0.5 kg, prioridad exacta (§6.5).
        let db = deadbandKg
        if !hasFatTrend || fatChange == nil || leanChange == nil {
            trend.status = .noFat
        } else if fatChange! < -db && leanChange! > db {
            trend.status = .recomp
        } else if fatChange! > db {
            trend.status = .fatGain
        } else if leanChange! < -db {
            trend.status = .muscleLoss
        } else if fatChange! < -db {
            trend.status = .fatLoss
        } else if leanChange! > db {
            trend.status = .leanGain
        } else {
            trend.status = .stalled
        }
        return trend
    }
}
