//
//  TrainingModels.swift
//  TrackApp-IOS
//
//  Modelo de datos de la sección Entreno: banco de ejercicios propio (con alias
//  multiidioma y músculos), sesiones y series. El banco empieza VACÍO: el usuario
//  crea cada ejercicio y la IA lo reconoce (nombre canónico + alias + músculos).
//

import Foundation
import SwiftData

// MARK: - Taxonomía

/// Grupos musculares (taxonomía simple: suficiente para contar volumen semanal).
enum MuscleGroup: String, Codable, CaseIterable, Identifiable {
    case pecho, espalda, hombros, biceps, triceps, antebrazos,
         cuadriceps, isquios, gluteos, gemelos, core
    var id: String { rawValue }

    var label: String {
        switch self {
        case .pecho: "Pecho"
        case .espalda: "Espalda"
        case .hombros: "Hombros"
        case .biceps: "Bíceps"
        case .triceps: "Tríceps"
        case .antebrazos: "Antebrazos"
        case .cuadriceps: "Cuádriceps"
        case .isquios: "Isquios"
        case .gluteos: "Glúteos"
        case .gemelos: "Gemelos"
        case .core: "Core"
        }
    }
}

/// Tipo de ejercicio: decide qué campos tiene una serie.
enum ExerciseKind: String, Codable, CaseIterable, Identifiable {
    case pesas        // peso externo × reps
    case calistenia   // corporal: reps (+lastre) o aguante en segundos
    case movilidad    // sin series; duración/zonas a nivel de sesión
    var id: String { rawValue }

    var label: String {
        switch self {
        case .pesas: "Pesas"
        case .calistenia: "Calistenia"
        case .movilidad: "Movilidad"
        }
    }
    var icon: String {
        switch self {
        case .pesas: "dumbbell.fill"
        case .calistenia: "figure.play"
        case .movilidad: "figure.flexibility"
        }
    }
}

/// Tipo de sesión.
enum WorkoutKind: String, Codable, CaseIterable, Identifiable {
    case fuerza, calistenia, movilidad, mixto
    var id: String { rawValue }
    var label: String {
        switch self {
        case .fuerza: "Fuerza"
        case .calistenia: "Calistenia"
        case .movilidad: "Movilidad"
        case .mixto: "Mixto"
        }
    }
}

// MARK: - Banco de ejercicios

@Model
final class GymExercise {
    var id: UUID
    @Attribute(.unique) var name: String     // nombre canónico (español)
    var aliases: [String]                    // otros nombres (cualquier idioma)
    var kindRaw: String
    var primaryMusclesRaw: [String]
    var secondaryMusclesRaw: [String]
    /// Incremento de carga de la máquina/barra (para la progresión, fase 2).
    var incrementKg: Double
    var notes: String?
    var createdAt: Date

    var kind: ExerciseKind {
        get { ExerciseKind(rawValue: kindRaw) ?? .pesas }
        set { kindRaw = newValue.rawValue }
    }
    var primaryMuscles: [MuscleGroup] {
        get { primaryMusclesRaw.compactMap(MuscleGroup.init) }
        set { primaryMusclesRaw = newValue.map(\.rawValue) }
    }
    var secondaryMuscles: [MuscleGroup] {
        get { secondaryMusclesRaw.compactMap(MuscleGroup.init) }
        set { secondaryMusclesRaw = newValue.map(\.rawValue) }
    }

    /// ¿El texto coincide con el nombre o cualquiera de los alias?
    func matches(_ query: String) -> Bool {
        let q = query.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        func norm(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current) }
        if norm(name).contains(q) { return true }
        return aliases.contains { norm($0).contains(q) }
    }

    init(id: UUID = UUID(), name: String, aliases: [String] = [], kind: ExerciseKind = .pesas,
         primaryMuscles: [MuscleGroup] = [], secondaryMuscles: [MuscleGroup] = [],
         incrementKg: Double = 2.5, notes: String? = nil, createdAt: Date = .now) {
        self.id = id
        self.name = name
        self.aliases = aliases
        self.kindRaw = kind.rawValue
        self.primaryMusclesRaw = primaryMuscles.map(\.rawValue)
        self.secondaryMusclesRaw = secondaryMuscles.map(\.rawValue)
        self.incrementKg = incrementKg
        self.notes = notes
        self.createdAt = createdAt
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
    var createdAt: Date

    init(id: UUID = UUID(), exerciseID: UUID, exerciseName: String, order: Int,
         weightKg: Double? = nil, reps: Int? = nil, holdSeconds: Int? = nil,
         rir: Int? = nil, isWarmup: Bool = false, createdAt: Date = .now) {
        self.id = id
        self.exerciseID = exerciseID
        self.exerciseName = exerciseName
        self.order = order
        self.weightKg = weightKg
        self.reps = reps
        self.holdSeconds = holdSeconds
        self.rir = rir
        self.isWarmup = isWarmup
        self.createdAt = createdAt
    }
}
