//
//  GoalReplay.swift
//  TrackApp-IOS tools
//
//  Reproduce el motor de objetivo sobre el histórico real exportado por la app
//  (trackapp-export.json): para cada lunes, qué mantenimiento y qué objetivo
//  habría calculado la app con los datos que tenía ese día. Usa el código de
//  Domain/ tal cual, con las mismas ventanas que HealthMetricsStore y
//  FoodTotalsStore (pesajes 120 días, cintura 180, comidas 90, TDEE de Salud 28).
//
//  Uso: tools/replay-goal.sh [export.json] [semanas]
//

import Foundation

struct Export: Decodable {
    var exportedAt: Date
    var timeZone: String
    var profile: Profile?
    var health: Health?
    var foodLogs: [Food]
    var incompleteDays: [String]?

    struct Profile: Decodable {
        var goalWeightKg: Double?
        var goalDate: Date?
        var heightCm: Double?
        var neckCm: Double?
    }
    struct Health: Decodable {
        var daily: [Day]
        var weighIns: [Weigh]
        var waist: [Waist]
    }
    struct Day: Decodable {
        var date: String
        var steps: Int?
        var activeKcal: Int?
        var restingKcal: Int?
    }
    struct Weigh: Decodable { var date: Date; var weightKg: Double; var bodyFatPct: Double? }
    struct Waist: Decodable { var date: Date; var cm: Double }
    struct Food: Decodable { var loggedAt: Date; var kcal: Int }
}

@main
struct GoalReplay {
    static func main() throws {
        let args = CommandLine.arguments
        let path = args.count > 1 ? args[1] : NSString(string: "~/TrackAppData/latest/export.json").expandingTildeInPath
        let weeks = args.count > 2 ? Int(args[2]) ?? 12 : 12

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let export = try decoder.decode(Export.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
        // El motor usa Calendar.current: los días tienen que ser los del iPhone.
        if let tz = TimeZone(identifier: export.timeZone) { NSTimeZone.default = tz }

        var cal = Calendar.current
        cal.timeZone = .current
        let df = DateFormatter()
        df.calendar = cal; df.timeZone = .current
        df.locale = Locale(identifier: "en_US_POSIX"); df.dateFormat = "yyyy-MM-dd"
        func key(_ d: Date) -> String { df.string(from: d) }
        func daysBefore(_ n: Int, _ d: Date) -> Date { cal.date(byAdding: .day, value: -n, to: cal.startOfDay(for: d))! }

        var kcalAll: [String: Int] = [:]
        for f in export.foodLogs { kcalAll[key(f.loggedAt), default: 0] += f.kcal }
        // Igual que FoodTotalsStore: los días marcados como incompletos no cuentan.
        for day in export.incompleteDays ?? [] { kcalAll[day] = nil }
        let daily = Dictionary(uniqueKeysWithValues: (export.health?.daily ?? []).map { ($0.date, $0) })
        let weighAll = (export.health?.weighIns ?? []).map { WeighIn(date: $0.date, weightKg: $0.weightKg, bodyFatPct: $0.bodyFatPct) }
        let waistAll = (export.health?.waist ?? []).map { WaistSample(id: UUID(), date: $0.date, cm: $0.cm) }

        // Lunes a las 09:00 hacia atrás desde la fecha de exportación.
        let lastMonday = WeeklyGoalUpdaterBoundary.lastMonday(before: export.exportedAt, calendar: cal)
        var dates = (0..<weeks).reversed().compactMap {
            cal.date(byAdding: .day, value: -7 * $0, to: lastMonday).flatMap {
                cal.date(bySettingHour: 9, minute: 0, second: 0, of: $0)
            }
        }
        // Última fila: el momento de exportar, para cuadrarla con `engine` del export.
        if let last = dates.last, export.exportedAt > last { dates.append(export.exportedAt) }

        // Cabecera por stderr: stdout es solo la tabla (el script la alinea con `column`).
        FileHandle.standardError.write(Data("""
            Histórico: \(path)
            Exportado: \(export.exportedAt.formatted(date: .numeric, time: .shortened)) (\(export.timeZone))
            La última fila es el momento de exportar (lo que mostraba la app).
            comida28 = días con comida / días de la ventana; pesajes28 = pesajes en 28 días.
            «+suelo» = el gasto estimado quedaba por debajo de BMR × 1,3 y se subió a ese mínimo.


            """.utf8))
        let header = ["lunes", "peso", "%grasa", "comida28", "pesajes28", "cintura/sem", "fuente", "mant.", "objetivo", "prot", "ingesta7d"]
        print(header.joined(separator: "\t"))

        for now in dates {
            let today = cal.startOfDay(for: now)
            let kcalByDay = kcalAll.filter { k, _ in
                guard let d = df.date(from: k) else { return false }
                return d >= daysBefore(89, now) && d <= today
            }
            let weighIns = weighAll.filter { $0.date >= daysBefore(119, now) && $0.date <= now }
            let waist = waistAll.filter { $0.date >= daysBefore(180, now) && $0.date <= now }
            let steps = daily.compactMapValues { d -> Int? in
                guard let s = d.steps, s > 0, let date = df.date(from: d.date),
                      date >= daysBefore(89, now), date <= today else { return nil }
                return s
            }
            // HealthMetricsStore.averageTDEE: activa + reposo de los 28 días cerrados.
            let tdeeDays: [Int] = (1...28).compactMap { i in
                guard let d = daily[key(daysBefore(i, now))],
                      let a = d.activeKcal, let r = d.restingKcal, a > 0, r > 0 else { return nil }
                return a + r
            }
            let healthTDEE = tdeeDays.count >= 7 ? Int((Double(tdeeDays.reduce(0, +)) / Double(tdeeDays.count)).rounded()) : nil

            let latest = weighIns.max(by: { $0.date < $1.date })
            let navy = BodyFat.navyMale(waistCm: waist.max(by: { $0.date < $1.date })?.cm,
                                        neckCm: export.profile?.neckCm, heightCm: export.profile?.heightCm)
            let fat = BodyFat.blended(bia: latest?.bodyFatPct, navy: navy)
            let waistPerWeek = WaistTrendMath.enginePerWeek(samples: waist, now: now)
            let coverage = AdaptiveMaintenance.coverage(kcalByDay: kcalByDay, now: now)
            let inWindow = weighIns.filter { $0.date >= daysBefore(AdaptiveMaintenance.windowDays, now) }.count
            let last7: [Int] = (1...7).compactMap { kcalByDay[key(daysBefore($0, now))] }
            let intake7 = last7.isEmpty ? "—" : "\(last7.reduce(0, +) / last7.count) (\(last7.count)d)"

            var cols = [key(now),
                        latest.map { String(format: "%.1f", $0.weightKg) } ?? "—",
                        fat.map { String(format: "%.1f", $0) } ?? "—",
                        "\(coverage.loggedDays)/\(coverage.effectiveDays)",
                        "\(inWindow)",
                        waistPerWeek.map { String(format: "%+.2f", $0) } ?? "—"]
            if let w = latest?.weightKg, let fat,
               let m = MaintenanceResolver.resolve(weightKg: w, fatPct: fat, kcalByDay: kcalByDay,
                                                   weighIns: weighIns, healthTDEE: healthTDEE,
                                                   waistCmPerWeek: waistPerWeek, stepsByDay: steps, now: now) {
                let t = AdaptiveGoal.compute(maintenanceKcal: m.kcal, weightKg: w,
                                             goalWeightKg: export.profile?.goalWeightKg ?? w,
                                             goalDate: export.profile?.goalDate,
                                             waistCmPerWeek: waistPerWeek, now: now)
                let source = m.adaptive.map { "adaptativo\($0.windowDays)d" } ?? m.source.rawValue
                cols += [source + (m.raisedToFloor ? "+suelo" : ""), "\(m.kcal)", "\(t.kcal)", "\(t.proteinG)"]
            } else {
                cols += [latest == nil ? "sin pesaje" : "sin %grasa", "—", "—", "—"]
            }
            cols.append(intake7)
            print(cols.joined(separator: "\t"))
        }
    }
}

/// Lunes (00:00) más reciente anterior o igual a `date`.
enum WeeklyGoalUpdaterBoundary {
    static func lastMonday(before date: Date, calendar: Calendar) -> Date {
        let today = calendar.startOfDay(for: date)
        var diff = calendar.component(.weekday, from: today) - 2   // 2 = lunes
        if diff < 0 { diff += 7 }
        return calendar.date(byAdding: .day, value: -diff, to: today)!
    }
}
