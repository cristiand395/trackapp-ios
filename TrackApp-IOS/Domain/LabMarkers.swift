//
//  LabMarkers.swift
//  TrackApp-IOS
//
//  Catálogo de marcadores de analítica de sangre y su lectura: rango del
//  laboratorio, un objetivo más estricto solo donde la evidencia lo justifica, y
//  qué conviene pedir en la próxima analítica. Puro (sin SwiftData ni SwiftUI)
//  para poder verificarlo con `verify-lab-math.sh`.
//
//  NO es diagnóstico: ordena y explica los valores del informe; el criterio
//  clínico es del médico.
//

import Foundation

enum LabCategory: String, CaseIterable, Identifiable {
    case metabolic, lipids, liver, kidney, blood, hormones, vitamins

    var id: String { rawValue }

    var label: String {
        switch self {
        case .metabolic: "Glucosa e insulina"
        case .lipids: "Lípidos"
        case .liver: "Hígado y músculo"
        case .kidney: "Riñón"
        case .blood: "Hemograma"
        case .hormones: "Hormonas"
        case .vitamins: "Vitaminas y hierro"
        }
    }
}

/// Quién suele pedir la prueba en la sanidad pública.
enum LabOrderer: String, CaseIterable, Identifiable {
    case gp, endocrinologist

    var id: String { rawValue }
    var label: String { self == .gp ? "Médico de cabecera" : "Endocrino" }
}

struct LabMarker: Identifiable, Hashable {
    /// Clave estable: se guarda en los resultados. No renombrar.
    let id: String
    let name: String
    /// Nombre corto para listas compactas y para el Coach.
    let shortName: String
    let unit: String
    let category: LabCategory
    /// Rango habitual de un laboratorio español; el del informe, si se copió, manda.
    let refLow: Double?
    let refHigh: Double?
    /// Si un valor bajo tiene interés clínico. Un triglicérido o una GPT bajos no
    /// lo tienen aunque el informe imprima un mínimo.
    var lowMatters: Bool = true
    /// Tope más estricto que el del laboratorio, solo con base publicada.
    var targetHigh: Double? = nil
    var targetNote: String? = nil
    /// Qué indica, en una línea.
    let note: String
    /// Si conviene pedirlo cuando nunca se ha medido: quién y por qué.
    var ask: Ask? = nil
    /// Decimales máximos al mostrarlo.
    var places: Int = 1

    struct Ask: Hashable {
        let orderer: LabOrderer
        let reason: String
        var optional: Bool = false
    }
}

/// Un valor tal como viene en el informe. El rango es el impreso por el
/// laboratorio si se copió; si no, se usa el del catálogo.
struct LabResult: Codable, Hashable, Identifiable {
    var markerID: String
    var value: Double
    var refLow: Double?
    var refHigh: Double?

    var id: String { markerID }

    init(markerID: String, value: Double, refLow: Double? = nil, refHigh: Double? = nil) {
        self.markerID = markerID
        self.value = value
        self.refLow = refLow
        self.refHigh = refHigh
    }

    // Las claves que falten (rangos no copiados) decodifican a nil.
    enum CodingKeys: String, CodingKey { case markerID = "id", value, refLow, refHigh }
}

nonisolated enum LabFlag: Int, Comparable {
    case normal, aboveTarget, low, high

    static func < (a: LabFlag, b: LabFlag) -> Bool { a.rawValue < b.rawValue }

    var label: String {
        switch self {
        case .normal: "en rango"
        case .aboveTarget: "sobre objetivo"
        case .low: "bajo"
        case .high: "alto"
        }
    }
}

extension LabMarker {
    func range(for result: LabResult?) -> (low: Double?, high: Double?) {
        (result?.refLow ?? refLow, result?.refHigh ?? refHigh)
    }

    func flag(for result: LabResult) -> LabFlag {
        let (low, high) = range(for: result)
        if let high, result.value > high { return .high }
        if lowMatters, let low, result.value < low { return .low }
        if let targetHigh, result.value > targetHigh { return .aboveTarget }
        return .normal
    }

    /// "4,7–6", "≤ 130", "≥ 40". Sin rango, vacío.
    func rangeText(for result: LabResult?) -> String {
        let (low, high) = range(for: result)
        let lo = lowMatters ? low.flatMap { $0 > 0 ? $0 : nil } : nil
        switch (lo, high) {
        case let (l?, h?): return "\(LabFormat.number(l, places: places))–\(LabFormat.number(h, places: places))"
        case let (nil, h?): return "≤ \(LabFormat.number(h, places: places))"
        case let (l?, nil): return "≥ \(LabFormat.number(l, places: places))"
        default: return ""
        }
    }

    func valueText(_ value: Double) -> String { LabFormat.number(value, places: places) }
}

enum LabFormat {
    /// Sin ceros sobrantes ni separador de miles: 76 → "76", 0.93 → "0,93".
    /// Sin miles para que el editor pueda releer lo que escribe.
    static func number(_ value: Double, places: Int) -> String {
        value.formatted(.number.grouping(.never).precision(.fractionLength(0...max(0, places))).locale(Fmt.locale))
    }
}

// MARK: - Catálogo

enum LabCatalog {
    static let all: [LabMarker] = [
        // Glucosa e insulina
        LabMarker(id: "glucose", name: "Glucosa en ayunas", shortName: "Glucosa", unit: "mg/dL",
                  category: .metabolic, refLow: 60, refHigh: 110,
                  targetHigh: 99, targetNote: "Normal en ayunas: menos de 100 (ADA).",
                  note: "Base del TyG y del HOMA-IR.", places: 0),
        LabMarker(id: "insulin", name: "Insulina en ayunas", shortName: "Insulina", unit: "µUI/mL",
                  category: .metabolic, refLow: 2, refHigh: 25, lowMatters: false,
                  note: "Con la glucosa da el HOMA-IR.",
                  ask: .init(orderer: .gp, reason: "Da el HOMA-IR. Opcional si el TyG y el TG/HDL salen bien.", optional: true)),
        LabMarker(id: "hba1c", name: "Hemoglobina glicada (HbA1c)", shortName: "HbA1c", unit: "%",
                  category: .metabolic, refLow: 4, refHigh: 5.6, lowMatters: false,
                  note: "Glucosa media de los últimos 3 meses. Prediabetes desde 5,7.",
                  ask: .init(orderer: .gp, reason: "Glucosa media de 3 meses. Opcional con la glucosa en rango.", optional: true)),

        // Lípidos
        LabMarker(id: "cholesterol", name: "Colesterol total", shortName: "Colesterol", unit: "mg/dL",
                  category: .lipids, refLow: 100, refHigh: 200, lowMatters: false,
                  note: "Suma de fracciones: dicen más el LDL y el no-HDL.", places: 0),
        LabMarker(id: "tg", name: "Triglicéridos", shortName: "TG", unit: "mg/dL",
                  category: .lipids, refLow: 30, refHigh: 150, lowMatters: false,
                  note: "Con el HDL da el TG/HDL; con la glucosa, el TyG.", places: 0),
        LabMarker(id: "hdl", name: "Colesterol HDL", shortName: "HDL", unit: "mg/dL",
                  category: .lipids, refLow: 40, refHigh: nil,
                  note: "El «bueno»: sube con el ejercicio.", places: 0),
        LabMarker(id: "ldl", name: "Colesterol LDL", shortName: "LDL", unit: "mg/dL",
                  category: .lipids, refLow: nil, refHigh: 130, lowMatters: false,
                  note: "El objetivo principal de riesgo cardiovascular.", places: 0),
        LabMarker(id: "nonHdl", name: "Colesterol no-HDL", shortName: "No-HDL", unit: "mg/dL",
                  category: .lipids, refLow: nil, refHigh: 130, lowMatters: false,
                  note: "Total menos HDL: todas las partículas que obstruyen arterias.", places: 0),
        LabMarker(id: "lpa", name: "Lipoproteína(a)", shortName: "Lp(a)", unit: "mg/dL",
                  category: .lipids, refLow: nil, refHigh: 50, lowMatters: false,
                  note: "Genética: no cambia con dieta ni ejercicio.",
                  ask: .init(orderer: .gp, reason: "Una vez en la vida (guía europea ESC/EAS). Es el único lípido de riesgo que falta."),
                  places: 0),

        // Hígado y músculo
        LabMarker(id: "ast", name: "GOT (AST)", shortName: "GOT", unit: "U/L",
                  category: .liver, refLow: 5, refHigh: 50, lowMatters: false,
                  note: "Sale del hígado y del músculo: sube tras entrenar.", places: 0),
        LabMarker(id: "alt", name: "GPT (ALT)", shortName: "GPT", unit: "U/L",
                  category: .liver, refLow: 5, refHigh: 50, lowMatters: false,
                  targetHigh: 33, targetNote: "Normal sano en hombres: 29-33 (ACG 2017).",
                  note: "La más específica del hígado. Las pesas la suben hasta ~7 días.", places: 0),
        LabMarker(id: "ggt", name: "GGT", shortName: "GGT", unit: "U/L",
                  category: .liver, refLow: 7, refHigh: 55, lowMatters: false,
                  note: "Hígado y vías biliares. El ejercicio no la sube.", places: 0),
        LabMarker(id: "ck", name: "CK (creatina quinasa)", shortName: "CK", unit: "U/L",
                  category: .liver, refLow: 39, refHigh: 308, lowMatters: false,
                  note: "Enzima del músculo: separa el daño muscular del hepático.", places: 0),

        // Riñón
        LabMarker(id: "creatinine", name: "Creatinina", shortName: "Creatinina", unit: "mg/dL",
                  category: .kidney, refLow: 0.6, refHigh: 1.4,
                  note: "Filtrado renal. El suplemento de creatina la sube algo sin dañar el riñón.", places: 2),
        LabMarker(id: "uricAcid", name: "Ácido úrico", shortName: "Ác. úrico", unit: "mg/dL",
                  category: .kidney, refLow: 2.5, refHigh: 7.2, lowMatters: false,
                  note: "Sube con alcohol, fructosa y exceso de carne roja.", places: 2),

        // Hemograma
        LabMarker(id: "wbc", name: "Leucocitos", shortName: "Leucocitos", unit: "×10³/µL",
                  category: .blood, refLow: 4, refHigh: 11, note: "Glóbulos blancos totales."),
        LabMarker(id: "neutrophils", name: "Neutrófilos (absolutos)", shortName: "Neutrófilos", unit: "×10³/µL",
                  category: .blood, refLow: 1.5, refHigh: 6.5,
                  note: "Cuenta el absoluto, no el %. Neutropenia es menos de 1,5."),
        LabMarker(id: "lymphocytes", name: "Linfocitos (absolutos)", shortName: "Linfocitos", unit: "×10³/µL",
                  category: .blood, refLow: 1.5, refHigh: 3.5,
                  note: "Suben en proporción tras infecciones víricas."),
        LabMarker(id: "monocytes", name: "Monocitos (absolutos)", shortName: "Monocitos", unit: "×10³/µL",
                  category: .blood, refLow: 0.2, refHigh: 1, lowMatters: false, note: "Glóbulos blancos de limpieza."),
        LabMarker(id: "eosinophils", name: "Eosinófilos (absolutos)", shortName: "Eosinófilos", unit: "×10³/µL",
                  category: .blood, refLow: 0.04, refHigh: 0.7, lowMatters: false,
                  note: "Suben con alergias y parásitos.", places: 2),
        LabMarker(id: "basophils", name: "Basófilos (absolutos)", shortName: "Basófilos", unit: "×10³/µL",
                  category: .blood, refLow: 0, refHigh: 0.1, lowMatters: false, note: "Los menos numerosos."),
        LabMarker(id: "rbc", name: "Hematíes", shortName: "Hematíes", unit: "×10⁶/µL",
                  category: .blood, refLow: 4.7, refHigh: 6, note: "Glóbulos rojos.", places: 2),
        LabMarker(id: "hemoglobin", name: "Hemoglobina", shortName: "Hb", unit: "g/dL",
                  category: .blood, refLow: 13.5, refHigh: 18,
                  note: "Por debajo, anemia. La testosterona ayuda a sostenerla."),
        LabMarker(id: "hematocrit", name: "Hematocrito", shortName: "Hto", unit: "%",
                  category: .blood, refLow: 42, refHigh: 52, note: "Parte de la sangre que son glóbulos rojos."),
        LabMarker(id: "mcv", name: "VCM (volumen corpuscular medio)", shortName: "VCM", unit: "fL",
                  category: .blood, refLow: 80, refHigh: 100, note: "Tamaño del glóbulo rojo."),
        LabMarker(id: "mch", name: "HCM (hemoglobina corpuscular media)", shortName: "HCM", unit: "pg",
                  category: .blood, refLow: 27, refHigh: 31,
                  note: "Si sale alta, mirar folato, B12 y tiroides. A menudo es variación individual."),
        LabMarker(id: "mchc", name: "CHCM", shortName: "CHCM", unit: "g/dL",
                  category: .blood, refLow: 32, refHigh: 36, note: "Concentración de hemoglobina en el glóbulo."),
        LabMarker(id: "rdw", name: "RDW (variación de tamaño)", shortName: "RDW", unit: "%",
                  category: .blood, refLow: 11.5, refHigh: 14, note: "Sube cuando conviven glóbulos de tamaños distintos."),
        LabMarker(id: "platelets", name: "Plaquetas", shortName: "Plaquetas", unit: "×10³/µL",
                  category: .blood, refLow: 150, refHigh: 350, note: "Coagulación.", places: 0),
        LabMarker(id: "mpv", name: "VPM (volumen plaquetario medio)", shortName: "VPM", unit: "fL",
                  category: .blood, refLow: 7.4, refHigh: 10.4, note: "Tamaño de las plaquetas."),

        // Hormonas
        LabMarker(id: "prolactin", name: "Prolactina", shortName: "Prolactina", unit: "ng/mL",
                  category: .hormones, refLow: 4, refHigh: 15.2, lowMatters: false,
                  note: "Alta, frena la testosterona.",
                  ask: .init(orderer: .endocrinologist, reason: "Control de la prolactina y de la dosis del tratamiento.")),
        LabMarker(id: "testosterone", name: "Testosterona total", shortName: "Testosterona", unit: "ng/mL",
                  category: .hormones, refLow: 2.5, refHigh: 8.4,
                  note: "Si el informe da nmol/L, divide entre 3,47.",
                  ask: .init(orderer: .endocrinologist, reason: "La que más pesa para ganar músculo; la prolactina alta la baja."),
                  places: 2),
        LabMarker(id: "lh", name: "LH (hormona luteinizante)", shortName: "LH", unit: "mUI/mL",
                  category: .hormones, refLow: 1.7, refHigh: 8.6,
                  note: "La orden de la hipófisis para fabricar testosterona.",
                  ask: .init(orderer: .endocrinologist, reason: "Dice si la hipófisis responde: la prolactina alta la apaga.")),
        LabMarker(id: "shbg", name: "SHBG", shortName: "SHBG", unit: "nmol/L",
                  category: .hormones, refLow: 18, refHigh: 54,
                  note: "Proteína que fija la testosterona.",
                  ask: .init(orderer: .endocrinologist, reason: "Con la testosterona total da la libre, que es la que actúa."),
                  places: 0),
        LabMarker(id: "estradiol", name: "Estradiol", shortName: "Estradiol", unit: "pg/mL",
                  category: .hormones, refLow: 11, refHigh: 44, lowMatters: false,
                  note: "En hombres sale de la testosterona.",
                  ask: .init(orderer: .endocrinologist, reason: "El balance estrógeno/testosterona pesa en el tejido del pecho."),
                  places: 0),
        LabMarker(id: "tsh", name: "TSH (tiroides)", shortName: "TSH", unit: "µUI/mL",
                  category: .hormones, refLow: 0.27, refHigh: 4.2,
                  note: "Tiroides: cansancio, pulso y peso.",
                  ask: .init(orderer: .gp, reason: "Descarta tiroides en el cansancio y en una HCM alta."),
                  places: 2),

        // Vitaminas y hierro
        LabMarker(id: "vitaminD", name: "Vitamina D (25-OH)", shortName: "Vit. D", unit: "ng/mL",
                  category: .vitamins, refLow: 30, refHigh: 100,
                  note: "Suficiencia desde 30.",
                  ask: .init(orderer: .gp, reason: "Si tomas vitamina D, el nivel dice si la dosis sobra o falta."),
                  places: 0),
        LabMarker(id: "b12", name: "Vitamina B12", shortName: "B12", unit: "pg/mL",
                  category: .vitamins, refLow: 197, refHigh: 771, lowMatters: true,
                  note: "Glóbulos rojos y nervios.",
                  ask: .init(orderer: .gp, reason: "Explica una HCM alta y algunos cansancios."),
                  places: 0),
        LabMarker(id: "folate", name: "Ácido fólico (folato)", shortName: "Folato", unit: "ng/mL",
                  category: .vitamins, refLow: 3.9, refHigh: 26.8,
                  note: "Sube con verdura de hoja y legumbres.",
                  ask: .init(orderer: .gp, reason: "Con poca fruta y verdura, es lo primero que baja; explica una HCM alta.")),
        LabMarker(id: "ferritin", name: "Ferritina", shortName: "Ferritina", unit: "ng/mL",
                  category: .vitamins, refLow: 30, refHigh: 400,
                  note: "Reservas de hierro.",
                  ask: .init(orderer: .gp, reason: "El cansancio con hemoglobina normal puede venir de reservas bajas."),
                  places: 0),
    ]

    private static let byID: [String: LabMarker] = Dictionary(
        all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    private static let order: [String: Int] = Dictionary(
        all.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { first, _ in first })

    static func marker(_ id: String) -> LabMarker? { byID[id] }
    static func position(_ id: String) -> Int { order[id] ?? Int.max }
}

// MARK: - Próxima analítica

struct LabPlanItem: Identifiable, Hashable {
    enum Kind: Int, Comparable {
        /// Salió marcado en la última: repetir.
        case repeatFlagged
        /// Acompaña a una repetición (CK con GOT/GPT).
        case companion
        case missing
        case optional
        static func < (a: Kind, b: Kind) -> Bool { a.rawValue < b.rawValue }
    }

    let marker: LabMarker
    let kind: Kind
    let orderer: LabOrderer
    let reason: String

    var id: String { marker.id }
}

enum LabPlan {
    static let liverMarkers: Set<String> = ["ast", "alt"]

    /// Qué pedir en la próxima analítica:
    /// - repetir lo que en la última salió fuera de rango o sobre objetivo;
    /// - CK si GOT o GPT salieron altas (separa músculo de hígado);
    /// - lo que conviene medir y nunca se ha medido.
    static func nextDraw(latest: [LabResult], measured: Set<String>) -> [LabPlanItem] {
        var items: [LabPlanItem] = []
        var seen = Set<String>()

        for result in latest {
            guard let marker = LabCatalog.marker(result.markerID) else { continue }
            let flag = marker.flag(for: result)
            guard flag != .normal, seen.insert(marker.id).inserted else { continue }
            let value = "\(marker.valueText(result.value)) \(marker.unit)"
            let range = marker.rangeText(for: result)
            let reason: String = switch flag {
            case .aboveTarget:
                "Salió \(value): dentro del rango del laboratorio, pero sobre el objetivo ≤ \(marker.targetHigh.map(marker.valueText) ?? "")."
            case .high: "Salió \(value), por encima del rango (\(range))."
            case .low: "Salió \(value), por debajo del rango (\(range))."
            case .normal: ""
            }
            items.append(LabPlanItem(marker: marker, kind: .repeatFlagged,
                                     orderer: marker.ask?.orderer ?? .gp, reason: reason))
        }

        let liverFlagged = latest.contains { result in
            guard liverMarkers.contains(result.markerID),
                  let marker = LabCatalog.marker(result.markerID) else { return false }
            return marker.flag(for: result) != .normal
        }
        if liverFlagged, let ck = LabCatalog.marker("ck"), seen.insert(ck.id).inserted {
            items.append(LabPlanItem(marker: ck, kind: .companion, orderer: .gp,
                                     reason: "Pídela junto a GOT y GPT: separa el músculo del hígado."))
        }

        for marker in LabCatalog.all {
            guard let ask = marker.ask, !measured.contains(marker.id),
                  seen.insert(marker.id).inserted else { continue }
            items.append(LabPlanItem(marker: marker, kind: ask.optional ? .optional : .missing,
                                     orderer: ask.orderer, reason: ask.reason))
        }

        return items.sorted {
            if $0.kind == .optional || $1.kind == .optional, $0.kind != $1.kind {
                return $0.kind < $1.kind
            }
            if $0.orderer != $1.orderer { return $0.orderer == .gp }
            if $0.kind != $1.kind { return $0.kind < $1.kind }
            return LabCatalog.position($0.marker.id) < LabCatalog.position($1.marker.id)
        }
    }

    /// Cómo prepararse para que los valores salgan limpios.
    static func prepTips(for items: [LabPlanItem]) -> [String] {
        guard !items.isEmpty else { return [] }
        var tips = ["En ayunas de 8-12 h (agua sí)."]
        if items.contains(where: { $0.marker.category == .liver }) {
            tips.append("GOT, GPT y CK: tras 5-7 días sin pesas ni HIIT. El entreno las sube.")
        }
        if items.contains(where: { $0.marker.category == .hormones && $0.marker.id != "tsh" }) {
            tips.append("Prolactina y testosterona: entre las 8 y las 10 h, en reposo y sin haber entrenado.")
        }
        return tips
    }
}
