//
//  LabModels.swift
//  TrackApp-IOS
//
//  Analíticas de sangre: un `LabPanel` por informe. Los valores van serializados
//  (como el plan semanal): el catálogo de marcadores crece sin migrar el almacén.
//

import Foundation
import SwiftData

@Model
final class LabPanel {
    var id: UUID = UUID()
    var date: Date = Date()
    /// "Médico de cabecera", "Endocrino", "Reconocimiento de empresa"…
    var source: String = ""
    var fasting: Bool = true
    /// Fuerza o HIIT en las 72 h previas: GOT, GPT y CK pueden salir infladas.
    var trainedWithin72h: Bool = false
    // Datos del mismo día, si el informe los trae (o se midieron).
    var weightKg: Double?
    var heightCm: Double?
    var waistCm: Double?
    var systolic: Int?
    var diastolic: Int?
    var restingHR: Int?
    var note: String?
    /// [LabResult] en JSON.
    var resultsData: Data = Data()
    /// Informe precargado desde `LabSeed.json`; evita duplicarlo o resucitarlo.
    var seedID: String?
    var createdAt: Date = Date()

    init(date: Date = .now, source: String = "", fasting: Bool = true, trainedWithin72h: Bool = false,
         results: [LabResult] = [], seedID: String? = nil) {
        self.id = UUID()
        self.date = date
        self.source = source
        self.fasting = fasting
        self.trainedWithin72h = trainedWithin72h
        self.resultsData = Self.encode(results)
        self.seedID = seedID
        self.createdAt = .now
    }

    var results: [LabResult] {
        get { (try? JSONDecoder().decode([LabResult].self, from: resultsData)) ?? [] }
        set { resultsData = Self.encode(newValue) }
    }

    func result(_ markerID: String) -> LabResult? { results.first { $0.markerID == markerID } }

    /// Valores marcados (fuera de rango o sobre objetivo), del más serio al menos.
    var flagged: [(marker: LabMarker, result: LabResult, flag: LabFlag)] {
        results.compactMap { r -> (LabMarker, LabResult, LabFlag)? in
            guard let m = LabCatalog.marker(r.markerID) else { return nil }
            let f = m.flag(for: r)
            return f == .normal ? nil : (m, r, f)
        }
        .sorted { $0.2 != $1.2 ? $0.2 > $1.2 : LabCatalog.position($0.0.id) < LabCatalog.position($1.0.id) }
        .map { (marker: $0.0, result: $0.1, flag: $0.2) }
    }

    private static func encode(_ results: [LabResult]) -> Data {
        (try? JSONEncoder().encode(results)) ?? Data()
    }
}

extension LabPanel {
    /// Cintura e IMC de ese día (lo anotado manda; si falta, Salud ±21 días).
    func body(profileHeightCm: Double?, waistSamples: [WaistSample], weighIns: [WeighIn]) -> LabBody {
        LabBodyContext.resolve(
            date: date, panelWaistCm: waistCm, panelWeightKg: weightKg, panelHeightCm: heightCm,
            profileHeightCm: profileHeightCm,
            waistSamples: waistSamples.map { DatedValue(date: $0.date, value: $0.cm) },
            weighIns: weighIns.map { DatedValue(date: $0.date, value: $0.weightKg) })
    }

    func indices(_ body: LabBody) -> [LabIndexValue] {
        LabIndices.compute(results: results, waistCm: body.waistCm, bmi: body.bmi)
    }
}

extension Array where Element == LabPanel {
    /// Marcadores medidos alguna vez, en cualquier informe.
    var measuredMarkerIDs: Set<String> { Set(flatMap { $0.results.map(\.markerID) }) }

    /// Plan de la próxima analítica a partir del informe más reciente.
    func nextDrawPlan() -> [LabPlanItem] {
        guard let latest = self.max(by: { $0.date < $1.date }) else {
            return LabPlan.nextDraw(latest: [], measured: [])
        }
        return LabPlan.nextDraw(latest: latest.results, measured: measuredMarkerIDs)
    }
}
