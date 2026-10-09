import Foundation
import HealthKit

final class HealthKitService {
    private var observerQueries: [HKObserverQuery] = []

    static let shared = HealthKitService()
    private let healthStore = HKHealthStore()

    private init() {}

    // Types we read
    private var activeEnergyType: HKQuantityType { HKQuantityType(.activeEnergyBurned) }
    private var basalEnergyType: HKQuantityType { HKQuantityType(.basalEnergyBurned) }
    private var stepsType: HKQuantityType { HKQuantityType(.stepCount) }
    private var restingHRType: HKQuantityType { HKQuantityType(.restingHeartRate) }
    private var hrvType: HKQuantityType { HKQuantityType(.heartRateVariabilitySDNN) }
    private var heartRateType: HKQuantityType { HKQuantityType(.heartRate) }
    private var sleepType: HKCategoryType { HKCategoryType(.sleepAnalysis) }
    private var bodyMassType: HKQuantityType { HKQuantityType(.bodyMass) }
    private var bodyFatType: HKQuantityType { HKQuantityType(.bodyFatPercentage) }
    private var waistType: HKQuantityType { HKQuantityType(.waistCircumference) }
    private var cmUnit: HKUnit { .meterUnit(with: .centi) }
    private var systolicType: HKQuantityType { HKQuantityType(.bloodPressureSystolic) }
    private var diastolicType: HKQuantityType { HKQuantityType(.bloodPressureDiastolic) }
    private var bloodPressureType: HKCorrelationType { HKCorrelationType(.bloodPressure) }
    private var mmHg: HKUnit { .millimeterOfMercury() }
    // Nutrición (escritura) — §2/§13.
    private var dietaryEnergyType: HKQuantityType { HKQuantityType(.dietaryEnergyConsumed) }
    private var dietaryProteinType: HKQuantityType { HKQuantityType(.dietaryProtein) }
    private var dietaryCarbsType: HKQuantityType { HKQuantityType(.dietaryCarbohydrates) }
    private var dietaryFatType: HKQuantityType { HKQuantityType(.dietaryFatTotal) }
    private var dietaryFiberType: HKQuantityType { HKQuantityType(.dietaryFiber) }

    func requestAuthorization() async throws {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let toShare: Set<HKSampleType> = [dietaryEnergyType, dietaryProteinType, dietaryCarbsType, dietaryFatType, dietaryFiberType,
                                          waistType, systolicType, diastolicType]
        let toRead: Set<HKObjectType> = [activeEnergyType, basalEnergyType, stepsType, sleepType,
                                         restingHRType, hrvType, heartRateType, HKObjectType.workoutType(),
                                         bodyMassType, bodyFatType, waistType, systolicType, diastolicType]
        try await healthStore.requestAuthorization(toShare: toShare, read: toRead)
    }

    // MARK: - Escritura de nutrición (§13)

    /// Serializa escrituras/borrados de nutrición en orden FIFO: sin esto, guardar
    /// una comida y borrarla al instante puede ejecutar el borrado ANTES de que la
    /// escritura termine, dejando muestras huérfanas en Salud.
    private actor NutritionQueue {
        private var last: Task<Void, Never>?
        func run(_ op: @escaping @Sendable () async -> Void) async {
            let previous = last
            let task = Task {
                await previous?.value
                await op()
            }
            last = task
            await task.value
        }
    }
    private let nutritionQueue = NutritionQueue()

    /// Guarda kcal/proteína/carbs/grasa de una comida en Salud, etiquetadas con el
    /// id del FoodLog (para poder borrarlas luego). Silencioso si no hay permiso.
    func saveNutrition(foodLogID: UUID, loggedAt: Date, kcal: Int,
                       proteinG: Double, carbsG: Double, fatG: Double, fiberG: Double = 0) async {
        await nutritionQueue.run { [self] in
            await performSaveNutrition(foodLogID: foodLogID, loggedAt: loggedAt, kcal: kcal,
                                       proteinG: proteinG, carbsG: carbsG, fatG: fatG, fiberG: fiberG)
        }
    }

    /// Borra de Salud las muestras de nutrición asociadas a un FoodLog.
    func deleteNutrition(foodLogID: UUID) async {
        await nutritionQueue.run { [self] in
            await performDeleteNutrition(foodLogID: foodLogID)
        }
    }

    private func performSaveNutrition(foodLogID: UUID, loggedAt: Date, kcal: Int,
                                      proteinG: Double, carbsG: Double, fatG: Double, fiberG: Double) async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let metadata = [HKMetadataKeyExternalUUID: foodLogID.uuidString]

        func sample(_ type: HKQuantityType, _ unit: HKUnit, _ value: Double) -> HKQuantitySample? {
            guard value > 0 else { return nil }
            return HKQuantitySample(type: type, quantity: HKQuantity(unit: unit, doubleValue: value),
                                    start: loggedAt, end: loggedAt, metadata: metadata)
        }
        let samples = [
            sample(dietaryEnergyType, .kilocalorie(), Double(kcal)),
            sample(dietaryProteinType, .gram(), proteinG),
            sample(dietaryCarbsType, .gram(), carbsG),
            sample(dietaryFatType, .gram(), fatG),
            sample(dietaryFiberType, .gram(), fiberG)
        ].compactMap { $0 }
        guard !samples.isEmpty else { return }
        do { try await healthStore.save(samples) }
        catch { print("HealthKit nutrition save error: \(error)") }
    }

    private func performDeleteNutrition(foodLogID: UUID) async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let predicate = HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeyExternalUUID,
                                                    allowedValues: [foodLogID.uuidString])
        for type in [dietaryEnergyType, dietaryProteinType, dietaryCarbsType, dietaryFatType, dietaryFiberType] {
            do { try await healthStore.deleteObjects(of: type, predicate: predicate) }
            catch { /* sin permiso o sin muestras: ignorar */ }
        }
    }

    // MARK: - Body composition (§5.1 / §6.5)

    /// Muestra puntual de una métrica con su instante real (`endDate`).
    struct Sample: Sendable { let date: Date; let value: Double }

    /// Pesajes con %grasa emparejada por día (§6.5). Ordenados ascendente por instante.
    func fetchWeighIns(daysBack: Int = 30) async throws -> [WeighIn] {
        var calendar = Calendar.current
        calendar.timeZone = .current
        let now = Date()
        let startOfToday = calendar.startOfDay(for: now)
        guard let startDate = calendar.date(byAdding: .day, value: -daysBack + 1, to: startOfToday) else { return [] }

        async let weights = fetchSamples(for: bodyMassType, unit: .gramUnit(with: .kilo), startDate: startDate, endDate: now)
        async let fats = fetchSamples(for: bodyFatType, unit: .percent(), startDate: startDate, endDate: now)
        let (weightSamples, fatSamples) = try await (weights, fats)

        // Emparejar %grasa al pesaje del mismo día (la báscula suele registrar ambos juntos).
        var fatByDay: [String: Double] = [:]
        for f in fatSamples { fatByDay[Self.dayKey(f.date, calendar: calendar)] = f.value * 100 }

        return weightSamples
            .map { WeighIn(date: $0.date, weightKg: $0.value,
                           bodyFatPct: fatByDay[Self.dayKey($0.date, calendar: calendar)]) }
            .sorted { $0.date < $1.date }
    }

    // MARK: - Cintura (lectura/escritura en Salud, bidireccional)

    func fetchWaist(daysBack: Int = 180) async throws -> [WaistSample] {
        var cal = Calendar.current; cal.timeZone = .current
        let now = Date()
        guard let start = cal.date(byAdding: .day, value: -daysBack, to: cal.startOfDay(for: now)) else { return [] }
        return try await withCheckedThrowingContinuation { continuation in
            let predicate = HKQuery.predicateForSamples(withStart: start, end: now)
            let sort = [NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: true)]
            let query = HKSampleQuery(sampleType: waistType, predicate: predicate,
                                      limit: HKObjectQueryNoLimit, sortDescriptors: sort) { [cmUnit] _, samples, error in
                if let error { continuation.resume(throwing: error); return }
                let out = (samples as? [HKQuantitySample])?.map {
                    WaistSample(id: $0.uuid, date: $0.endDate, cm: $0.quantity.doubleValue(for: cmUnit))
                } ?? []
                continuation.resume(returning: out)
            }
            self.healthStore.execute(query)
        }
    }

    func saveWaist(cm: Double, date: Date) async throws {
        let sample = HKQuantitySample(type: waistType,
                                      quantity: HKQuantity(unit: cmUnit, doubleValue: cm),
                                      start: date, end: date)
        try await healthStore.save(sample)
    }

    func deleteWaist(id: UUID) async {
        let predicate = HKQuery.predicateForObjects(with: [id])
        do { try await healthStore.deleteObjects(of: waistType, predicate: predicate) }
        catch { print("Waist delete error: \(error)") }
    }

    // MARK: - Tensión arterial (correlación de Salud)

    func fetchBloodPressure(daysBack: Int = 180) async throws -> [BloodPressureReading] {
        var cal = Calendar.current; cal.timeZone = .current
        let now = Date()
        guard let start = cal.date(byAdding: .day, value: -daysBack, to: cal.startOfDay(for: now)) else { return [] }
        return try await withCheckedThrowingContinuation { continuation in
            let predicate = HKQuery.predicateForSamples(withStart: start, end: now)
            let sort = [NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: true)]
            let query = HKSampleQuery(sampleType: bloodPressureType, predicate: predicate,
                                      limit: HKObjectQueryNoLimit, sortDescriptors: sort) { [systolicType, diastolicType, mmHg] _, samples, error in
                if let error { continuation.resume(throwing: error); return }
                let out: [BloodPressureReading] = (samples as? [HKCorrelation])?.compactMap { corr in
                    guard let sys = corr.objects(for: systolicType).first as? HKQuantitySample,
                          let dia = corr.objects(for: diastolicType).first as? HKQuantitySample else { return nil }
                    return BloodPressureReading(
                        id: corr.uuid, date: corr.endDate,
                        systolic: Int(sys.quantity.doubleValue(for: mmHg).rounded()),
                        diastolic: Int(dia.quantity.doubleValue(for: mmHg).rounded()))
                } ?? []
                continuation.resume(returning: out)
            }
            self.healthStore.execute(query)
        }
    }

    func saveBloodPressure(systolic: Int, diastolic: Int, date: Date) async throws {
        let sys = HKQuantitySample(type: systolicType, quantity: HKQuantity(unit: mmHg, doubleValue: Double(systolic)), start: date, end: date)
        let dia = HKQuantitySample(type: diastolicType, quantity: HKQuantity(unit: mmHg, doubleValue: Double(diastolic)), start: date, end: date)
        let correlation = HKCorrelation(type: bloodPressureType, start: date, end: date, objects: [sys, dia])
        try await healthStore.save(correlation)
    }

    func deleteBloodPressure(id: UUID) async {
        let predicate = HKQuery.predicateForObjects(with: [id])
        do { try await healthStore.deleteObjects(of: bloodPressureType, predicate: predicate) }
        catch { print("BP delete error: \(error)") }
    }

    /// Todas las muestras de un tipo en el rango, ordenadas ascendente.
    private func fetchSamples(for type: HKQuantityType, unit: HKUnit, startDate: Date, endDate: Date) async throws -> [Sample] {
        try await withCheckedThrowingContinuation { continuation in
            let predicate = HKQuery.predicateForSamples(withStart: startDate, end: endDate)
            let sort = [NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: true)]
            let query = HKSampleQuery(sampleType: type, predicate: predicate,
                                      limit: HKObjectQueryNoLimit, sortDescriptors: sort) { _, samples, error in
                if let error { continuation.resume(throwing: error); return }
                let out = (samples as? [HKQuantitySample])?.map {
                    Sample(date: $0.endDate, value: $0.quantity.doubleValue(for: unit))
                } ?? []
                continuation.resume(returning: out)
            }
            self.healthStore.execute(query)
        }
    }

    /// Métrica diaria agregada de HealthKit.
    /// Sueño de una noche: minutos totales y en cuántos tramos se durmieron
    /// (una noche partida y retomada suma, y se puede mostrar "N tramos").
    struct SleepDay: Sendable { var minutes: Int; var segments: Int }

    struct DailyMetric { var active: Int; var resting: Int; var steps: Int; var sleepMinutes: Int; var sleepSegments: Int; var restingHR: Int?; var hrvMs: Double? }

    // Composite: map YYYY-MM-DD -> DailyMetric
    func fetchDailyMetrics(daysBack: Int = 90) async throws -> [String: DailyMetric] {
        async let energy = fetchDailyEnergy(daysBack: daysBack)
        async let steps = fetchDailySteps(daysBack: daysBack)
        async let sleep = fetchSleepMinutes(daysBack: daysBack)
        async let restHR = fetchDailyAverage(for: restingHRType, unit: HKUnit.count().unitDivided(by: .minute()), daysBack: daysBack)
        async let hrv = fetchDailyAverage(for: hrvType, unit: HKUnit.secondUnit(with: .milli), daysBack: daysBack)
        let (energyMap, stepsMap, sleepMap, hrMap, hrvMap) = try await (energy, steps, sleep, restHR, hrv)
        var out: [String: DailyMetric] = [:]
        let keys = Set(energyMap.keys).union(stepsMap.keys).union(sleepMap.keys).union(hrMap.keys).union(hrvMap.keys)
        for k in keys {
            let e = energyMap[k] ?? (active: 0, resting: 0)
            out[k] = DailyMetric(active: e.active, resting: e.resting,
                                 steps: stepsMap[k] ?? 0,
                                 sleepMinutes: sleepMap[k]?.minutes ?? 0,
                                 sleepSegments: sleepMap[k]?.segments ?? 0,
                                 restingHR: hrMap[k].map { Int($0.rounded()) },
                                 hrvMs: hrvMap[k].map { ($0 * 10).rounded() / 10 })
        }
        return out
    }

    // Energy (active + basal)
    func fetchDailyEnergy(daysBack: Int = 90) async throws -> [String: (active: Int, resting: Int)] {
        let now = Date()
        var calendar = Calendar.current
        calendar.timeZone = .current
        let startOfToday = calendar.startOfDay(for: now)
        guard let startDate = calendar.date(byAdding: .day, value: -daysBack+1, to: startOfToday) else { return [:] }

        async let active = fetchDailySum(for: activeEnergyType, unit: .kilocalorie(), startDate: startDate, endDate: now)
        async let basal = fetchDailySum(for: basalEnergyType, unit: .kilocalorie(), startDate: startDate, endDate: now)
        let (activeMap, basalMap) = try await (active, basal)

        var result: [String: (active: Int, resting: Int)] = [:]
        let keys = Set(activeMap.keys).union(basalMap.keys)
        for key in keys {
            let a = activeMap[key] ?? 0
            let b = basalMap[key] ?? 0
            result[key] = (a, b)
        }
        return result
    }

    // Steps
    func fetchDailySteps(daysBack: Int = 90) async throws -> [String: Int] {
        let now = Date()
        var calendar = Calendar.current
        calendar.timeZone = .current
        let startOfToday = calendar.startOfDay(for: now)
        guard let startDate = calendar.date(byAdding: .day, value: -daysBack+1, to: startOfToday) else { return [:] }
        return try await fetchDailySum(for: stepsType, unit: .count(), startDate: startDate, endDate: now)
    }

    // Sleep minutes attributed to the day of endDate
    func fetchSleepMinutes(daysBack: Int = 90) async throws -> [String: SleepDay] {
        let now = Date()
        var calendar = Calendar.current
        calendar.timeZone = .current
        let startOfToday = calendar.startOfDay(for: now)
        guard let startDate = calendar.date(byAdding: .day, value: -daysBack, to: startOfToday) else { return [:] }

        return try await withCheckedThrowingContinuation { continuation in
            let predicate = HKQuery.predicateForSamples(withStart: startDate, end: now)
            let query = HKSampleQuery(sampleType: sleepType, predicate: predicate, limit: HKObjectQueryNoLimit, sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: true)]) { [calendar] _, samples, error in
                if let error = error {
                    continuation.resume(throwing: error)
                    return
                }
                let categorySamples = (samples as? [HKCategorySample]) ?? []
                let asleepValues = Set(HKCategoryValueSleepAnalysis.allAsleepValues.map { $0.rawValue })
                let inBedValue = HKCategoryValueSleepAnalysis.inBed.rawValue

                // TODOS los tramos cuentan, venga de la fuente que venga: "dormido"
                // (reloj) y "en la cama" (Mi Fitness) van al mismo saco. Antes se
                // descartaba el "en la cama" entero de un día si existía cualquier
                // tramo de "dormido": con dos fuentes registrando a la vez, una noche
                // completa se quedaba en las pocas horas de la fuente parcial.
                let intervals = categorySamples
                    .filter { asleepValues.contains($0.value) || $0.value == inBedValue }
                    .map { (start: $0.startDate, end: $0.endDate) }
                    .sorted { $0.start < $1.start }

                // Se fusionan los solapes (lo que registran dos dispositivos a la vez
                // no se cuenta dos veces) y se SUMAN los tramos separados: una noche
                // interrumpida y retomada es la suma de lo dormido, no el último trozo.
                var merged: [(start: Date, end: Date)] = []
                for interval in intervals {
                    if let last = merged.last, interval.start <= last.end {
                        merged[merged.count - 1].end = max(last.end, interval.end)
                    } else {
                        merged.append(interval)
                    }
                }

                var out: [String: SleepDay] = [:]
                for (start, end) in merged {
                    let minutes = Int((end.timeIntervalSince(start) / 60.0).rounded())
                    // Micro-despertares troceados en minutos sueltos: ruido, no sueño.
                    guard minutes >= 5 else { continue }
                    let key = Self.dayKey(end, calendar: calendar)
                    var day = out[key] ?? SleepDay(minutes: 0, segments: 0)
                    day.minutes += minutes
                    day.segments += 1
                    out[key] = day
                }
                continuation.resume(returning: out)
            }
            self.healthStore.execute(query)
        }
    }

    /// Media diaria de una métrica discreta (pulso en reposo, HRV). Solo días con dato.
    func fetchDailyAverage(for type: HKQuantityType, unit: HKUnit, daysBack: Int) async throws -> [String: Double] {
        let now = Date()
        var calendar = Calendar.current
        calendar.timeZone = .current
        let startOfToday = calendar.startOfDay(for: now)
        guard let startDate = calendar.date(byAdding: .day, value: -daysBack + 1, to: startOfToday) else { return [:] }

        return try await withCheckedThrowingContinuation { continuation in
            let anchorDate = calendar.startOfDay(for: startDate)
            var interval = DateComponents(); interval.day = 1
            let predicate = HKQuery.predicateForSamples(withStart: startDate, end: now)
            let query = HKStatisticsCollectionQuery(quantityType: type, quantitySamplePredicate: predicate,
                                                    options: .discreteAverage, anchorDate: anchorDate,
                                                    intervalComponents: interval)
            query.initialResultsHandler = { [calendar] _, collection, error in
                if let error = error { continuation.resume(throwing: error); return }
                var out: [String: Double] = [:]
                collection?.enumerateStatistics(from: startDate, to: now) { stats, _ in
                    if let avg = stats.averageQuantity() {
                        out[Self.dayKey(stats.startDate, calendar: calendar)] = avg.doubleValue(for: unit)
                    }
                }
                continuation.resume(returning: out)
            }
            self.healthStore.execute(query)
        }
    }

    private func fetchDailySum(for type: HKQuantityType, unit: HKUnit, startDate: Date, endDate: Date) async throws -> [String: Int] {
        return try await withCheckedThrowingContinuation { continuation in
            var calendar = Calendar.current
            calendar.timeZone = .current
            let anchorDate = calendar.startOfDay(for: startDate)
            var interval = DateComponents()
            interval.day = 1

            let predicate = HKQuery.predicateForSamples(withStart: startDate, end: endDate)
            let query = HKStatisticsCollectionQuery(quantityType: type, quantitySamplePredicate: predicate, options: .cumulativeSum, anchorDate: anchorDate, intervalComponents: interval)
            query.initialResultsHandler = { _, collection, error in
                if let error = error {
                    continuation.resume(throwing: error)
                    return
                }
                var out: [String: Int] = [:]
                collection?.enumerateStatistics(from: startDate, to: endDate) { stats, _ in
                    if let sum = stats.sumQuantity() {
                        let value = sum.doubleValue(for: unit)
                        let rounded = Int(value.rounded())
                        let key = Self.dayKey(stats.startDate, calendar: calendar)
                        out[key] = rounded
                    }
                }
                continuation.resume(returning: out)
            }
            self.healthStore.execute(query)
        }
    }

    private static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let df = DateFormatter()
        df.calendar = calendar
        df.timeZone = .current
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"
        return df.string(from: date)
    }

    // MARK: - Entrenos (Apple Watch)

    /// Entreno registrado en Salud (normalmente por el Apple Watch).
    struct WorkoutSample: Sendable {
        let id: UUID
        let activityType: HKWorkoutActivityType
        let start: Date
        let end: Date
        let durationMin: Int
        let activeKcal: Int?
        let avgHeartRate: Int?
        let maxHeartRate: Int?
        let sourceName: String
    }

    /// Entrenos de los últimos `daysBack` días, ascendentes, con energía y pulso.
    func fetchWorkouts(daysBack: Int) async throws -> [WorkoutSample] {
        var cal = Calendar.current; cal.timeZone = .current
        let now = Date()
        guard let start = cal.date(byAdding: .day, value: -daysBack, to: cal.startOfDay(for: now)) else { return [] }
        return try await withCheckedThrowingContinuation { continuation in
            let predicate = HKQuery.predicateForSamples(withStart: start, end: now)
            let sort = [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]
            let query = HKSampleQuery(sampleType: HKObjectType.workoutType(), predicate: predicate,
                                      limit: HKObjectQueryNoLimit, sortDescriptors: sort) { [activeEnergyType, heartRateType] _, samples, error in
                if let error { continuation.resume(throwing: error); return }
                let bpm = HKUnit.count().unitDivided(by: .minute())
                let out: [WorkoutSample] = (samples as? [HKWorkout])?.map { w -> WorkoutSample in
                    let energy = w.statistics(for: activeEnergyType)?.sumQuantity()?.doubleValue(for: .kilocalorie())
                    let hr = w.statistics(for: heartRateType)
                    return WorkoutSample(
                        id: w.uuid, activityType: w.workoutActivityType,
                        start: w.startDate, end: w.endDate,
                        durationMin: Int((w.duration / 60).rounded()),
                        activeKcal: energy.map { Int($0.rounded()) },
                        avgHeartRate: hr?.averageQuantity().map { Int($0.doubleValue(for: bpm).rounded()) },
                        maxHeartRate: hr?.maximumQuantity().map { Int($0.doubleValue(for: bpm).rounded()) },
                        sourceName: w.sourceRevision.source.name)
                } ?? []
                continuation.resume(returning: out)
            }
            self.healthStore.execute(query)
        }
    }

    // MARK: - Observers
    func startObservers(updateHandler: @escaping @Sendable () -> Void) async {
        // Energy types
        await addObserver(for: activeEnergyType, frequency: .hourly, updateHandler: updateHandler)
        await addObserver(for: basalEnergyType, frequency: .hourly, updateHandler: updateHandler)
        // Steps
        await addObserver(for: stepsType, frequency: .hourly, updateHandler: updateHandler)
        // Sleep (immediate)
        await addObserver(for: sleepType, frequency: .immediate, updateHandler: updateHandler)
        // Body composition (immediate)
        await addObserver(for: bodyMassType, frequency: .immediate, updateHandler: updateHandler)
        await addObserver(for: bodyFatType, frequency: .immediate, updateHandler: updateHandler)
    }

    private func addObserver(for type: HKObjectType, frequency: HKUpdateFrequency, updateHandler: @escaping @Sendable () -> Void) async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let query = HKObserverQuery(sampleType: type as! HKSampleType, predicate: nil) { _, _, error in
            if let error = error {
                print("Observer error: \(error)")
            }
            updateHandler()
        }
        healthStore.execute(query)
        observerQueries.append(query)
        do {
            try await healthStore.enableBackgroundDelivery(for: type, frequency: frequency)
        } catch {
            // Background delivery may fail if entitlement isn't present; log and continue.
            print("Background delivery not enabled for \(type): \(error)")
        }
    }
}
