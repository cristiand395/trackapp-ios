//
//  WorkoutDraft.swift
//  TrackApp-IOS
//
//  Borrador editable de sesión de entreno: convergen el resumen por texto (IA),
//  el registro manual y "repetir último". Al guardar crea Workout + series y los
//  ejercicios nuevos del banco.
//

import Foundation
import Observation
import SwiftData

struct DraftSet: Identifiable, Equatable {
    var id = UUID()
    var reps: Int?
    var weightKg: Double?
    var holdSeconds: Int?
    var isWarmup = false
}

struct DraftExercise: Identifiable, Equatable {
    var id = UUID()
    var name: String
    var kind: ExerciseKind
    var primary: [MuscleGroup]
    var secondary: [MuscleGroup]
    /// Alias propuestos (solo relevantes si el ejercicio es nuevo).
    var aliases: [String] = []
    /// id del ejercicio del banco si ya existe; nil = se creará al guardar.
    var bankID: UUID?
    var sets: [DraftSet]
}

@Observable
final class WorkoutDraft: Identifiable {
    let id = UUID()
    var name: String
    var kind: WorkoutKind
    var date: Date
    var durationMin: Int?
    var intensity: String?
    var areas: [String]
    var notes: String = ""
    var entries: [DraftExercise]

    init(name: String = "Entreno", kind: WorkoutKind = .fuerza, date: Date = .now,
         durationMin: Int? = nil, intensity: String? = nil, areas: [String] = [],
         entries: [DraftExercise] = []) {
        self.name = name
        self.kind = kind
        self.date = date
        self.durationMin = durationMin
        self.intensity = intensity
        self.areas = areas
        self.entries = entries
    }

    var canSave: Bool {
        !entries.isEmpty || kind == .movilidad
    }

    /// Nº de ejercicios que se crearán en el banco al guardar.
    var newExerciseCount: Int { entries.filter { $0.bankID == nil }.count }

    // MARK: - Guardado

    /// Crea los ejercicios nuevos, la sesión y sus series. Devuelve el Workout.
    @MainActor
    @discardableResult
    func save(context: ModelContext) throws -> Workout {
        let workout = Workout(date: date, name: name.isEmpty ? kind.label : name, kind: kind,
                              durationMin: durationMin, intensity: intensity, areas: areas,
                              notes: notes.isEmpty ? nil : notes)
        context.insert(workout)

        var order = 0
        for entry in entries {
            // Resolver o crear el ejercicio del banco.
            let exercise: GymExercise
            if let bankID = entry.bankID,
               let existing = try context.fetch(FetchDescriptor<GymExercise>(
                   predicate: #Predicate { $0.id == bankID })).first {
                exercise = existing
            } else if let byName = try Self.find(name: entry.name, context: context) {
                exercise = byName
            } else {
                let created = GymExercise(name: entry.name, aliases: entry.aliases, kind: entry.kind,
                                          primaryMuscles: entry.primary,
                                          secondaryMuscles: entry.secondary)
                context.insert(created)
                exercise = created
            }
            for s in entry.sets {
                let row = WorkoutSetEntry(exerciseID: exercise.id, exerciseName: exercise.name,
                                          order: order, weightKg: s.weightKg, reps: s.reps,
                                          holdSeconds: s.holdSeconds, isWarmup: s.isWarmup)
                row.workout = workout
                context.insert(row)
                order += 1
            }
        }
        try context.save()
        return workout
    }

    /// Busca en el banco por nombre canónico o alias (sin tildes ni mayúsculas).
    static func find(name: String, context: ModelContext) throws -> GymExercise? {
        let all = try context.fetch(FetchDescriptor<GymExercise>())
        let norm = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        return all.first {
            $0.name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current) == norm
        } ?? all.first { $0.matches(name) }
    }

    // MARK: - Constructores

    /// Desde el parseo de Gemini, cruzando con el banco actual.
    @MainActor
    static func fromParse(_ parse: GeminiClient.WorkoutParse, context: ModelContext) -> WorkoutDraft {
        var entries: [DraftExercise] = []
        for ex in parse.exercises ?? [] {
            let matchedName = ex.matched ?? ex.name
            let bank = (try? find(name: matchedName, context: context)) ?? nil
            let sets = ex.sets.map { s in
                DraftSet(reps: s.reps, weightKg: s.weight_kg,
                         holdSeconds: s.hold_seconds, isWarmup: s.warmup ?? false)
            }
            entries.append(DraftExercise(
                name: bank?.name ?? ex.name.capitalizedFirst,
                kind: bank?.kind ?? ExerciseKind(rawValue: ex.kind ?? "") ?? .pesas,
                primary: bank?.primaryMuscles ?? (ex.primary ?? []).compactMap(MuscleGroup.init),
                secondary: bank?.secondaryMuscles ?? (ex.secondary ?? []).compactMap(MuscleGroup.init),
                bankID: bank?.id,
                sets: sets.isEmpty ? [DraftSet()] : sets))
        }
        return WorkoutDraft(
            name: parse.name ?? "Entreno",
            kind: WorkoutKind(rawValue: parse.kind ?? "") ?? (entries.isEmpty ? .movilidad : .fuerza),
            durationMin: parse.duration_min,
            intensity: parse.intensity,
            areas: parse.areas ?? [],
            entries: entries)
    }

    /// Copia de una sesión guardada, con fecha de hoy ("repetir último").
    @MainActor
    static func repeating(_ workout: Workout, context: ModelContext) -> WorkoutDraft {
        // Agrupar series por ejercicio conservando el orden.
        var groups: [(exerciseID: UUID, name: String, sets: [WorkoutSetEntry])] = []
        for s in workout.sets.sorted(by: { $0.order < $1.order }) {
            if let i = groups.firstIndex(where: { $0.exerciseID == s.exerciseID }) {
                groups[i].sets.append(s)
            } else {
                groups.append((s.exerciseID, s.exerciseName, [s]))
            }
        }
        let entries: [DraftExercise] = groups.map { g in
            let bankID = g.exerciseID
            let bank = (try? context.fetch(FetchDescriptor<GymExercise>(
                predicate: #Predicate { $0.id == bankID })).first) ?? nil
            return DraftExercise(
                name: g.name,
                kind: bank?.kind ?? .pesas,
                primary: bank?.primaryMuscles ?? [],
                secondary: bank?.secondaryMuscles ?? [],
                bankID: bank?.id,
                sets: g.sets.map { DraftSet(reps: $0.reps, weightKg: $0.weightKg,
                                            holdSeconds: $0.holdSeconds, isWarmup: $0.isWarmup) })
        }
        return WorkoutDraft(name: workout.name, kind: workout.kind, date: .now,
                            durationMin: workout.durationMin, intensity: workout.intensity,
                            areas: workout.areas, entries: entries)
    }
}
