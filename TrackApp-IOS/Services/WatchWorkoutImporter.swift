//
//  WatchWorkoutImporter.swift
//  TrackApp-IOS
//
//  Trae a Entreno las sesiones que registra el Apple Watch (fuerza, HIIT,
//  core, movilidad): fecha, duración, kcal activas y pulso. El reloj no sabe
//  qué ejercicios ni qué pesos se hicieron; esas series se pueden añadir
//  después y se guardan dentro de la misma sesión (ver WorkoutDraft.save).
//
//  Caminar, correr o ir en bici no se importan como sesiones de Entreno: ya
//  cuentan en los pasos y la energía activa, y van en la exportación de datos.
//

import Foundation
import HealthKit
import SwiftData

enum WatchWorkoutImporter {
    private static let lastSyncKey = "watchWorkouts.lastSync"
    private static let deletedKey = "watchWorkouts.deletedIDs"
    /// Primera vez: medio año de historial. Después, solo lo reciente.
    static let initialDaysBack = 180
    static let recentDaysBack = 21
    /// Una sesión apuntada en la app a menos de esto de un entreno del reloj es la misma.
    static let mergeWindow: TimeInterval = 3 * 3600

    /// Tipo de Entreno y nombre para un tipo de entreno del reloj; nil si no es
    /// una sesión de gimnasio (cardio, deportes…).
    static func mapping(for type: HKWorkoutActivityType) -> (kind: WorkoutKind, name: String)? {
        switch type {
        case .traditionalStrengthTraining: (.fuerza, "Fuerza")
        case .functionalStrengthTraining: (.fuerza, "Fuerza funcional")
        case .highIntensityIntervalTraining: (.mixto, "HIIT")
        case .crossTraining: (.mixto, "CrossFit")
        case .mixedCardio: (.mixto, "Circuito")
        case .coreTraining: (.calistenia, "Core")
        case .gymnastics: (.calistenia, "Calistenia")
        case .flexibility, .yoga, .pilates, .cooldown, .preparationAndRecovery, .mindAndBody:
            (.movilidad, "Movilidad")
        default: nil
        }
    }

    /// Nombre legible de cualquier tipo de entreno (para la exportación).
    static func name(for type: HKWorkoutActivityType) -> String {
        if let map = mapping(for: type) { return map.name }
        switch type {
        case .walking: return "Caminar"
        case .running: return "Correr"
        case .cycling: return "Bici"
        case .hiking: return "Senderismo"
        case .swimming: return "Natación"
        case .elliptical: return "Elíptica"
        case .rowing: return "Remo"
        case .stairClimbing, .stairs, .stepTraining: return "Escaleras"
        default: return "Otro (\(type.rawValue))"
        }
    }

    /// No volver a importar una sesión del reloj que se borró a mano en la app.
    static func forget(_ healthKitID: UUID) {
        var ids = UserDefaults.standard.stringArray(forKey: deletedKey) ?? []
        ids.append(healthKitID.uuidString)
        UserDefaults.standard.set(ids, forKey: deletedKey)
    }

    @MainActor
    static func sync(context: ModelContext) async {
        let firstRun = UserDefaults.standard.object(forKey: lastSyncKey) == nil
        guard let samples = try? await HealthKitService.shared.fetchWorkouts(
            daysBack: firstRun ? initialDaysBack : recentDaysBack) else { return }

        let existing = (try? context.fetch(FetchDescriptor<Workout>())) ?? []
        let deleted = Set(UserDefaults.standard.stringArray(forKey: deletedKey) ?? [])
        var known = Set(existing.compactMap(\.healthKitID))
        var changed = false

        for sample in samples where !known.contains(sample.id) && !deleted.contains(sample.id.uuidString) {
            guard let map = mapping(for: sample.activityType) else { continue }
            // Si ya se apuntó en la app, se completa esa sesión con los datos del reloj.
            let match = existing
                .filter { !$0.isFromWatch && abs($0.date.timeIntervalSince(sample.start)) <= mergeWindow
                          && Calendar.current.isDate($0.date, inSameDayAs: sample.start) }
                .min { abs($0.date.timeIntervalSince(sample.start)) < abs($1.date.timeIntervalSince(sample.start)) }
            let workout: Workout
            if let match {
                workout = match
                if workout.durationMin == nil { workout.durationMin = sample.durationMin }
            } else {
                workout = Workout(date: sample.start, name: map.name, kind: map.kind,
                                  durationMin: sample.durationMin)
                context.insert(workout)
            }
            workout.healthKitID = sample.id
            workout.activeKcal = sample.activeKcal
            workout.avgHeartRate = sample.avgHeartRate
            workout.maxHeartRate = sample.maxHeartRate
            workout.watchActivity = map.name
            known.insert(sample.id)
            changed = true
        }
        if changed { try? context.save() }
        UserDefaults.standard.set(Date(), forKey: lastSyncKey)
    }
}
