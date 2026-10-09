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
    static let engineWeighInDays = 120
    static let historyWeighInDays = 365
    /// Mediciones de cintura (Salud), fuente de la tendencia de cintura.
    var waistSamples: [WaistSample] = []
    /// Lecturas de tensión arterial (Salud), ordenadas ascendente.
    var bloodPressureSamples: [BloodPressureReading] = []
    var lastRefreshedAt: Date? = nil
    private(set) var isAuthorized: Bool = false

    init() {}

    // MARK: - Authorization & observers
    @MainActor
    func requestAuthorization() async {
        do {
            try await service.requestAuthorization()
            self.isAuthorized = true
            await startObservers()
        } catch {
            self.isAuthorized = false
            print("Health auth error: \(error)")
        }
    }

    @MainActor
    func startObservers() async {
        await service.startObservers { [weak self] in
            Task { @MainActor in
                await self?.refresh()
            }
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
            // Peso/grasa: último pesaje de cada día.
            var cal = Calendar.current; cal.timeZone = .current
            let engineStart = cal.date(byAdding: .day, value: -(Self.engineWeighInDays - 1),
                                       to: cal.startOfDay(for: Date())) ?? .distantPast
            for wi in fetchedWeighIns where wi.date >= engineStart {
                let key = dayKeyFromDate(wi.date)
                var d = newDays[key] ?? DayMetrics(date: key)
                d.weightKg = wi.weightKg
                if let fat = wi.bodyFatPct { d.bodyFatPct = fat }
                newDays[key] = d
            }
            self.days = newDays
            self.weighInHistory = fetchedWeighIns
            self.weighIns = fetchedWeighIns.filter { $0.date >= engineStart }
            self.waistSamples = fetchedWaist
            self.bloodPressureSamples = fetchedBP
            self.lastRefreshedAt = Date()
        } catch {
            print("Health fetch error: \(error)")
        }
    }

    func refreshOnForeground() async {
        await refresh()
    }

    // MARK: - Accessors (today)
    func todayKey() -> String {
        let df = DateFormatter()
        df.calendar = Calendar.current
        df.timeZone = .current
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"
        return df.string(from: Date())
    }

    func activeKcalToday() -> Int? { days[todayKey()]?.activeKcal }
    func stepsToday() -> Int? { days[todayKey()]?.steps }
    func sleepMinutesToday() -> Int? { days[todayKey()]?.sleepMinutes }
    /// Tramos en que se partió el sueño de hoy (>1 = noche interrumpida y retomada).
    func sleepSegmentsToday() -> Int? { days[todayKey()]?.sleepSegments }

    // MARK: - Energy goal helpers (§6.2)
    func avgActiveKcalExcludingToday(lookbackDays: Int = 28) -> Int? {
        var cal = Calendar.current
        cal.timeZone = .current
        let today = cal.startOfDay(for: Date())
        let values: [Int] = (1...lookbackDays).compactMap { offset in
            guard let date = cal.date(byAdding: .day, value: -offset, to: today),
                  let active = days[dayKeyFromDate(date)]?.activeKcal,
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

    func remainingKcalToday(baseGoalKcal: Int?, eatenKcal: Int) -> Int? {
        guard let adjusted = adjustedGoalToday(baseGoalKcal: baseGoalKcal) else { return nil }
        return adjusted - eatenKcal
    }

    // MARK: - Weekly balance (§6.3)
    func last7CompleteDaysKeys() -> [String] {
        var cal = Calendar.current
        cal.timeZone = .current
        let today = cal.startOfDay(for: Date())
        var keys: [String] = []
        for i in (1...7).reversed() { // 7 days ago ... 1 day ago
            if let d = cal.date(byAdding: .day, value: -i, to: today) {
                keys.append(dayKeyFromDate(d))
            }
        }
        return keys
    }

    private func dayKeyFromDate(_ date: Date) -> String {
        let df = DateFormatter()
        df.calendar = Calendar.current
        df.timeZone = .current
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"
        return df.string(from: date)
    }

    func adjustedGoalForDay(baseGoalKcal: Int?, activeKcal: Int?, avgActive: Int?) -> Int? {
        guard let base = baseGoalKcal else { return nil }
        guard let active = activeKcal, let avg = avgActive else { return base }
        let delta = active - avg
        let clamped = max(-500, min(1000, delta))
        return base + clamped
    }

    func weeklyBalance(baseGoalKcal: Int?, kcalByDay: [String: Int]) -> WeekBalance {
        var wb = WeekBalance()
        let keys = last7CompleteDaysKeys()
        let avgActive = avgActiveKcalExcludingToday()

        var sum = 0
        var loggedDays = 0
        var balances: [DayBalance] = []
        var weekdayNet: Int = 0
        var weekendNet: Int = 0

        let df = DateFormatter()
        df.calendar = Calendar.current
        df.timeZone = .current
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"

        for key in keys {
            let date = df.date(from: key) ?? Date()
            let wIndex = weekdayIndex(for: date)
            let active = self.days[key]?.activeKcal
            let goal = adjustedGoalForDay(baseGoalKcal: baseGoalKcal, activeKcal: active, avgActive: avgActive)
            if let intake = kcalByDay[key], let goal {
                let net = goal - intake
                sum += net
                loggedDays += 1
                if wIndex >= 1 && wIndex <= 5 { weekdayNet += net } else { weekendNet += net }
                balances.append(DayBalance(weekdayIndex: wIndex, net: net))
            } else {
                balances.append(DayBalance(weekdayIndex: wIndex, net: nil))
            }
        }

        wb.net = loggedDays > 0 ? sum : nil
        wb.loggedDays = loggedDays
        wb.totalDays = 7
        wb.weekdayNet = loggedDays > 0 ? weekdayNet : nil
        wb.weekendNet = loggedDays > 0 ? weekendNet : nil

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
    var previousWeighIn: WeighIn? { weighIns.count >= 2 ? weighIns[weighIns.count - 2] : nil }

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
            if let m = days[dayKeyFromDate(day)]?.sleepMinutes, m > 0 {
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
            if let m = days[dayKeyFromDate(d)]?.sleepMinutes, m > 0 { nights.append(m) }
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
            let m = days[dayKeyFromDate(d)]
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
            return days[dayKeyFromDate(d)]?[keyPath: keyPath]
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
                  let d = days[dayKeyFromDate(date)],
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
            let key = dayKeyFromDate(date)
            guard let d = days[key], let r = d.restingKcal, let a = d.activeKcal,
                  r > 0, a > 0 else { return nil }
            return (date: date, resting: r, active: a)
        }
    }
}
