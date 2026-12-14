//
//  SkinModels.swift
//  TrackApp-IOS
//
//  Módulo Piel: registro diario del estado + adherencia a la rutina, y la rutina
//  como pasos editables AM/PM. Acompaña —no sustituye— el consejo de un dermatólogo.
//

import Foundation
import SwiftData

enum RoutineTime: String, Codable, CaseIterable, Identifiable {
    case am, pm, weekly
    var id: String { rawValue }
    var label: String {
        switch self {
        case .am: "Mañana"
        case .pm: "Noche"
        case .weekly: "Semanal"
        }
    }
    var icon: String {
        switch self {
        case .am: "sun.max.fill"
        case .pm: "moon.fill"
        case .weekly: "calendar"
        }
    }
}

/// Zona corporal: rostro y cuerpo tienen rutinas y notas propias.
enum SkinZone: String, Codable, CaseIterable, Identifiable {
    case face, body
    var id: String { rawValue }
    var label: String { self == .face ? "Rostro" : "Cuerpo" }
    var icon: String { self == .face ? "face.smiling" : "figure.arms.open" }
}

/// Una opción de producto para un paso: el producto de la biblioteca (`SkinProduct`)
/// más lo que depende del paso (prioridad y aviso).
struct ProductOption: Codable, Hashable, Identifiable {
    var id = UUID()
    var name: String            // copia del nombre del producto (lo usan step.product y los registros diarios)
    var actives: String?        // solo semilla: al enlazar pasa a SkinProduct y queda nil
    var priority: Int           // 1 = 1ª opción, 2 = 2ª…
    var owned: Bool = true      // solo semilla: el dato vivo es SkinProduct.owned
    var note: String?           // aviso específico de esta opción en este paso
    var ingredients: String?    // solo semilla: al enlazar pasa a SkinProduct y queda nil
    var productID: UUID?        // SkinProduct.id; nil en rutinas anteriores a la biblioteca
}

/// Un producto de piel de la biblioteca: lo que hace falta para reconocerlo,
/// comprarlo y saber qué lleva. Los pasos de la rutina lo enlazan por `id`.
@Model
final class SkinProduct {
    // Defaults literales: así SwiftData puede añadir atributos más adelante sin romper la migración.
    var id: UUID = UUID()
    var name: String = ""          // marca + modelo exacto
    var brand: String = ""
    var store: String = ""
    var productURL: String = ""
    var imageURL: String = ""
    var details: String = ""       // descripción: para qué sirve, textura, formato
    var actives: String = ""       // "Thiamidol + 2% salicílico"
    var ingredients: String = ""   // lista INCI completa, en el orden del envase
    var owned: Bool = true         // ya lo tiene en casa
    var createdAt: Date = Date()

    init(id: UUID = UUID(), name: String, brand: String = "", store: String = "",
         productURL: String = "", imageURL: String = "", details: String = "",
         actives: String = "", ingredients: String = "", owned: Bool = true, createdAt: Date = .now) {
        self.id = id
        self.name = name
        self.brand = brand
        self.store = store
        self.productURL = productURL
        self.imageURL = imageURL
        self.details = details
        self.actives = actives
        self.ingredients = ingredients
        self.owned = owned
        self.createdAt = createdAt
    }

    /// Tras renombrar: actualiza la copia del nombre en las opciones y el producto en uso de cada paso.
    func propagateName(to steps: [SkinRoutineStep]) {
        for step in steps {
            var options = step.options
            var touched = false
            for i in options.indices where options[i].productID == id && options[i].name != name {
                if step.product == options[i].name { step.product = name }
                options[i].name = name
                touched = true
            }
            if touched { step.options = options }
        }
    }

    /// Antes de borrar: lo quita de todos los pasos.
    func detach(from steps: [SkinRoutineStep]) {
        for step in steps where step.options.contains(where: { $0.productID == id }) {
            step.options = step.options.filter { $0.productID != id }
        }
    }
}

/// Ingredientes (INCI) conocidos por fragmento del nombre del producto. Solo rellena
/// opciones sin ingredientes. Vacío en el repo público: añade los tuyos.
enum KnownIngredients {
    static let byProduct: [String: String] = [:]

    /// Ficha (marca, enlace, foto, descripción) por fragmento del nombre.
    /// Solo rellena campos vacíos: lo que edite a mano en la app manda.
    struct Sheet { var brand, productURL, imageURL, details: String }
    static let sheets: [String: Sheet] = [:]

    /// Opciones que faltan en rutinas ya creadas (el seed solo corre la primera vez), por nombre de paso de cara.
    static let extraOptions: [String: ProductOption] = [:]

    /// Añade las opciones que falten, enlaza cada opción con su producto de la biblioteca
    /// (lo crea si no existe, uno por nombre) y rellena los ingredientes. Devuelve true si cambió algo.
    @discardableResult
    static func backfill(_ steps: [SkinRoutineStep], products: [SkinProduct], context: ModelContext) -> Bool {
        var changed = false
        var library = products
        for step in steps {
            var options = step.options
            var touched = false
            if step.zone == .face, let extra = extraOptions[step.stepName],
               !options.contains(where: { $0.name == extra.name }) {
                options.append(extra)
                touched = true
            }
            for i in options.indices where !library.contains(where: { $0.id == options[i].productID }) {
                let o = options[i]
                let product: SkinProduct
                if let existing = library.first(where: { $0.name == o.name }) {
                    product = existing
                } else {
                    product = SkinProduct(name: o.name, actives: o.actives ?? "",
                                          ingredients: o.ingredients ?? "", owned: o.owned)
                    context.insert(product)
                    library.append(product)
                }
                options[i].productID = product.id
                options[i].actives = nil
                options[i].ingredients = nil
                touched = true
            }
            if touched { step.options = options; changed = true }
        }
        for p in library where p.ingredients.isEmpty {
            if let inci = byProduct.first(where: { p.name.contains($0.key) })?.value {
                p.ingredients = inci
                changed = true
            }
        }
        for p in library {
            guard let s = sheets.first(where: { p.name.contains($0.key) })?.value else { continue }
            if p.brand.isEmpty { p.brand = s.brand; changed = true }
            if p.productURL.isEmpty { p.productURL = s.productURL; changed = true }
            if p.imageURL.isEmpty { p.imageURL = s.imageURL; changed = true }
            if p.details.isEmpty { p.details = s.details; changed = true }
        }
        return changed
    }
}

/// Un producto aplicado un día: momento (am/pm) y producto exacto que tocaba en la rutina.
struct SkinApplication: Codable, Hashable {
    var time: String      // RoutineTime.rawValue: "am" o "pm"
    var step: String      // "Limpiador", "Tónico exfoliante"…
    var product: String   // marca + modelo en uso ese día
}

/// Cadencia de un paso: a diario, días alternos, semanal, o pulso (X semanas y para).
enum RoutineCadence: String, Codable, CaseIterable, Identifiable {
    case daily, alternate, twiceWeek, weekly, pulse
    var id: String { rawValue }
    var label: String {
        switch self {
        case .daily: "A diario"
        case .alternate: "Días alternos"
        case .twiceWeek: "2×/semana"
        case .weekly: "Semanal"
        case .pulse: "Por ciclos (pulso)"
        }
    }
}

@Model
final class SkinRoutineStep {
    var id: UUID = UUID()
    // Los atributos nuevos llevan valor por defecto LITERAL: sin él, SwiftData no
    // puede migrar en sitio los registros existentes y el contenedor falla al abrir.
    // (El macro @Model no admite defaults como `SkinZone.face.rawValue` ni `.now`.)
    var zoneRaw: String = "face"
    var timeRaw: String = "am"
    var order: Int = 0
    var stepName: String = ""        // "Limpiador", "Protector solar"…
    var product: String = ""         // producto elegido (marca + modelo)
    var activeIngredient: String?    // "tretinoína + clindamicina"
    var cadenceRaw: String = "daily"
    var spotOnly: Bool = false       // solo en las lesiones
    var enabled: Bool = true
    var note: String?                // aviso del paso
    var optionsData: Data = Data()   // [ProductOption] serializado
    var createdAt: Date = Date()

    var zone: SkinZone { get { SkinZone(rawValue: zoneRaw) ?? .face } set { zoneRaw = newValue.rawValue } }
    var time: RoutineTime { get { RoutineTime(rawValue: timeRaw) ?? .am } set { timeRaw = newValue.rawValue } }
    var cadence: RoutineCadence { get { RoutineCadence(rawValue: cadenceRaw) ?? .daily } set { cadenceRaw = newValue.rawValue } }

    var options: [ProductOption] {
        get { ((try? JSONDecoder().decode([ProductOption].self, from: optionsData)) ?? []).sorted { $0.priority < $1.priority } }
        set { optionsData = (try? JSONEncoder().encode(newValue)) ?? Data() }
    }

    init(id: UUID = UUID(), zone: SkinZone = .face, time: RoutineTime, order: Int,
         stepName: String, product: String, activeIngredient: String? = nil,
         cadence: RoutineCadence = .daily, spotOnly: Bool = false, enabled: Bool = true,
         note: String? = nil, options: [ProductOption] = [], createdAt: Date = .now) {
        self.id = id
        self.zoneRaw = zone.rawValue
        self.timeRaw = time.rawValue
        self.order = order
        self.stepName = stepName
        self.product = product
        self.activeIngredient = activeIngredient
        self.cadenceRaw = cadence.rawValue
        self.spotOnly = spotOnly
        self.enabled = enabled
        self.note = note
        self.optionsData = (try? JSONEncoder().encode(options)) ?? Data()
        self.createdAt = createdAt
    }

    /// Rutina de ejemplo: pasos en orden, con productos genéricos y notas de seguridad.
    /// Se edita desde la app.
    static let weeklyBHA = (
        product: "Exfoliante BHA 2% (ácido salicílico)",
        active: "2% ácido salicílico (se deja puesto)",
        note: "1×/semana por la noche, nunca la misma noche que el retinoide. Piel limpia y seca, sin aclarar; después hidratante."
    )

    static func seed() -> [SkinRoutineStep] {
        let faceAM: [SkinRoutineStep] = [
            SkinRoutineStep(time: .am, order: 0, stepName: "Limpiador",
                product: "Limpiador suave",
                note: "Piel húmeda, 30 s, agua tibia. Máx. 2 veces al día.",
                options: [.init(name: "Limpiador suave sin jabón", actives: "pH 5,5", priority: 1)]),
            SkinRoutineStep(time: .am, order: 1, stepName: "Sérum",
                product: "Niacinamida 10%",
                activeIngredient: "niacinamida",
                note: "Empieza 2-3 días/semana y sube si la piel lo tolera.",
                options: [.init(name: "Sérum de niacinamida 10%", actives: "niacinamida", priority: 1)]),
            SkinRoutineStep(time: .am, order: 2, stepName: "Hidratante",
                product: "Hidratante oil-free",
                options: [.init(name: "Hidratante oil-free no comedogénica", actives: nil, priority: 1)]),
            SkinRoutineStep(time: .am, order: 3, stepName: "Protector solar",
                product: "Protector solar SPF 50 tintado",
                activeIngredient: "SPF 50, luz visible",
                note: "Cada mañana, incluso nublado. Reaplica si sales.",
                options: [.init(name: "Protector solar facial SPF 50 con color", actives: "SPF 50, óxidos de hierro", priority: 1)]),
        ]
        let facePM: [SkinRoutineStep] = [
            SkinRoutineStep(time: .pm, order: 0, stepName: "Limpiador",
                product: "Limpiador suave",
                options: [.init(name: "Limpiador suave sin jabón", actives: "pH 5,5", priority: 1)]),
            SkinRoutineStep(time: .pm, order: 1, stepName: "Tónico exfoliante",
                product: "Tónico AHA",
                activeIngredient: "AHA (glicólico + mandélico)",
                cadence: .alternate,
                note: "Cuenta como exfoliante: no lo combines con el retinoide la misma noche.",
                options: [.init(name: "Tónico AHA", actives: "ácido glicólico + mandélico", priority: 1)]),
            SkinRoutineStep(time: .pm, order: 2, stepName: "Retinoide",
                product: "Retinoide tópico",
                activeIngredient: "retinoide",
                cadence: .pulse, spotOnly: true,
                note: "Sigue la pauta de tu dermatólogo. Obliga a SPF al día siguiente.",
                options: [.init(name: "Retinoide tópico", actives: "retinoide", priority: 1)]),
        ]
        let faceWeekly: [SkinRoutineStep] = [
            SkinRoutineStep(time: .weekly, order: 0, stepName: "Exfoliante",
                product: weeklyBHA.product,
                activeIngredient: weeklyBHA.active,
                cadence: .weekly,
                note: weeklyBHA.note,
                options: [.init(name: weeklyBHA.product, actives: "2% ácido salicílico", priority: 1)]),
        ]
        let body: [SkinRoutineStep] = [
            SkinRoutineStep(zone: .body, time: .am, order: 0, stepName: "Gel de ducha",
                product: "Gel pH 5 sin jabón",
                note: "Busca pH 5 / «sin jabón» y sin perfume. Agua templada, no caliente.",
                options: [.init(name: "Gel de baño pH 5", actives: "pH 5", priority: 1)]),
            SkinRoutineStep(zone: .body, time: .am, order: 1, stepName: "Hidratante corporal",
                product: "Loción corporal",
                note: "Con la piel aún húmeda al salir de la ducha.",
                options: [.init(name: "Loción corporal hidratante", actives: nil, priority: 1)]),
            SkinRoutineStep(zone: .body, time: .am, order: 2, stepName: "Protector solar corporal",
                product: "Protector solar SPF 50+",
                activeIngredient: "SPF 50+",
                note: "En lo expuesto. Reaplica cada 2 h al aire libre.",
                options: [.init(name: "Loción solar SPF 50+", actives: "SPF 50+ amplio espectro", priority: 1)]),
        ]
        return faceAM + facePM + faceWeekly + body
    }
}

// MARK: - Mejoras sugeridas (de la investigación)

enum SkinTipStatus: String, Codable, CaseIterable, Identifiable {
    case pending, doing, askDerma, done, dismissed
    var id: String { rawValue }
    var label: String {
        switch self {
        case .pending: "Pendiente"
        case .doing: "En ello"
        case .askDerma: "Preguntar al derma"
        case .done: "Aplicado"
        case .dismissed: "Descartada"
        }
    }
}

/// Una mejora con evidencia que SUMA a la rutina del dermatólogo (no la sustituye).
@Model
final class SkinTip {
    var id: UUID
    var order: Int
    var icon: String
    var title: String
    var impact: String            // "nº1", "alto", "opcional"…
    var why: String
    var howTo: String
    var needsDerma: Bool          // es un cambio de tratamiento → confirmar con el médico
    var statusRaw: String
    var createdAt: Date

    var status: SkinTipStatus {
        get { SkinTipStatus(rawValue: statusRaw) ?? .pending }
        set { statusRaw = newValue.rawValue }
    }

    init(id: UUID = UUID(), order: Int, icon: String, title: String, impact: String,
         why: String, howTo: String, needsDerma: Bool, status: SkinTipStatus = .pending,
         createdAt: Date = .now) {
        self.id = id
        self.order = order
        self.icon = icon
        self.title = title
        self.impact = impact
        self.why = why
        self.howTo = howTo
        self.needsDerma = needsDerma
        self.statusRaw = status.rawValue
        self.createdAt = createdAt
    }

    /// Mejoras curadas de la investigación (recuperar tono base + acné, piel grasa
    /// + retinoides). Ordenadas por impacto.
    static func seed() -> [SkinTip] {
        [
            SkinTip(order: 0, icon: "sun.max.circle.fill", title: "Protector solar TINTADO (óxido de hierro)", impact: "palanca nº1",
                    why: "La luz visible —no solo la UV— oscurece la pigmentación en piel como la tuya, y el protector transparente no la bloquea. Los tintados con óxido de hierro sí, y superan incluso a un mineral SPF 50 sin color.",
                    howTo: "Cambia tu SPF de la mañana por uno oil-free, no comedogénico y CON COLOR (busca «iron oxides» o «tintado» / «con color»). Aplícalo cada mañana y reaplica si estás al aire libre. Con tus retinoides, es obligatorio incluso nublado.",
                    needsDerma: false),
            SkinTip(order: 1, icon: "hand.raised.fill", title: "No toques ni exprimas las lesiones", impact: "alto",
                    why: "Manipular los granos es la causa nº1 de manchas post-acné (PIH) nuevas: cada lesión inflamada deposita pigmento. Es justo lo contrario de tu objetivo.",
                    howTo: "Manos fuera de la cara. Si una lesión necesita algo, que la trate el dermatólogo. Gratis, y de lo más efectivo.",
                    needsDerma: false),
            SkinTip(order: 2, icon: "arrow.down.circle.fill", title: "Baja el exfoliante (scrub) a 1×/semana", impact: "alto",
                    why: "Scrub + tónico + retinoide = mucha irritación. Y la irritación GENERA más manchas. Tu retinoide ya te exfolia químicamente.",
                    howTo: "Reduce el scrub a 1×/semana, o cámbialo por un exfoliante químico suave (ácido mandélico o salicílico, buenos para piel grasa). Nunca los tres activos el mismo día. Si marcas irritación alta en el registro, salta el scrub esa semana.",
                    needsDerma: false),
            SkinTip(order: 3, icon: "drop.circle.fill", title: "Ácido azelaico 15–20%", impact: "la mejor adición",
                    why: "Inhibe la producción de melanina (aclara las manchas) Y trata el acné a la vez, sin riesgo de blanqueo. Es el activo con mejor relación evidencia-seguridad para tu perfil de piel grasa con acné.",
                    howTo: "Introdúcelo SOLO (sin añadir otra cosa a la vez). Empieza en noches alternas y sepáralo del retinoide si notas irritación. Da 8-12 semanas para ver efecto.",
                    needsDerma: true),
            SkinTip(order: 4, icon: "sparkle", title: "Niacinamida 4–5% por la mañana", impact: "buena adición",
                    why: "Aclara por una vía distinta al azelaico y al retinoide (así suman), controla el sebo y ayuda a tolerar mejor los retinoides.",
                    howTo: "Sérum de mañana, antes del hidratante y el SPF. Suave, pero aun así mételo de uno en uno, unas semanas después del azelaico.",
                    needsDerma: true),
            SkinTip(order: 5, icon: "leaf.circle.fill", title: "Vitamina C 10–15% (mañana)", impact: "opcional",
                    why: "Antioxidante que previene pigmentación nueva bajo el sol. Un extra agradable, no imprescindible.",
                    howTo: "Por la mañana, antes del protector solar. Empieza a baja concentración si tu piel es sensible.",
                    needsDerma: true),
            SkinTip(order: 6, icon: "moon.zzz.fill", title: "Duerme 7–8 h", impact: "palanca de estilo de vida",
                    why: "Dormir poco sube el cortisol y la inflamación, y eso FRENA la resolución de las manchas. Es una palanca real de piel, no solo de composición.",
                    howTo: "Adelanta la hora de acostarte (no puedes mover el despertar). La app ya te lo cruza en Descanso.",
                    needsDerma: false),
            SkinTip(order: 7, icon: "cup.and.saucer.fill", title: "Recorta el azúcar líquido/refinado", impact: "estilo de vida",
                    why: "La carga glucémica alta se asocia a más brotes → más manchas futuras. Es lo más defendible que puedes recortar de tu dieta para la piel.",
                    howTo: "Fuera refrescos, zumos y café azucarado.",
                    needsDerma: false),
        ]
    }
}

/// Registro diario del estado de la piel + adherencia (un toque, en cualquier sitio).
@Model
final class SkinDayLog {
    var id: UUID
    #Index<SkinDayLog>([\.day])
    @Attribute(.unique) var day: String   // YYYY-MM-DD local
    var date: Date
    /// 1 = más claro que mi base … 5 = más oscuro (autopercepción vs tu propia base).
    var tone: Int?
    var oiliness: Int?                     // 1-5
    var irritation: Int?                   // 1-5 (alarma de sobre-exfoliación)
    var activeLesions: Int?                // acné activo hoy (recuento aprox.)
    var amDone: Bool
    var pmDone: Bool
    var sunscreenApplied: Bool
    var sunscreenReapplied: Int            // reaplicaciones del día
    var notes: String?
    var createdAt: Date
    /// [SkinApplication] serializado: cada producto que se puso ese día.
    var appliedData: Data = Data()

    var applied: [SkinApplication] {
        get { (try? JSONDecoder().decode([SkinApplication].self, from: appliedData)) ?? [] }
        set { appliedData = (try? JSONEncoder().encode(newValue)) ?? Data() }
    }

    init(id: UUID = UUID(), day: String, date: Date = .now, tone: Int? = nil,
         oiliness: Int? = nil, irritation: Int? = nil, activeLesions: Int? = nil,
         amDone: Bool = false, pmDone: Bool = false, sunscreenApplied: Bool = false,
         sunscreenReapplied: Int = 0, notes: String? = nil, createdAt: Date = .now) {
        self.id = id
        self.day = day
        self.date = date
        self.tone = tone
        self.oiliness = oiliness
        self.irritation = irritation
        self.activeLesions = activeLesions
        self.amDone = amDone
        self.pmDone = pmDone
        self.sunscreenApplied = sunscreenApplied
        self.sunscreenReapplied = sunscreenReapplied
        self.notes = notes
        self.createdAt = createdAt
    }
}
