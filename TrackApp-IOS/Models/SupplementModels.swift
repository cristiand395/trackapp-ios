//
//  SupplementModels.swift
//  TrackApp-IOS
//
//  Registro de suplementos: qué se toma, cuándo, y si se ha tomado hoy. El
//  objetivo no es contar macros (para eso están los guardados) sino la
//  ADHERENCIA — y poder cruzarla luego con el sueño y la composición.
//

import Foundation
import SwiftData

/// Momento del día en que toca. El orden es el del día.
enum SupplementTime: String, Codable, CaseIterable, Identifiable {
    case morning, midday, evening, beforeBed, asNeeded
    var id: String { rawValue }
    var label: String {
        switch self {
        case .morning: "Mañana"
        case .midday: "Mediodía"
        case .evening: "Cena"
        case .beforeBed: "Antes de dormir"
        case .asNeeded: "Suelto"
        }
    }
    var icon: String {
        switch self {
        case .morning: "sunrise.fill"
        case .midday: "sun.max.fill"
        case .evening: "sunset.fill"
        case .beforeBed: "moon.zzz.fill"
        case .asNeeded: "circle.dashed"
        }
    }
}

/// Con qué frecuencia toca tomarlo.
enum SupplementCadence: String, Codable, CaseIterable, Identifiable {
    case daily, alternate, cycled, optional
    var id: String { rawValue }
    var label: String {
        switch self {
        case .daily: "A diario"
        case .alternate: "Días alternos"
        case .cycled: "Por tandas"
        case .optional: "Opcional"
        }
    }
}

/// Lo tomo, lo quiero empezar o lo he dejado. Se guarda en `active` y en las
/// fechas de `Supplement`; no tiene columna propia.
enum SupplementStatus: String, CaseIterable, Identifiable {
    case taking, planned, stopped
    var id: String { rawValue }
    var label: String {
        switch self {
        case .taking: "Lo tomo"
        case .planned: "Por empezar"
        case .stopped: "Dejado"
        }
    }
}

@Model
final class Supplement {
    var id: UUID = UUID()
    var name: String = ""
    /// Dosis tal cual se toma ("4000 UI", "5 g", "1100 mg EPA+DHA").
    var dose: String = ""
    var timeRaw: String = "morning"
    var cadenceRaw: String = "daily"
    var order: Int = 0
    /// Se está tomando ahora. Los que están en el cajón sin tomar quedan en false.
    var active: Bool = true
    /// Para qué sirve EN SU CASO, no en general.
    var purpose: String = ""
    /// Aviso de uso: con comida, separado de otros, techo de dosis…
    var note: String?
    /// Turno en la cola de pruebas (1 = el siguiente). 0 = fuera de cola: efecto
    /// agudo o uso puntual, se puede probar cuando sea sin enturbiar el resto.
    var introOrder: Int = 0
    var createdAt: Date = Date()
    /// Cuándo se empezó y cuándo se dejó. Dejado = no activo con `stoppedAt`;
    /// sin `stoppedAt` y no activo = por empezar (o en el cajón).
    var startedAt: Date?
    var stoppedAt: Date?
    /// Ficha del producto exacto (tienda) y su foto, como los alimentos guardados.
    var productURL: String = ""
    var imageURL: String = ""

    /// Cambiar de estado apunta cuándo se empezó o se dejó.
    var status: SupplementStatus {
        get { active ? .taking : (stoppedAt == nil ? .planned : .stopped) }
        set {
            guard newValue != status else { return }
            active = newValue == .taking
            if newValue == .taking { startedAt = .now }
            stoppedAt = newValue == .stopped ? .now : nil
        }
    }
    var time: SupplementTime {
        get { SupplementTime(rawValue: timeRaw) ?? .morning }
        set { timeRaw = newValue.rawValue }
    }
    var cadence: SupplementCadence {
        get { SupplementCadence(rawValue: cadenceRaw) ?? .daily }
        set { cadenceRaw = newValue.rawValue }
    }
    /// Cuenta en "Hoy x/y" y en la racha. Por tandas se toma a diario mientras
    /// dura la tanda; días alternos no guarda qué día toca, y opcional o suelto
    /// no tocan nunca.
    var dueEveryDay: Bool {
        (cadence == .daily || cadence == .cycled) && time != .asNeeded
    }

    init(id: UUID = UUID(), name: String, dose: String, time: SupplementTime,
         cadence: SupplementCadence = .daily, order: Int = 0, active: Bool = true,
         introOrder: Int = 0, purpose: String = "", note: String? = nil) {
        self.id = id
        self.name = name
        self.dose = dose
        self.timeRaw = time.rawValue
        self.cadenceRaw = cadence.rawValue
        self.order = order
        self.active = active
        self.purpose = purpose
        self.note = note
        self.introOrder = introOrder
        self.createdAt = .now
    }

    /// Suplementos de ejemplo. Solo se siembra una vez; se editan desde la app.
    static func seed() -> [Supplement] {
        [
            Supplement(name: "Vitamina D3", dose: "1 cápsula (2000 UI)", time: .morning, order: 0,
                       purpose: "Compensa la poca síntesis en la piel si usas protector solar a diario.",
                       note: "Liposoluble: con una comida que lleve grasa."),
            Supplement(name: "Creatina monohidrato", dose: "5 g: 1 cucharadita", time: .morning,
                       cadence: .daily, order: 1,
                       purpose: "El suplemento con más evidencia para ganar fuerza y músculo.",
                       note: "A cualquier hora, sin ciclos. Sube 1-2 kg de agua intramuscular: no es grasa."),
            Supplement(name: "Omega 3", dose: "2 cápsulas (2000 mg)", time: .evening, order: 2,
                       purpose: "Triglicéridos y sensibilidad a la insulina.",
                       note: "Con la comida más grasa del día."),
            Supplement(name: "Magnesio bisglicinato", dose: "2 cápsulas (200 mg)", time: .beforeBed,
                       order: 3, active: false, introOrder: 1,
                       purpose: "Candidato para el sueño: se introduce de uno en uno para ver su efecto.",
                       note: "Empieza con 1 cápsula unos días antes de subir a 2."),
        ]
    }
}

extension Supplement {
    /// Unidades de la pauta si la dosis las dice ("2 cápsulas", "1 gomita").
    var plannedUnits: (count: Int, unit: String)? {
        guard let m = dose.firstMatch(of: /(\d+)\s+(cápsulas?|gomitas?|comprimidos?|cucharaditas?|sobres?|perlas?)/),
              let n = Int(m.1) else { return nil }
        return (n, String(m.2))
    }

    /// Dosis antiguas de la siembra que no decían cuántas cápsulas tomar. Solo
    /// cambia las que siguen tal cual se sembraron: si se editaron a mano, se respetan.
    static let doseFixes: [String: String] = [:]

    /// Enlace y foto por inicio del nombre del suplemento. Vacío en el repo público.
    static let catalog: [(prefix: String, productURL: String, imageURL: String)] = []

    /// Dosis con cápsulas y foto del producto. Solo cambia la dosis que sigue como
    /// se sembró, y el enlace y la foto se ponen una sola vez por suplemento: si
    /// luego se vacían a mano, se respeta.
    @MainActor
    static func applyDoseFixes(context: ModelContext) {
        guard let all = try? context.fetch(FetchDescriptor<Supplement>()) else { return }
        let linkedKey = "supplements.catalogLinked"
        var linked = Set(UserDefaults.standard.stringArray(forKey: linkedKey) ?? [])
        var changed = false
        for supp in all {
            if let new = doseFixes[supp.dose] { supp.dose = new; changed = true }
            if !linked.contains(supp.id.uuidString), let item = catalog.first(where: { supp.name.hasPrefix($0.prefix) }) {
                if supp.productURL.isEmpty { supp.productURL = item.productURL; changed = true }
                if supp.imageURL.isEmpty { supp.imageURL = item.imageURL; changed = true }
                linked.insert(supp.id.uuidString)
            }
        }
        if changed { try? context.save() }
        UserDefaults.standard.set(Array(linked).sorted(), forKey: linkedKey)
    }
}

/// Una toma registrada. Una fila por suplemento y día en que se tomó.
@Model
final class SupplementIntake {
    var id: UUID = UUID()
    /// id del Supplement (sin relación para que borrar uno no arrastre el historial).
    var supplementID: UUID = UUID()
    /// Día local en formato YYYY-MM-DD.
    var dayKey: String = ""
    var takenAt: Date = Date()
    /// Unidades tomadas ese día cuando no fueron las de la pauta (se acabó el
    /// bote, por ejemplo). nil = la pauta entera.
    var units: Int? = nil

    init(id: UUID = UUID(), supplementID: UUID, dayKey: String, takenAt: Date = .now) {
        self.id = id
        self.supplementID = supplementID
        self.dayKey = dayKey
        self.takenAt = takenAt
    }
}
