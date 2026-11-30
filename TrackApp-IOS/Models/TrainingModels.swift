//
//  TrainingModels.swift
//  TrackApp-IOS
//
//  Modelo de datos de la sección Entreno: banco de ejercicios (alias multiidioma,
//  equipo, implicación % por músculo, técnica), sesiones y series (con tempo y
//  modo excéntrico). Los tipos puros viven en ExerciseTaxonomy.swift.
//

import Foundation
import SwiftData

/// Tipo de sesión.
enum WorkoutKind: String, Codable, CaseIterable, Identifiable {
    case fuerza, calistenia, movilidad, mixto
    /// Sacar el RM (series de 1-3 reps al 70-100 %): cuenta para récords, no para la progresión.
    case marcas
    var id: String { rawValue }
    var label: String {
        switch self {
        case .fuerza: "Fuerza"
        case .calistenia: "Calistenia"
        case .movilidad: "Movilidad"
        case .mixto: "Mixto"
        case .marcas: "Toma de marcas"
        }
    }
}

// MARK: - Banco de ejercicios

@Model
final class GymExercise {
    var id: UUID
    @Attribute(.unique) var name: String     // nombre canónico (español)
    var aliases: [String]                    // otros nombres (cualquier idioma, jerga de gym)
    var kindRaw: String
    /// Implicación por músculo: listas paralelas (token de `Muscle`, %). Suman 100.
    var involvementMusclesRaw: [String] = []
    var involvementPcts: [Int] = []
    /// Equipo principal y extras (ej. press banca: barra con discos + banco).
    var equipmentRaw: String = Equipment.otro.rawValue
    var extraEquipmentRaw: [String] = []
    /// Familia de variantes (ej. "Press banca" agrupa barra y mancuernas).
    var family: String?
    var isCompound: Bool = true
    var levelRaw: String?
    /// Técnica paso a paso y consejos/errores comunes (español).
    var instructions: [String] = []
    var tips: [String] = []
    /// Id estable del banco precargado; nil = creado por el usuario.
    var seedID: String?
    /// true si el usuario lo editó: el seeder ya no lo sobrescribe.
    var userEdited: Bool = false
    /// Reservado para el video/animación propio del ejercicio (fase posterior).
    var mediaID: String?
    /// Incremento de carga de la máquina/barra (para la progresión, fase 2).
    var incrementKg: Double
    var notes: String?
    var createdAt: Date

    var kind: ExerciseKind {
        get { ExerciseKind(rawValue: kindRaw) ?? .pesas }
        set { kindRaw = newValue.rawValue }
    }
    var equipment: Equipment {
        get { Equipment(rawValue: equipmentRaw) ?? .otro }
        set { equipmentRaw = newValue.rawValue }
    }
    var extraEquipment: [Equipment] {
        get { extraEquipmentRaw.compactMap(Equipment.init) }
        set { extraEquipmentRaw = newValue.map(\.rawValue) }
    }
    var level: ExerciseLevel? {
        get { levelRaw.flatMap(ExerciseLevel.init) }
        set { levelRaw = newValue?.rawValue }
    }
    /// Implicación ordenada de mayor a menor.
    var involvement: [MuscleShare] {
        get {
            zip(involvementMusclesRaw, involvementPcts)
                .compactMap { raw, pct in Muscle(rawValue: raw).map { MuscleShare(muscle: $0, pct: pct) } }
                .sorted { $0.pct > $1.pct }
        }
        set {
            let clean = newValue.normalized()
            involvementMusclesRaw = clean.map(\.muscle.rawValue)
            involvementPcts = clean.map(\.pct)
        }
    }
    var primaryMuscles: [Muscle] { involvement.primary }

    init(id: UUID = UUID(), name: String, aliases: [String] = [], kind: ExerciseKind = .pesas,
         involvement: [MuscleShare] = [], equipment: Equipment = .otro,
         extraEquipment: [Equipment] = [], family: String? = nil, isCompound: Bool = true,
         level: ExerciseLevel? = nil, instructions: [String] = [], tips: [String] = [],
         seedID: String? = nil, incrementKg: Double = 2.5, notes: String? = nil,
         createdAt: Date = .now) {
        self.id = id
        self.name = name
        self.aliases = aliases
        self.kindRaw = kind.rawValue
        let clean = involvement.normalized()
        self.involvementMusclesRaw = clean.map(\.muscle.rawValue)
        self.involvementPcts = clean.map(\.pct)
        self.equipmentRaw = equipment.rawValue
        self.extraEquipmentRaw = extraEquipment.map(\.rawValue)
        self.family = family
        self.isCompound = isCompound
        self.levelRaw = level?.rawValue
        self.instructions = instructions
        self.tips = tips
        self.seedID = seedID
        self.incrementKg = incrementKg
        self.notes = notes
        self.createdAt = createdAt
    }
}

extension GymExercise {
    var searchEntry: ExerciseSearch.Entry<PersistentIdentifier> {
        ExerciseSearch.Entry(id: persistentModelID, name: name, aliases: aliases)
    }

    /// Ejercicios ordenados por relevancia (consulta vacía = todos, sin reordenar).
    static func search(_ query: String, in exercises: [GymExercise]) -> [GymExercise] {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return exercises }
        let byID = Dictionary(exercises.map { ($0.persistentModelID, $0) }, uniquingKeysWith: { a, _ in a })
        return ExerciseSearch.rank(query, in: exercises.map(\.searchEntry)).compactMap { byID[$0.id] }
    }

    /// Parecidos razonables (todas las palabras encajan, aunque con errores) para
    /// preguntar "¿es este?" antes de crear un duplicado.
    static func candidates(for query: String, in exercises: [GymExercise], limit: Int = 3) -> [GymExercise] {
        let byID = Dictionary(exercises.map { ($0.persistentModelID, $0) }, uniquingKeysWith: { a, _ in a })
        return ExerciseSearch.rank(query, in: exercises.map(\.searchEntry))
            .filter { $0.score >= ExerciseSearch.Score.allTokens }
            .prefix(limit)
            .compactMap { byID[$0.id] }
    }

    /// Añade un alias si no es ya el nombre o un alias (sin tildes ni mayúsculas).
    func learnAlias(_ alias: String) {
        let trimmed = alias.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let key = SeedExercise.key(trimmed)
        guard key != SeedExercise.key(name), !aliases.contains(where: { SeedExercise.key($0) == key }) else { return }
        aliases.append(trimmed)
    }

    /// Lista "canónico — alias" para dar contexto del banco a la IA.
    static func promptList(_ exercises: [GymExercise]) -> [String] {
        exercises.map { ex in
            ex.aliases.isEmpty ? ex.name : "\(ex.name) — \(ex.aliases.prefix(6).joined(separator: ", "))"
        }
    }

    /// Mejor coincidencia si es fiable (nombre/alias casi exacto), para reutilizar
    /// un ejercicio existente sin preguntar.
    static func strongMatch(_ query: String, in exercises: [GymExercise]) -> GymExercise? {
        guard let hit = ExerciseSearch.rank(query, in: exercises.map(\.searchEntry)).first,
              hit.score >= ExerciseSearch.Score.strong else { return nil }
        return exercises.first { $0.persistentModelID == hit.id }
    }
}

// MARK: - Sesión

@Model
final class Workout {
    var id: UUID
    #Index<Workout>([\.date])
    var date: Date
    var name: String
    var kindRaw: String
    var durationMin: Int?
    /// Intensidad subjetiva (movilidad): suave / media / fuerte.
    var intensity: String?
    /// Zonas trabajadas (movilidad).
    var areas: [String]
    var notes: String?
    var createdAt: Date
    @Relationship(deleteRule: .cascade, inverse: \WorkoutSetEntry.workout)
    var sets: [WorkoutSetEntry] = []

    // Datos del Apple Watch (nil en sesiones registradas solo en la app).
    /// UUID del entreno de Salud (HKWorkout) del que viene o con el que se fusionó.
    var healthKitID: UUID?
    var activeKcal: Int?
    var avgHeartRate: Int?
    var maxHeartRate: Int?
    /// Tipo que marcó el reloj ("Fuerza tradicional", "HIIT"…).
    var watchActivity: String?
    /// Resultados de la clase (AMRAP, por tiempo…) como JSON de `[ClassResult]`.
    var classResultsData: Data?

    var isFromWatch: Bool { healthKitID != nil }

    var classResults: [ClassResult] {
        get { ClassResult.decode(classResultsData) }
        set { classResultsData = ClassResult.encode(newValue) }
    }

    var kind: WorkoutKind {
        get { WorkoutKind(rawValue: kindRaw) ?? .fuerza }
        set { kindRaw = newValue.rawValue }
    }

    init(id: UUID = UUID(), date: Date = .now, name: String, kind: WorkoutKind,
         durationMin: Int? = nil, intensity: String? = nil, areas: [String] = [],
         notes: String? = nil, createdAt: Date = .now) {
        self.id = id
        self.date = date
        self.name = name
        self.kindRaw = kind.rawValue
        self.durationMin = durationMin
        self.intensity = intensity
        self.areas = areas
        self.notes = notes
        self.createdAt = createdAt
    }
}

/// Una serie. Referencia al ejercicio por id + nombre desnormalizado (borrar un
/// ejercicio del banco no rompe el historial).
@Model
final class WorkoutSetEntry {
    var id: UUID
    var workout: Workout?
    var exerciseID: UUID
    var exerciseName: String
    var order: Int
    var weightKg: Double?     // peso externo o lastre (nil = solo corporal)
    var reps: Int?
    var holdSeconds: Int?     // isométricos (colgadas, L-sit, vertical…)
    var rir: Int?             // reps en reserva (opcional)
    var isWarmup: Bool
    /// Tempo por repetición (bajada-pausa-subida-pausa, s). nil = no registrado.
    var tempoEccentric: Int?
    var tempoPauseBottom: Int?
    var tempoConcentric: Int?
    var tempoPauseTop: Int?
    /// Énfasis excéntrico (`EccentricMode`).
    var eccentricModeRaw: String = EccentricMode.normal.rawValue
    /// Superserie: series con el mismo grupo se hacen alternadas por rondas.
    var supersetGroup: String?
    /// Descanso previsto entre rondas de la superserie (s).
    var plannedRestSeconds: Int?
    /// Descanso real tomado después de esta serie (s): cronometrado o escrito a mano.
    var restSeconds: Int?
    /// Método de la serie (`SetStyle`): escalera, pirámide, rest-pause, drop. nil = normal.
    var setStyleRaw: String?
    var createdAt: Date

    var setStyle: SetStyle {
        get { setStyleRaw.flatMap(SetStyle.init(rawValue:)) ?? .normal }
        set { setStyleRaw = newValue == .normal ? nil : newValue.rawValue }
    }

    var tempo: Tempo? {
        get {
            guard let e = tempoEccentric, let pb = tempoPauseBottom,
                  let c = tempoConcentric, let pt = tempoPauseTop else { return nil }
            return Tempo(eccentric: e, pauseBottom: pb, concentric: c, pauseTop: pt)
        }
        set {
            tempoEccentric = newValue?.eccentric
            tempoPauseBottom = newValue?.pauseBottom
            tempoConcentric = newValue?.concentric
            tempoPauseTop = newValue?.pauseTop
        }
    }
    var eccentricMode: EccentricMode {
        get { EccentricMode(rawValue: eccentricModeRaw) ?? .normal }
        set { eccentricModeRaw = newValue.rawValue }
    }
    /// Tiempo bajo tensión (s) si hay tempo y reps.
    var timeUnderTension: Int? {
        guard let tempo, let reps else { return nil }
        return tempo.timeUnderTension(reps: reps)
    }

    init(id: UUID = UUID(), exerciseID: UUID, exerciseName: String, order: Int,
         weightKg: Double? = nil, reps: Int? = nil, holdSeconds: Int? = nil,
         rir: Int? = nil, isWarmup: Bool = false, tempo: Tempo? = nil,
         eccentricMode: EccentricMode = .normal, createdAt: Date = .now) {
        self.id = id
        self.exerciseID = exerciseID
        self.exerciseName = exerciseName
        self.order = order
        self.weightKg = weightKg
        self.reps = reps
        self.holdSeconds = holdSeconds
        self.rir = rir
        self.isWarmup = isWarmup
        self.tempoEccentric = tempo?.eccentric
        self.tempoPauseBottom = tempo?.pauseBottom
        self.tempoConcentric = tempo?.concentric
        self.tempoPauseTop = tempo?.pauseTop
        self.eccentricModeRaw = eccentricMode.rawValue
        self.createdAt = createdAt
    }
}
