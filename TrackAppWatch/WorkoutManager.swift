//
//  WorkoutManager.swift
//  TrackAppWatch
//
//  Sesión de entreno de HealthKit en el reloj: pulso y kcal en directo, cuenta
//  para los anillos y al terminar guarda en Salud un entreno de «Fuerza
//  tradicional». Salud no guarda ejercicios ni series: esos van al iPhone.
//

import Foundation
import HealthKit
import Observation

@Observable
final class WorkoutManager: NSObject {
    @ObservationIgnored let healthStore = HKHealthStore()
    @ObservationIgnored private var session: HKWorkoutSession?
    @ObservationIgnored private var builder: HKLiveWorkoutBuilder?

    private(set) var heartRate: Int?
    private(set) var avgHeartRate: Int?
    private(set) var maxHeartRate: Int?
    private(set) var activeKcal: Int = 0
    private(set) var isPaused = false
    private(set) var startDate: Date?
    var error: String?

    func requestAuthorization() async {
        let share: Set<HKSampleType> = [HKObjectType.workoutType(), HKQuantityType(.activeEnergyBurned)]
        let read: Set<HKObjectType> = [HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned),
                                       HKObjectType.workoutType()]
        do {
            try await healthStore.requestAuthorization(toShare: share, read: read)
        } catch {
            self.error = "Sin permiso de Salud: \(error.localizedDescription)"
        }
    }

    func start() async {
        guard session == nil else { return }
        let config = HKWorkoutConfiguration()
        config.activityType = .traditionalStrengthTraining
        config.locationType = .indoor
        do {
            let session = try HKWorkoutSession(healthStore: healthStore, configuration: config)
            let builder = session.associatedWorkoutBuilder()
            builder.dataSource = HKLiveWorkoutDataSource(healthStore: healthStore, workoutConfiguration: config)
            session.delegate = self
            builder.delegate = self
            self.session = session
            self.builder = builder
            let start = Date()
            session.startActivity(with: start)
            try await builder.beginCollection(at: start)
            startDate = start
        } catch {
            self.error = "No se pudo empezar el entreno: \(error.localizedDescription)"
            if startDate == nil { startDate = .now }
        }
    }

    func togglePause() {
        guard let session else { return }
        if isPaused { session.resume() } else { session.pause() }
    }

    /// Tiempo en marcha (sin las pausas).
    func elapsed(at date: Date) -> TimeInterval {
        if let builder { return builder.elapsedTime(at: date) }
        return startDate.map { date.timeIntervalSince($0) } ?? 0
    }

    /// Termina la sesión y la guarda en Salud. nil si no se pudo guardar.
    func finish() async -> HKWorkout? {
        guard let session, let builder else { return nil }
        session.end()
        defer { self.session = nil; self.builder = nil }
        do {
            try await builder.endCollection(at: .now)
            return try await builder.finishWorkout()
        } catch {
            self.error = "No se pudo guardar en Salud: \(error.localizedDescription)"
            return nil
        }
    }

    func discard() {
        session?.end()
        builder?.discardWorkout()
        session = nil
        builder = nil
    }
}

extension WorkoutManager: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState, date: Date) {
        Task { @MainActor in self.isPaused = toState == .paused }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        let message = error.localizedDescription
        Task { @MainActor in self.error = message }
    }
}

extension WorkoutManager: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let bpm = HKUnit.count().unitDivided(by: .minute())
        let hr = workoutBuilder.statistics(for: HKQuantityType(.heartRate))
        let now = hr?.mostRecentQuantity()?.doubleValue(for: bpm)
        let avg = hr?.averageQuantity()?.doubleValue(for: bpm)
        let max = hr?.maximumQuantity()?.doubleValue(for: bpm)
        let kcal = workoutBuilder.statistics(for: HKQuantityType(.activeEnergyBurned))?
            .sumQuantity()?.doubleValue(for: .kilocalorie())
        Task { @MainActor in
            if let now { self.heartRate = Int(now.rounded()) }
            if let avg { self.avgHeartRate = Int(avg.rounded()) }
            if let max { self.maxHeartRate = Int(max.rounded()) }
            if let kcal { self.activeKcal = Int(kcal.rounded()) }
        }
    }
}
