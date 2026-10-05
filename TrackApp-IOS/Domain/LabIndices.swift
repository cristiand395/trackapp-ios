//
//  LabIndices.swift
//  TrackApp-IOS
//
//  Índices derivados de la analítica para un perfil "skinny-fat": cuánto
//  responde el cuerpo a la insulina (TyG, TG/HDL, HOMA-IR), cómo funciona la
//  grasa visceral (VAI) y si hay hígado graso (FLI). Fórmulas publicadas y
//  cortes conservadores; unidades de laboratorio español (mg/dL, U/L).
//

import Foundation

nonisolated enum LabZone: Int, Comparable {
    case healthy, caution, high
    static func < (a: LabZone, b: LabZone) -> Bool { a.rawValue < b.rawValue }
}

enum LabIndexKind: String, CaseIterable, Identifiable {
    case tyg, tgHdl, vai, homaIR, fli

    var id: String { rawValue }

    var name: String {
        switch self {
        case .tyg: "Índice TyG"
        case .tgHdl: "Triglicéridos / HDL"
        case .vai: "VAI (grasa visceral)"
        case .homaIR: "HOMA-IR"
        case .fli: "FLI (hígado graso)"
        }
    }

    var shortName: String {
        switch self {
        case .tyg: "TyG"
        case .tgHdl: "TG/HDL"
        case .vai: "VAI"
        case .homaIR: "HOMA-IR"
        case .fli: "FLI"
        }
    }

    /// Qué mide y dónde están los cortes, en una línea.
    var explanation: String {
        switch self {
        case .tyg: "Resistencia a la insulina con triglicéridos y glucosa. Los cortes publicados rondan 8,5."
        case .tgHdl: "Señal indirecta de resistencia a la insulina. Preocupa desde 3."
        case .vai: "Función de la grasa visceral (cintura, IMC, TG y HDL). 1 = persona sana de referencia; disfunción desde 2,23 (30-42 años)."
        case .homaIR: "Resistencia a la insulina con glucosa e insulina. Corte en población española: 3,8."
        case .fli: "Probabilidad de hígado graso (TG, IMC, GGT y cintura). Menos de 30 lo descarta; 60 o más lo hace probable."
        }
    }

    var places: Int { self == .fli ? 0 : 2 }
}

struct LabIndexValue: Identifiable, Hashable {
    let kind: LabIndexKind
    let value: Double
    let zone: LabZone

    var id: String { kind.rawValue }
    var valueText: String { LabFormat.number(value, places: kind.places) }

    var reading: String {
        switch (kind, zone) {
        case (.tyg, .healthy), (.tgHdl, .healthy), (.homaIR, .healthy): "sensible a la insulina"
        case (.tyg, .caution), (.tgHdl, .caution), (.homaIR, .caution): "zona gris"
        case (.tyg, .high), (.tgHdl, .high), (.homaIR, .high): "resistencia probable"
        case (.vai, .healthy): "grasa visceral funcional"
        case (.vai, .caution): "vigilar"
        case (.vai, .high): "disfunción adiposa"
        case (.fli, .healthy): "descarta hígado graso"
        case (.fli, .caution): "indeterminado"
        case (.fli, .high): "hígado graso probable"
        }
    }
}

enum LabIndices {
    /// TyG = ln(TG × glucosa / 2), ambos en mg/dL.
    static func tyg(tgMgdl: Double, glucoseMgdl: Double) -> Double? {
        guard tgMgdl > 0, glucoseMgdl > 0 else { return nil }
        return log(tgMgdl * glucoseMgdl / 2)
    }

    /// Cociente en mg/dL (McLaughlin 2003: ≥ 3 identifica resistencia).
    static func tgHdl(tgMgdl: Double, hdlMgdl: Double) -> Double? {
        guard tgMgdl > 0, hdlMgdl > 0 else { return nil }
        return tgMgdl / hdlMgdl
    }

    /// VAI en hombres (Amato 2010): (cintura / (39,68 + 1,88 × IMC)) × (TG / 1,03) × (1,31 / HDL),
    /// con TG y HDL en mmol/L.
    static func vaiMale(waistCm: Double, bmi: Double, tgMgdl: Double, hdlMgdl: Double) -> Double? {
        guard waistCm > 0, bmi > 0, tgMgdl > 0, hdlMgdl > 0 else { return nil }
        let tg = tgMgdl / 88.57
        let hdl = hdlMgdl / 38.67
        return (waistCm / (39.68 + 1.88 * bmi)) * (tg / 1.03) * (1.31 / hdl)
    }

    /// HOMA-IR = glucosa (mg/dL) × insulina (µUI/mL) / 405.
    static func homaIR(glucoseMgdl: Double, insulin: Double) -> Double? {
        guard glucoseMgdl > 0, insulin > 0 else { return nil }
        return glucoseMgdl * insulin / 405
    }

    /// Fatty Liver Index (Bedogni 2006), 0-100.
    static func fli(tgMgdl: Double, bmi: Double, ggt: Double, waistCm: Double) -> Double? {
        guard tgMgdl > 0, bmi > 0, ggt > 0, waistCm > 0 else { return nil }
        let y = 0.953 * log(tgMgdl) + 0.139 * bmi + 0.718 * log(ggt) + 0.053 * waistCm - 15.745
        return exp(y) / (1 + exp(y)) * 100
    }

    static func zone(_ kind: LabIndexKind, _ value: Double) -> LabZone {
        let (caution, high): (Double, Double) = switch kind {
        case .tyg: (8.5, 8.8)
        case .tgHdl: (2, 3)
        case .vai: (1.5, 2.23)
        case .homaIR: (2.5, 3.8)
        case .fli: (30, 60)
        }
        if value >= high { return .high }
        if value >= caution { return .caution }
        return .healthy
    }

    /// Todos los índices que se pueden calcular con lo disponible.
    static func compute(results: [LabResult], waistCm: Double?, bmi: Double?) -> [LabIndexValue] {
        func v(_ id: String) -> Double? { results.first { $0.markerID == id }?.value }
        let tg = v("tg"), hdl = v("hdl"), glucose = v("glucose")
        var raw: [(LabIndexKind, Double?)] = []
        if let tg, let glucose { raw.append((.tyg, tyg(tgMgdl: tg, glucoseMgdl: glucose))) }
        if let tg, let hdl { raw.append((.tgHdl, tgHdl(tgMgdl: tg, hdlMgdl: hdl))) }
        if let tg, let hdl, let waistCm, let bmi {
            raw.append((.vai, vaiMale(waistCm: waistCm, bmi: bmi, tgMgdl: tg, hdlMgdl: hdl)))
        }
        if let glucose, let insulin = v("insulin") {
            raw.append((.homaIR, homaIR(glucoseMgdl: glucose, insulin: insulin)))
        }
        if let tg, let ggt = v("ggt"), let waistCm, let bmi {
            raw.append((.fli, fli(tgMgdl: tg, bmi: bmi, ggt: ggt, waistCm: waistCm)))
        }
        return raw.compactMap { kind, value in
            value.map { LabIndexValue(kind: kind, value: $0, zone: zone(kind, $0)) }
        }
    }

    /// Por qué no sale un índice que sí podría salir con un dato más.
    static func missingInputs(results: [LabResult], waistCm: Double?, bmi: Double?) -> [String] {
        let has = Set(results.map(\.markerID))
        var out: [String] = []
        if has.contains("tg"), has.contains("hdl") || has.contains("ggt") {
            if waistCm == nil { out.append("VAI y FLI necesitan la cintura de esos días.") }
            else if bmi == nil { out.append("VAI y FLI necesitan peso y altura para el IMC.") }
        }
        if has.contains("glucose"), !has.contains("insulin") {
            out.append("HOMA-IR necesita la insulina en ayunas.")
        }
        return out
    }
}

// MARK: - Cuerpo el día de la analítica

struct DatedValue: Equatable {
    let date: Date
    let value: Double
}

struct LabBody: Equatable {
    var waistCm: Double?
    /// Fecha de la medición de Salud usada (nil si la cintura vino del propio informe).
    var waistDate: Date?
    var bmi: Double?
}

enum LabBodyContext {
    static let maxDays: Double = 21

    /// Cintura e IMC del día de la analítica. Manda lo anotado en el informe; si
    /// falta, la medición de Salud más cercana dentro de ±21 días.
    static func resolve(date: Date, panelWaistCm: Double?, panelWeightKg: Double?, panelHeightCm: Double?,
                        profileHeightCm: Double?, waistSamples: [DatedValue], weighIns: [DatedValue]) -> LabBody {
        var body = LabBody()
        if let w = panelWaistCm, w > 0 {
            body.waistCm = w
        } else if let near = nearest(to: date, in: waistSamples) {
            body.waistCm = near.value
            body.waistDate = near.date
        }
        let height = panelHeightCm ?? profileHeightCm
        let weight = panelWeightKg ?? nearest(to: date, in: weighIns)?.value
        if let h = height, h > 0, let w = weight, w > 0 {
            body.bmi = w / ((h / 100) * (h / 100))
        }
        return body
    }

    static func nearest(to date: Date, in values: [DatedValue]) -> DatedValue? {
        values
            .filter { abs($0.date.timeIntervalSince(date)) <= maxDays * 86_400 }
            .min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
    }
}

// MARK: - Resumen para el Coach

enum LabSummary {
    /// Bloque compacto con la última analítica, para el prompt del Coach.
    static func coachText(date: Date, source: String, fasting: Bool, trainedWithin72h: Bool,
                          note: String?, results: [LabResult], indices: [LabIndexValue],
                          plan: [LabPlanItem]) -> String {
        let formatter = DateFormatter()
        formatter.locale = Fmt.locale
        formatter.dateFormat = "d MMM yyyy"
        var context = [formatter.string(from: date)]
        if !source.isEmpty { context.append(source) }
        context.append(fasting ? "en ayunas" : "sin ayuno")
        if trainedWithin72h { context.append("entrenó en las 72 h previas (GOT, GPT y CK pueden salir infladas)") }

        let sorted = results.sorted { LabCatalog.position($0.markerID) < LabCatalog.position($1.markerID) }
        let values = sorted.compactMap { result -> String? in
            guard let marker = LabCatalog.marker(result.markerID) else { return nil }
            var text = "\(marker.shortName) \(marker.valueText(result.value)) \(marker.unit)"
            let flag = marker.flag(for: result)
            if flag != .normal { text += " [\(flag.label)]" }
            return text
        }

        var lines = ["Analítica: \(context.joined(separator: ", "))."]
        if !values.isEmpty { lines.append("Valores: \(values.joined(separator: " · ")).") }
        if !indices.isEmpty {
            let text = indices.map { "\($0.kind.shortName) \($0.valueText) (\($0.reading))" }
            lines.append("Índices: \(text.joined(separator: " · ")).")
        }
        if let note, !note.isEmpty { lines.append("Notas del informe: \(note)") }
        let pending = plan.filter { $0.kind != .optional }
        if !pending.isEmpty {
            let groups = LabOrderer.allCases.compactMap { orderer -> String? in
                let names = pending.filter { $0.orderer == orderer }.map(\.marker.shortName)
                return names.isEmpty ? nil : "\(orderer.label.lowercased()): \(names.joined(separator: ", "))"
            }
            lines.append("Pendiente de pedir: \(groups.joined(separator: "; ")).")
        }
        lines.append("No es diagnóstico: úsalo como contexto y remite al médico ante cualquier duda clínica.")
        return lines.joined(separator: "\n")
    }
}
