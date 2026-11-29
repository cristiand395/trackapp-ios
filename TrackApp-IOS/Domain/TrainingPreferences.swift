//
//  TrainingPreferences.swift
//  TrackApp-IOS
//
//  Preferencias de entrenamiento ("Ajustes del entrenamiento"). Unas ya afectan al
//  registro (series por defecto, calentamiento, superseries, descanso, calculadora
//  de discos, músculos y lesiones); el resto (rutina, variedad, progresión,
//  descargas…) se guardan para cuando la app recomiende entrenos a demanda.
//  Puro (sin SwiftUI/SwiftData) para poder probarlo desde Tests/.
//

import Foundation

struct TrainingPreferences: Codable, Equatable {
    // Rutina
    var routine: RoutineSplit = .recovery
    // Metas
    var goal: TrainingGoal = .hypertrophy
    var weeklySessions: Int = 4
    // Estilo
    var experience: ExerciseLevel = .intermedio
    var variety: VarietyLevel = .consistent
    // Estructura
    var durationMin: Int = 45
    var setsPerExercise: Int = 3
    var repRanges: [RepRange] = [.r8to12]
    var repProgression: RepProgression = .same
    var deloadEveryWeeks: Int? = nil
    var favoriteVariation: FavoriteVariation = .fixed
    var upcomingWorkouts = false
    var queuedExerciseIDs: [UUID] = []
    // Músculos
    var focusedMuscles: [Muscle] = []
    var excludedMuscles: [Muscle] = []
    var injuries: [InjuryArea] = []
    // Opcional
    var warmup = false
    var stretching = false
    var supersets = true
    var dropsets = false
    var warmupSets = false
    // Herramientas
    var restTimer = true
    var restSeconds = 90
    var plateCalculator = true
    // Sitios y material
    var places: [GymPlace] = [GymPlace.home(), GymPlace.gym()]
    var activePlaceID: UUID?
    // Descarga
    /// Lunes de la última semana de descarga aceptada.
    var deloadWeekStart: Date?
    /// Semana en que se descartó la propuesta de descarga.
    var deloadDismissedWeek: Date?

    init() {}

    /// Sitio donde entrenas ahora (el primero si no has elegido).
    var activePlace: GymPlace? { places.first { $0.id == activePlaceID } ?? places.first }

    /// Barra y discos de la calculadora: los del sitio activo.
    var barKg: Double { activePlace?.barKg ?? 20 }
    var platesKg: [Double] { activePlace?.platesKg ?? [] }

    /// Rango de reps por defecto para la progresión (el primero elegido, o 8-12).
    var defaultRepRange: ClosedRange<Int> {
        switch repRanges.first ?? .r8to12 {
        case .r4to6: 4...6
        case .r6to8: 6...8
        case .r8to12: 8...12
        case .r12to15: 12...15
        case .r15plus: 15...20
        }
    }

    /// Antes de los sitios, la barra y los discos vivían aquí: pasan al gimnasio.
    private struct LegacyPlates: Decodable {
        var barKg: Double?
        var platesKg: [Double]?
    }

    // Decodificación tolerante: un campo nuevo o desconocido no borra el resto.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = TrainingPreferences()
        func v<T: Decodable>(_ k: CodingKeys, _ fallback: T) -> T { (try? c.decodeIfPresent(T.self, forKey: k)) ?? fallback }
        routine = v(.routine, d.routine)
        goal = v(.goal, d.goal)
        weeklySessions = v(.weeklySessions, d.weeklySessions)
        experience = v(.experience, d.experience)
        variety = v(.variety, d.variety)
        durationMin = v(.durationMin, d.durationMin)
        setsPerExercise = v(.setsPerExercise, d.setsPerExercise)
        repRanges = v(.repRanges, d.repRanges)
        repProgression = v(.repProgression, d.repProgression)
        deloadEveryWeeks = (try? c.decodeIfPresent(Int.self, forKey: .deloadEveryWeeks)) ?? nil
        favoriteVariation = v(.favoriteVariation, d.favoriteVariation)
        upcomingWorkouts = v(.upcomingWorkouts, d.upcomingWorkouts)
        queuedExerciseIDs = v(.queuedExerciseIDs, d.queuedExerciseIDs)
        focusedMuscles = v(.focusedMuscles, d.focusedMuscles)
        excludedMuscles = v(.excludedMuscles, d.excludedMuscles)
        injuries = v(.injuries, d.injuries)
        warmup = v(.warmup, d.warmup)
        stretching = v(.stretching, d.stretching)
        supersets = v(.supersets, d.supersets)
        dropsets = v(.dropsets, d.dropsets)
        warmupSets = v(.warmupSets, d.warmupSets)
        restTimer = v(.restTimer, d.restTimer)
        restSeconds = v(.restSeconds, d.restSeconds)
        plateCalculator = v(.plateCalculator, d.plateCalculator)
        if let saved = try? c.decodeIfPresent([GymPlace].self, forKey: .places), !saved.isEmpty {
            places = saved
        } else {
            let legacy = try? LegacyPlates(from: decoder)
            places = [GymPlace.home(), GymPlace.gym(barKg: legacy?.barKg ?? 20,
                                                    platesKg: legacy?.platesKg ?? [25, 20, 15, 10, 5, 2.5, 1.25])]
        }
        activePlaceID = (try? c.decodeIfPresent(UUID.self, forKey: .activePlaceID)) ?? nil
        deloadWeekStart = (try? c.decodeIfPresent(Date.self, forKey: .deloadWeekStart)) ?? nil
        deloadDismissedWeek = (try? c.decodeIfPresent(Date.self, forKey: .deloadDismissedWeek)) ?? nil
    }

    /// Músculos a evitar: los excluidos más los que cargan una zona lesionada.
    var avoidedMuscles: Set<Muscle> {
        Set(excludedMuscles).union(injuries.flatMap(\.muscles))
    }

    /// Motivo para avisar al elegir un ejercicio (nil si no choca con nada).
    /// Solo cuentan los músculos con implicación ≥ 20 %.
    func warning(for involvement: [MuscleShare]) -> String? {
        let hits = involvement.filter { $0.pct >= 20 }.map(\.muscle)
        if let injury = injuries.first(where: { area in hits.contains { area.muscles.contains($0) } }) {
            return "Lesión: \(injury.label.lowercased())"
        }
        if let m = hits.first(where: { excludedMuscles.contains($0) }) {
            return "Excluido: \(m.label.lowercased())"
        }
        return nil
    }
}

// MARK: - Opciones

enum RoutineSplit: String, Codable, CaseIterable, Identifiable {
    case recovery, fullBody, upperLower, pushPullLegs, bodyPart
    var id: String { rawValue }
    var label: String {
        switch self {
        case .recovery: "Rutina de recuperación"
        case .fullBody: "Cuerpo completo"
        case .upperLower: "Torso / pierna"
        case .pushPullLegs: "Empuje / tirón / pierna"
        case .bodyPart: "Por grupos musculares"
        }
    }
    var detail: String {
        switch self {
        case .recovery: "Cada día trabaja los músculos más recuperados."
        case .fullBody: "Todo el cuerpo en cada sesión."
        case .upperLower: "Alterna días de torso y de pierna."
        case .pushPullLegs: "Empuje (pecho, hombro, tríceps), tirón (espalda, bíceps) y pierna."
        case .bodyPart: "Uno o dos grupos por día."
        }
    }
}

enum TrainingGoal: String, Codable, CaseIterable, Identifiable {
    case hypertrophy, recomposition, strength, endurance
    var id: String { rawValue }
    var label: String {
        switch self {
        case .hypertrophy: "Crecer y tonificar músculo"
        case .recomposition: "Recomposición (perder grasa, mantener músculo)"
        case .strength: "Ganar fuerza"
        case .endurance: "Resistencia muscular"
        }
    }
}

enum VarietyLevel: String, Codable, CaseIterable, Identifiable {
    case consistent, balanced, varied
    var id: String { rawValue }
    var label: String {
        switch self {
        case .consistent: "Consistente"
        case .balanced: "Equilibrado"
        case .varied: "Variado"
        }
    }
    var detail: String {
        switch self {
        case .consistent: "Repite los mismos ejercicios para medir la progresión."
        case .balanced: "Mantiene los básicos y rota los accesorios."
        case .varied: "Cambia ejercicios a menudo."
        }
    }
}

enum RepRange: String, Codable, CaseIterable, Identifiable {
    case r4to6, r6to8, r8to12, r12to15, r15plus
    var id: String { rawValue }
    var label: String {
        switch self {
        case .r4to6: "4-6"
        case .r6to8: "6-8"
        case .r8to12: "8-12"
        case .r12to15: "12-15"
        case .r15plus: "15+"
        }
    }
}

enum RepProgression: String, Codable, CaseIterable, Identifiable {
    case same, pyramidUp, pyramidDown
    var id: String { rawValue }
    var label: String {
        switch self {
        case .same: "Iguales"
        case .pyramidUp: "Pirámide ascendente"
        case .pyramidDown: "Pirámide descendente"
        }
    }
    var detail: String {
        switch self {
        case .same: "Mismas repeticiones y peso en todas las series."
        case .pyramidUp: "Sube el peso y baja las repeticiones en cada serie."
        case .pyramidDown: "Empieza pesado y baja el peso subiendo repeticiones."
        }
    }
}

enum FavoriteVariation: String, Codable, CaseIterable, Identifiable {
    case fixed, swapExercises
    var id: String { rawValue }
    var label: String { self == .fixed ? "Estructura fija" : "Variar ejercicios" }
    var detail: String {
        self == .fixed
            ? "Al repetir un favorito, mismos ejercicios y orden."
            : "Mantiene los músculos pero cambia algunos ejercicios."
    }
}

enum InjuryArea: String, Codable, CaseIterable, Identifiable {
    case cuello, hombro, codo, muneca, lumbar, cadera, rodilla, tobillo
    var id: String { rawValue }
    var label: String {
        switch self {
        case .cuello: "Cuello"
        case .hombro: "Hombro"
        case .codo: "Codo"
        case .muneca: "Muñeca"
        case .lumbar: "Zona lumbar"
        case .cadera: "Cadera"
        case .rodilla: "Rodilla"
        case .tobillo: "Tobillo"
        }
    }
    /// Músculos cuyo trabajo carga la zona.
    var muscles: [Muscle] {
        switch self {
        case .cuello: [.cuello, .trapecioSuperior]
        case .hombro: [.deltoideAnterior, .deltoideLateral, .deltoidePosterior, .pechoSuperior]
        case .codo: [.biceps, .braquial, .triceps]
        case .muneca: [.antebrazo]
        case .lumbar: [.erectores]
        case .cadera: [.gluteoMayor, .gluteoMedio, .aductores]
        case .rodilla: [.cuadriceps]
        case .tobillo: [.gemelos, .tibial]
        }
    }
}

// MARK: - Calculadora de discos

enum PlateCalculator {
    /// "20", "2,5", "1,25": sin decimales sobrantes.
    nonisolated static func kg(_ v: Double) -> String {
        v.formatted(.number.precision(.fractionLength(0...2)).grouping(.never)
            .locale(Locale(identifier: "es_ES")))
    }

    /// Discos por lado para `totalKg` con la barra y los discos disponibles
    /// (voraz de mayor a menor). `remainderKg` > 0 si no se puede cuadrar exacto.
    static func perSide(totalKg: Double, barKg: Double, plates: [Double]) -> (plates: [Double], remainderKg: Double)? {
        let side = (totalKg - barKg) / 2
        guard side > 0.001 else { return nil }
        var left = side
        var out: [Double] = []
        for p in plates.filter({ $0 > 0 }).sorted(by: >) {
            while left + 0.0001 >= p { out.append(p); left -= p }
        }
        return (out, (left * 100).rounded() / 100 * 2)
    }
}
