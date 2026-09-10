import Foundation

@main
struct GoalMathRegression {
    static func main() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = calendar.date(from: DateComponents(
            year: 2026, month: 9, day: 9, hour: 12
        ))!

        func date(daysAgo: Int) -> Date {
            calendar.date(byAdding: .day, value: -daysAgo, to: now)!
        }
        func key(daysAgo: Int) -> String {
            let formatter = DateFormatter()
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd"
            return formatter.string(from: date(daysAgo: daysAgo))
        }
        func require(_ condition: @autoclosure () -> Bool, _ message: String) {
            guard condition() else {
                fputs("FAIL: \(message)\n", stderr)
                exit(1)
            }
        }

        // 11 días dispersos no pueden producir un supuesto "mantenimiento real".
        var incomplete: [String: Int] = [:]
        for offset in stride(from: 1, through: 21, by: 2) {
            incomplete[key(daysAgo: offset)] = 2_200
        }
        let longWeights = (1...22).map {
            WeighIn(date: date(daysAgo: 23 - $0), weightKg: 65, bodyFatPct: 17)
        }
        require(AdaptiveMaintenance.estimate(
            kcalByDay: incomplete, weighIns: longWeights, now: now
        ) == nil, "una cobertura 11/21 debe rechazarse")

        // El día actual parcial no entra en el promedio.
        var complete: [String: Int] = [:]
        for offset in 1...22 { complete[key(daysAgo: offset)] = 2_200 }
        complete[key(daysAgo: 0)] = 500
        let stableWeights = [22, 19, 16, 13, 10, 7, 1].map {
            WeighIn(date: date(daysAgo: $0), weightKg: 65.85, bodyFatPct: 17.1)
        }
        let stable = AdaptiveMaintenance.estimate(
            kcalByDay: complete, weighIns: stableWeights, now: now
        )
        require(stable?.avgIntakeKcal == 2_200, "hoy parcial alteró la ingesta media")
        require(stable?.maintenanceKcal == 2_200, "peso estable debe conservar la ingesta como mantenimiento")

        // El ritmo objetivo se convierte una sola vez en balance energético.
        let target = AdaptiveGoal.compute(
            maintenanceKcal: 2_000, weightKg: 65.85, goalWeightKg: 70,
            waistCmPerWeek: nil, now: now)
        require(target.balanceKcal == 217, "el superávit esperado es 217 kcal, no 67")
        require(target.kcal == 2_217, "objetivo = mantenimiento + un único balance")
        require(target.kcal >= target.maintenanceKcal, "un objetivo de subida no puede quedar bajo mantenimiento")

        // Incluso con cobertura completa, un adaptativo inferior al BMR se descarta.
        let risingWeights = [22, 19, 16, 13, 10, 7, 1].map { offset in
            let chronologicalDays = Double(22 - offset)
            return WeighIn(date: date(daysAgo: offset),
                           weightKg: 65 + chronologicalDays * 0.11,
                           bodyFatPct: 17.1)
        }
        let latest = risingWeights.last!.weightKg
        let resolved = MaintenanceResolver.resolve(
            weightKg: latest, fatPct: 17.1,
            kcalByDay: complete, weighIns: risingWeights,
            healthTDEE: 1_900, now: now)
        require(resolved?.source == .healthKit, "un adaptativo bajo el BMR debe caer al respaldo de Salud")
        require(resolved?.kcal == 1_900, "el respaldo de Salud no se seleccionó")
        require((resolved?.kcal ?? 0) >= (resolved?.bmr ?? .max), "TDEE publicado por debajo del BMR")

        print("GoalMathRegression: 8 comprobaciones superadas")
    }
}
