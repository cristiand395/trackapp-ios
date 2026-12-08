import Foundation
import Observation

@Observable
final class HealthMetricsStore {
    private let service = HealthKitService.shared

    // key YYYY-MM-DD -> metrics
    var days: [String: DayMetrics] = [:]
    /// Pesajes crudos de los últimos 120 días con su instante real. Los usa el
    /// motor de objetivo (su ventana larga es de 84 días); la tendencia de
    /// composición de Ajustes mira solo los últimos 30 (`compositionTrend`).
    var weighIns: [WeighIn] = []
    /// Pesajes del último año, para la composición a largo plazo.
    var weighInHistory: [WeighIn] = []
    /// Composición a 3, 6 y 12 meses, calculada al refrescar: son nueve
    /// pendientes robustas (cuadráticas en pesajes) que Ajustes pintaba en cada tecla.
    var compositionHistory: [CompositionPeriod] = []
    static let engineWeighInDays = 120
    static let historyWeighInDays = 365
    /// Mediciones de cintura (Salud), fuente de la tendencia de cintura.
    var waistSamples: [WaistSample] = []
    /// Lecturas de tensión arterial (Salud), ordenadas ascendente.
    var bloodPressureSamples: [BloodPressureReading] = []
    /// Noches de los últimos 90 días con sus fases (pestaña Sueño), ascendentes,
    /// y sus constantes nocturnas por día.
    var sleepNights: [SleepNight] = []
    var nightVitals: [String: NightVitals] = [:]
    var lastRefreshedAt: Date? = nil

    init() {}

    // MARK: - Authorization & observers
    @MainActor
    func requestAuthorization() async {
        do {
            try await service.requestAuthorization()
            await startObservers()
        } catch {
            print("Health auth error: \(error)")
        }
    }

    @MainActor
    func startObservers() async {
        await service.startObservers { [weak self] in await self?.observerFired() }
    }

    @MainActor
    private func observerFired() async {
        scheduleObserverRefresh()
        await CloudSync.shared.syncDailyTotalsFromObserver()
    }

    @ObservationIgnored private var observerRefresh: Task<Void, Never>?

    /// Los seis observadores avisan a la vez (al registrarse y en cada tanda de
    /// muestras): se agrupan en un solo refresco en vez de seis seguidos.
    @MainActor
    private func scheduleObserverRefresh() {
        observerRefresh?.cancel()
        observerRefresh = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            await refresh()
        }
    }

    // MARK: - Refresh
    @MainActor
    func refresh() async {
        do {
            async let metrics = service.fetchDailyMetrics(daysBack: 90)
            async let weighInsFetch = service.fetchWeighIns(daysBack: Self.historyWeighInDays)
            async let waistFetch = service.fetchWaist(daysBack: 180)
            async let bpFetch = service.fetchBloodPressure(daysBack: 180)
            let (map, fetchedWeighIns, fetchedWaist, fetchedBP) = try await (metrics, weighInsFetch, waistFetch, bpFetch)

            var newDays = self.days
            for (key, m) in map {
                var d = newDays[key] ?? DayMetrics(date: key)
                d.activeKcal = m.active
                d.restingKcal = m.resting
                d.steps = m.steps
                d.sleepMinutes = m.sleepMinutes
                d.sleepSegments = m.sleepSegments
                d.restingHR = m.restingHR
                d.hrvMs = m.hrvMs
                newDays[key] = d
            }
            var cal = Calendar.current; cal.timeZone = .current
            let engineStart = cal.date(byAdding: .day, value: -(Self.engineWeighInDays - 1),
                                       to: cal.startOfDay(for: Date())) ?? .distantPast
            // Solo se asigna lo que cambió: cada asignación repinta todas las
            // vistas que lo leen, y la mayoría de refrescos traen lo mismo.
            if newDays != days { days = newDays }
            if fetchedWeighIns != weighInHistory {
                weighInHistory = fetchedWeighIns
                compositionHistory = CompositionHistoryMath.compute(weighIns: fetchedWeighIns)
            }
            let engineWeighIns = fetchedWeighIns.filter { $0.date >= engineStart }
            if engineWeighIns != weighIns { weighIns = engineWeighIns }
            if fetchedWaist != waistSamples { waistSamples = fetchedWaist }
            if fetchedBP != bloodPressureSamples { bloodPressureSamples = fetchedBP }
            self.lastRefreshedAt = Date()
        } catch {
            print("Health fetch error: \(error)")
        }
        await refreshSleep()
    }

    /// Aparte del resto: si fallan las fases, lo demás de Salud ya se ha cargado.
    @MainActor
    private func refreshSleep() async {
        guard let segments = try? await service.fetchSleepSegments(daysBack: 90) else { return }
        let nights = SleepNightBuilder.nights(from: segments)
        // Las constantes llegan a Salud un rato después de despertar: las tres
        // últimas noches se piden siempre; todas, solo si cambian las noches.
        let changed = nights != sleepNights
        var vitals = changed ? [:] : nightVitals
        vitals.merge(await service.fetchNightVitals(for: changed ? nights : Array(nights.suffix(3)))) { $1 }
        if changed { sleepNights = nights }
        if vitals != nightVitals { nightVitals = vitals }
    }

    // MARK: - Sueño

    func sleepNight(day: String) -> SleepNight? { sleepNights.last { $0.day == day } }

    func sleepScore(day: String) -> SleepScore? {
        sleepNight(day: day).map { SleepScoring.score($0, previous: sleepNights) }
    }

    /// Preparación de hoy: la noche de anoche, las tres últimas y la recuperación.
    func sleepReadiness() -> SleepReadiness {
        let today = DayKey.string(.now)
        let recent = sleepNights.filter { $0.day <= today }
        let lastNight = recent.last { $0.day == today }
        // Solo si anoche tiene el dato: si no, se compararía una noche vieja.
        func deviation(_ value: (NightVitals) -> Double?) -> (delta: Double, pct: Double)? {
            guard let night = lastNight, nightVitals[night.day].flatMap(value) != nil else { return nil }
            return SleepReadinessRules.lastVersusBaseline(recent.compactMap { nightVitals[$0.day].flatMap(value) })
        }
        return SleepReadinessRules.readiness(
            lastScore: lastNight.map { SleepScoring.score($0, previous: sleepNights).total },
            recentAsleepMin: recent.suffix(3).map(\.asleepMin),
            recovery: recoveryInsight(),
            wristTempDeltaC: deviation { $0.wristTempC }?.delta,
            respirationDeltaPct: deviation { $0.respiratoryRate }?.pct)
    }

    // MARK: - Accessors (today)
    func activeKcalToday() -> Int? { days[DayKey.string(.now)]?.activeKcal }
    func stepsToday() -> Int? { days[DayKey.string(.now)]?.steps }
    func sleepMinutesToday() -> Int? { days[DayKey.string(.now)]?.sleepMinutes }
    /// Tramos en que se partió el sueño de hoy (>1 = noche interrumpida y retomada).
    func sleepSegmentsToday() -> Int? { days[DayKey.string(.now)]?.sleepSegments }

    // MARK: - Energy goal helpers (§6.2)
    func avgActiveKcalExcludingToday(lookbackDays: Int = 28) -> Int? {
        var cal = Calendar.current
        cal.timeZone = .current
        let today = cal.startOfDay(for: Date())
        let values: [Int] = (1...lookbackDays).compactMap { offset in
            guard let date = cal.date(byAdding: .day, value: -offset, to: today),
                  let active = days[DayKey.string(date)]?.activeKcal,
                  active > 0 else { return nil }
            return active
        }
        guard values.count >= 7 else { return nil }
        let avg = Double(values.reduce(0, +)) / Double(values.count)
        return Int(avg.rounded())
    }

    func adjustedGoalToday(baseGoalKcal: Int?) -> Int? {
        guard let base = baseGoalKcal else { return nil }
        let activeToday = activeKcalToday() ?? 0
        let avgActive = avgActiveKcalExcludingToday() ?? 0
        let bonus = max(0, activeToday - avgActive)
        return base + bonus
    }

    // MARK: - Weekly balance (§6.3)
    func adjustedGoalForDay(baseGoalKcal: Int?, activeKcal: Int?, avgActive: Int?) -> Int? {
        guard let base = baseGoalKcal else { return nil }
        guard let active = activeKcal, let avg = avgActive else { return base }
        let delta = active - avg
        let clamped = max(-500, min(1000, delta))
        return base + clamped
    }

    func weeklyBalance(baseGoalKcal: Int?, kcalByDay: [String: Int]) -> WeekBalance {
        var wb = WeekBalance()
        let avgActive = avgActiveKcalExcludingToday()
        var cal = Calendar.current
        cal.timeZone = .current
        let today = cal.startOfDay(for: Date())

        var sum = 0
        var loggedDays = 0
        var balances: [DayBalance] = []

        for i in (1...7).reversed() { // de hace 7 días a ayer
            guard let date = cal.date(byAdding: .day, value: -i, to: today) else { continue }
            let key = DayKey.string(date)
            let wIndex = weekdayIndex(for: date)
            let active = self.days[key]?.activeKcal
            let goal = adjustedGoalForDay(baseGoalKcal: baseGoalKcal, activeKcal: active, avgActive: avgActive)
            if let intake = kcalByDay[key], let goal {
                let net = goal - intake
                sum += net
                loggedDays += 1
                balances.append(DayBalance(weekdayIndex: wIndex, net: net))
            } else {
                balances.append(DayBalance(weekdayIndex: wIndex, net: nil))
            }
        }

        wb.net = loggedDays > 0 ? sum : nil
        wb.loggedDays = loggedDays
        wb.totalDays = 7

        if baseGoalKcal == nil || loggedDays < 3 { wb.status = .insufficient }
        else if let net = wb.net, net < -1000 { wb.status = .over }
        else if let net = wb.net, net > 1000 { wb.status = .under }
        else { wb.status = .onTrack }

        wb.days = balances
        return wb
    }

    private func weekdayIndex(for date: Date) -> Int {
        // 0 = domingo ... 6 = sábado
        let wd = Calendar.current.component(.weekday, from: date) // 1=domingo
        return wd - 1
    }

    // MARK: - Composición (§6.5 / §12.1)

    /// Últimos dos pesajes (para deltas de composición en Ajustes).
    var latestWeighIn: WeighIn? { weighIns.last }
    /// Último pesaje de un día anterior: la grasa se empareja por día, así que dos
    /// pesajes del mismo día comparten %grasa y darían un delta falso de 0.
    var previousWeighIn: WeighIn? {
        guard let l = latestWeighIn else { return nil }
        return weighIns.last { !Calendar.current.isDate($0.date, inSameDayAs: l.date) }
    }

    /// Tendencia de peso/composición de los últimos 30 días.
    func compositionTrend() -> CompositionTrend {
        var cal = Calendar.current; cal.timeZone = .current
        let start = cal.date(byAdding: .day, value: -29, to: cal.startOfDay(for: Date())) ?? .distantPast
        return WeightTrendMath.compute(weighIns: weighIns.filter { $0.date >= start })
    }

    // MARK: - Medias 7 días (§11.2)

    func avgSteps7d() -> Int? { avg7d(\.steps) }
    /// Pasos por día (YYYY-MM-DD), solo días con dato.
    var stepsByDay: [String: Int] {
        days.compactMapValues { d in d.steps.flatMap { $0 > 0 ? $0 : nil } }
    }
    func avgActiveKcal7d() -> Int? { avg7d(\.activeKcal) }

    /// Media de sueño de una ventana de días hacia atrás, y cuántas noches la
    /// sostienen. `endDaysAgo` = 0 termina hoy; 14 termina hace dos semanas.
    func sleepAverage(windowDays: Int, endDaysAgo: Int = 0) -> (minutes: Int, nights: Int)? {
        var cal = Calendar.current
        cal.timeZone = .current
        let today = cal.startOfDay(for: Date())
        var total = 0, nights = 0
        for offset in endDaysAgo..<(endDaysAgo + windowDays) {
            guard let day = cal.date(byAdding: .day, value: -offset, to: today) else { continue }
            if let m = days[DayKey.string(day)]?.sleepMinutes, m > 0 {
                total += m
                nights += 1
            }
        }
        guard nights >= 3 else { return nil }   // menos de 3 noches no es una media
        return (total / nights, nights)
    }

    /// Análisis de sueño de las últimas `windowDays` noches (factor de composición).
    func sleepInsight(windowDays: Int = 7) -> SleepInsight {
        var cal = Calendar.current
        cal.timeZone = .current
        let today = cal.startOfDay(for: Date())
        var nights: [Int] = []
        for i in 0..<windowDays {
            guard let d = cal.date(byAdding: .day, value: -i, to: today) else { continue }
            if let m = days[DayKey.string(d)]?.sleepMinutes, m > 0 { nights.append(m) }
        }
        return SleepAnalytics.compute(nights: nights, lastNight: sleepMinutesToday())
    }

    /// Recuperación autonómica: pulso en reposo y HRV, valor reciente vs línea base.
    func recoveryInsight(windowDays: Int = 14) -> RecoveryInsight {
        var cal = Calendar.current
        cal.timeZone = .current
        let today = cal.startOfDay(for: Date())
        var hr: [(date: Date, value: Double)] = []
        var hrv: [(date: Date, value: Double)] = []
        for i in 0..<windowDays {
            guard let d = cal.date(byAdding: .day, value: -i, to: today) else { continue }
            let m = days[DayKey.string(d)]
            if let v = m?.restingHR { hr.append((d, Double(v))) }
            if let v = m?.hrvMs { hrv.append((d, v)) }
        }
        return RecoveryAnalytics.compute(restingHR: hr, hrv: hrv)
    }

    /// Media de los últimos 7 días (hoy incluido) que tienen dato.
    private func avg7d(_ keyPath: KeyPath<DayMetrics, Int?>) -> Int? {
        var cal = Calendar.current
        cal.timeZone = .current
        let today = cal.startOfDay(for: Date())
        let values: [Int] = (0..<7).compactMap { i in
            guard let d = cal.date(byAdding: .day, value: -i, to: today) else { return nil }
            return days[DayKey.string(d)]?[keyPath: keyPath]
        }
        guard !values.isEmpty else { return nil }
        return Int((Double(values.reduce(0, +)) / Double(values.count)).rounded())
    }

    // MARK: - TDEE (§12.3)

    /// TDEE de sensores = media de (activa + reposo) de días completos recientes.
    /// Excluye hoy y los ceros sintéticos de días con sueño/pasos pero sin energía.
    func averageTDEE(lookbackDays: Int = 28) -> Int? {
        var cal = Calendar.current
        cal.timeZone = .current
        let today = cal.startOfDay(for: Date())
        let totals: [Int] = (1...lookbackDays).compactMap { offset in
            guard let date = cal.date(byAdding: .day, value: -offset, to: today),
                  let d = days[DayKey.string(date)],
                  let a = d.activeKcal, let r = d.restingKcal,
                  a > 0, r > 0 else { return nil }
            return a + r
        }
        guard totals.count >= 7 else { return nil }
        return Int((Double(totals.reduce(0, +)) / Double(totals.count)).rounded())
    }

    /// Energía diaria (reposo/activa) de los últimos `count` días con datos, ascendente.
    func dailyEnergyLast(_ count: Int = 30) -> [(date: Date, resting: Int, active: Int)] {
        var cal = Calendar.current
        cal.timeZone = .current
        let today = cal.startOfDay(for: Date())
        return (1...count).reversed().compactMap { i in
            guard let date = cal.date(byAdding: .day, value: -i, to: today) else { return nil }
            let key = DayKey.string(date)
            guard let d = days[key], let r = d.restingKcal, let a = d.activeKcal,
                  r > 0, a > 0 else { return nil }
            return (date: date, resting: r, active: a)
        }
    }
}
