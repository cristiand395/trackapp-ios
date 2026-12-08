// Ejecuta: ./verify-sleep.sh
// Noches desde las fases, puntuación, preparación, factores antes de dormir y
// patrones. Datos sintéticos de diciembre de 2026 en hora de Madrid.

import Foundation

@main
struct SleepRegression {
    static var failures = 0
    static var checks = 0

    static func check(_ ok: Bool, _ what: String) {
        checks += 1
        if !ok { failures += 1; print("FALLA: \(what)") }
    }

    static let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Madrid")!
        return c
    }()

    static func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    static func seg(_ stage: SleepStage, _ from: Date, _ to: Date, _ source: String = "Apple Watch") -> SleepSegment {
        SleepSegment(stage: stage, start: from, end: to, source: source)
    }

    static func main() {
        nights()
        scores()
        clock()
        readiness()
        factors()
        patterns()
        if failures > 0 { fatalError("\(failures) de \(checks) comprobaciones fallidas") }
        print("Sueño: \(checks) comprobaciones OK")
    }

    // Noche del 7 al 8 con fases del reloj, la pulsera registrando a la vez y una siesta.
    static let watchNight: [SleepSegment] = [
        seg(.awake, at(7, 23, 38), at(7, 23, 50)),
        seg(.core, at(7, 23, 50), at(8, 0, 30)),
        seg(.deep, at(8, 0, 30), at(8, 1, 10)),
        seg(.core, at(8, 1, 10), at(8, 2, 0)),
        seg(.awake, at(8, 2, 0), at(8, 2, 5)),
        seg(.rem, at(8, 2, 5), at(8, 2, 40)),
        seg(.core, at(8, 2, 40), at(8, 4, 0)),
        seg(.awake, at(8, 4, 0), at(8, 4, 1)),
        seg(.core, at(8, 4, 1), at(8, 5, 30)),
        seg(.rem, at(8, 5, 30), at(8, 6, 10)),
        seg(.awake, at(8, 6, 10), at(8, 6, 15)),
        seg(.core, at(8, 6, 15), at(8, 7, 0)),
    ]

    static func nights() {
        let band = seg(.inBed, at(7, 23, 30), at(8, 7, 10), "Mi Fitness")
        let nap = seg(.core, at(8, 15, 0), at(8, 15, 40))
        let bandOnly = seg(.inBed, at(2, 23, 0), at(3, 6, 30), "Mi Fitness")
        let lonelyNap = seg(.asleep, at(5, 16, 0), at(5, 16, 30), "Mi Fitness")
        let built = SleepNightBuilder.nights(from: watchNight + [band, nap, bandOnly, lonelyNap], calendar: cal)

        check(built.map(\.day) == ["2026-12-03", "2026-12-08"], "días: \(built.map(\.day))")
        guard let n = built.first(where: { $0.day == "2026-12-08" }) else { return }
        check(n.source == "Apple Watch", "elige el reloj y no la pulsera: \(n.source)")
        check(n.asleepMin == 419, "dormido 419 min: \(n.asleepMin)")
        check(n.coreMin == 304 && n.deepMin == 40 && n.remMin == 75, "fases: \(n.coreMin)/\(n.deepMin)/\(n.remMin)")
        check(n.awakeMin == 11, "despierto 11 min: \(String(describing: n.awakeMin))")
        check(n.awakenings == 2, "2 despertares (el de 1 min no cuenta): \(String(describing: n.awakenings))")
        check(n.latencyMin == 12, "tarda 12 min en dormirse: \(n.latencyMin)")
        check(n.bedtime == at(7, 23, 38) && n.sleepOnset == at(7, 23, 50) && n.wakeTime == at(8, 7, 0), "horas de la noche")
        check(n.hasStages && n.napMin == 40, "fases y siesta de 40 min: \(n.napMin)")
        check(n.segments.count == watchNight.count, "guarda los tramos del reloj para dibujarlos")

        guard let b = built.first(where: { $0.day == "2026-12-03" }) else { return }
        check(b.asleepMin == 450 && !b.hasStages, "pulsera: 450 min sin fases: \(b.asleepMin)")
        check(b.awakeMin == nil && b.awakenings == nil, "pulsera: sin despertares")
    }

    static func night(day: Int, onset: Date, asleep: Int, awake: Int? = 10, awakenings: Int? = 2, deep: Int = 45) -> SleepNight {
        SleepNight(day: String(format: "2026-12-%02d", day), bedtime: onset, sleepOnset: onset,
                   wakeTime: onset.addingTimeInterval(Double(asleep) * 60), asleepMin: asleep, remMin: 80,
                   coreMin: asleep - 80 - deep, deepMin: deep, awakeMin: awake, awakenings: awakenings, latencyMin: 0,
                   hasStages: awake != nil, source: "Apple Watch", napMin: 0, segments: [])
    }

    static func scores() {
        let previous = (2...7).map { night(day: $0, onset: at($0 - 1, 23, 40), asleep: 420) }
        let n = night(day: 8, onset: at(7, 23, 50), asleep: 419, awake: 11, awakenings: 2)
        let s = SleepScoring.score(n, previous: previous, calendar: cal)
        check(s.duration == 43 && s.schedule == 30 && s.interruptions == 20, "partes 43/30/20: \(s)")
        check(s.total == 93 && s.zone == .excellent, "total 93 excelente: \(s.total)")

        let late = night(day: 8, onset: at(8, 0, 40), asleep: 419)
        check(SleepScoring.onsetDeviationMin(late, previous: previous, calendar: cal) == 60, "una hora tarde pasada la medianoche")
        check(SleepScoring.score(late, previous: previous, calendar: cal).schedule == 23, "horario 23/30 con una hora de retraso")

        let restless = night(day: 8, onset: at(7, 23, 40), asleep: 300, awake: 45, awakenings: 8)
        let r = SleepScoring.score(restless, previous: previous, calendar: cal)
        check(r.duration == 14 && r.interruptions == 0, "5 h con 45 min despierto: \(r)")
        check(r.zone == .poor, "noche mala: \(r.total)")

        let band = night(day: 3, onset: at(2, 23, 0), asleep: 450, awake: nil, awakenings: nil)
        let b = SleepScoring.score(band, previous: [], calendar: cal)
        check(b.schedule == nil && b.interruptions == nil && b.total == 100, "sin horario ni despertares, reescalado: \(b)")
        check(SleepScoring.onsetDeviationMin(n, previous: Array(previous.prefix(4)), calendar: cal) == nil, "4 noches no son base")
    }

    static func clock() {
        let bedtimes = [at(1, 23, 30), at(2, 0, 30), at(3, 23, 0), at(5, 1, 0)]
        let mean = SleepScoring.meanClock(bedtimes, calendar: cal)
        check(mean?.minuteOfDay == 0 && mean?.spreadMin == 47, "hora media de acostarse 0:00 ±47: \(String(describing: mean))")
        check(SleepScoring.meanClock([], calendar: cal) == nil, "sin noches no hay hora media")
    }

    static func readiness() {
        func recovery(hrv: Double?, hrvBase: Double?, hr: Double?, hrBase: Double?) -> RecoveryInsight {
            RecoveryInsight(restingHR: RecoveryMetric(latest: hr, baseline: hrBase, days: 10),
                            hrv: RecoveryMetric(latest: hrv, baseline: hrvBase, days: 10))
        }
        let good = recovery(hrv: 48, hrvBase: 44, hr: 53, hrBase: 55)
        let ready = SleepReadinessRules.readiness(lastScore: 82, recentAsleepMin: [430, 400, 420], recovery: good,
                                                  wristTempDeltaC: 0.1, respirationDeltaPct: 2)
        check(ready == SleepReadiness(state: .ready, reasons: []), "lista para cargar: \(ready)")

        let low = SleepReadinessRules.readiness(lastScore: 55, recentAsleepMin: [430, 400, 420], recovery: good,
                                                wristTempDeltaC: nil, respirationDeltaPct: nil)
        check(low == SleepReadiness(state: .steady, reasons: [.lowScore]), "mantener por noche mala: \(low)")

        let tired = SleepReadinessRules.readiness(lastScore: 66, recentAsleepMin: [330, 340, 420],
                                                  recovery: recovery(hrv: 36, hrvBase: 44, hr: 55, hrBase: 55),
                                                  wristTempDeltaC: nil, respirationDeltaPct: nil)
        check(tired.state == .recover && tired.reasons == [.shortNights, .hrvDown], "recuperar: noches cortas y VFC baja: \(tired)")

        let fever = SleepReadinessRules.readiness(lastScore: 80, recentAsleepMin: [430], recovery: good,
                                                  wristTempDeltaC: 0.7, respirationDeltaPct: nil)
        check(fever.state == .recover, "recuperar con la temperatura alta: \(fever)")

        let none = SleepReadinessRules.readiness(lastScore: nil, recentAsleepMin: [],
                                                 recovery: recovery(hrv: nil, hrvBase: nil, hr: nil, hrBase: nil),
                                                 wristTempDeltaC: nil, respirationDeltaPct: nil)
        check(none.state == .unknown, "sin datos: \(none)")

        let temp = SleepReadinessRules.lastVersusBaseline([33.9, 34.1, 34.0, 34.0, 34.6])
        check(temp.map { abs($0.delta - 0.6) < 0.001 } == true, "temperatura +0,6 °C sobre tu base: \(String(describing: temp))")
        let resp = SleepReadinessRules.lastVersusBaseline([14, 14, 14, 15.4])
        check(resp.map { abs($0.pct - 10) < 0.001 } == true, "respiración +10 %: \(String(describing: resp))")
        check(SleepReadinessRules.lastVersusBaseline([34, 34.5]) == nil, "2 noches no son base")
    }

    static func factors() {
        let bedtime = at(7, 23, 38)
        let meals = [
            SleepMealInput(time: at(7, 14, 0), name: "Arroz con pollo", kcal: 700, fatG: 20),
            SleepMealInput(time: at(7, 17, 15), name: "Café con leche (lácteo)", kcal: 60, fatG: 3),
            SleepMealInput(time: at(7, 20, 30), name: "Ensalada", kcal: 300, fatG: 10),
            SleepMealInput(time: at(7, 20, 50), name: "Arroz verde con pollo", kcal: 390, fatG: 14),
            SleepMealInput(time: at(8, 8, 0), name: "Café solo", kcal: 2, fatG: 0),
        ]
        let intakes = [
            SleepIntakeInput(name: "Vitamina D3", time: at(7, 9, 0)),
            SleepIntakeInput(name: "Magnesio bisglicinato", time: at(7, 22, 40)),
            SleepIntakeInput(name: "Melatonina", time: at(7, 23, 50)),
        ]
        let workouts = [SleepWorkoutInput(name: "Pierna B", start: at(7, 19, 5), durationMin: 58)]
        let f = SleepFactorRules.factors(bedtime: bedtime, meals: meals, intakes: intakes, workouts: workouts)

        check(f.dinner?.time == at(7, 20, 50) && f.dinner?.kcal == 690 && f.dinner?.fatG == 24, "cena de dos platos: \(String(describing: f.dinner))")
        check(f.dinner?.gapMin == 168 && f.dinner?.verdict == .neutral, "cena 2 h 48 min antes: neutra")
        check(f.dairy && f.lastDairy == at(7, 17, 15), "lácteo por la tarde")
        check(f.caffeine?.gapMin == 383 && f.caffeine?.verdict == .against, "café 6 h 23 min antes: en contra")
        check(f.supplements.map(\.name) == ["Magnesio bisglicinato", "Melatonina"], "suplementos de noche: \(f.supplements.map(\.name))")
        check(f.workout?.gapMin == 215 && f.workout?.verdict == .favor, "entreno 3 h 35 min antes: a favor")

        let late = SleepFactorRules.factors(bedtime: bedtime, meals: [SleepMealInput(time: at(7, 22, 30), name: "Pizza", kcal: 1100, fatG: 45)],
                                            intakes: [], workouts: [SleepWorkoutInput(name: "HIIT", start: at(7, 22, 50), durationMin: nil)])
        check(late.dinner?.verdict == .against && late.caffeine == nil && !late.dairy, "cena tarde y grande: en contra")
        check(late.workout?.verdict == .against && late.workout?.time == bedtime, "HIIT justo antes de dormir: en contra")

        let caffeine: [(String, Bool)] = [
            ("Café solo", true), ("Descafeinado con leche", false), ("Té verde", true), ("Tomate rallado", false),
            ("Coca-Cola Zero", true), ("Bocadillo de la cafetería", false), ("Pre-entreno", true),
            ("Chocolate negro", false), ("Matcha latte", true), ("Leche de avena", false),
        ]
        for (name, expected) in caffeine {
            check(SleepFactorRules.isCaffeinated(name) == expected, "cafeína en «\(name)»: esperaba \(expected)")
        }
    }

    static func patterns() {
        func sample(_ i: Int, early: Bool, dairy: Bool) -> SleepPatternFinder.Sample {
            let bedtime = at(1, 23, 30).addingTimeInterval(Double(i) * 86_400)
            let dinner = SleepFactors.Dinner(time: bedtime.addingTimeInterval(early ? -12_000 : -5_400), gapMin: early ? 200 : 90,
                                             kcal: 700, fatG: 20, verdict: early ? .favor : .against)
            let f = SleepFactors(dinner: dinner, dairy: dairy, lastDairy: nil, caffeine: nil, supplements: [], workout: nil)
            return .init(night: night(day: 2, onset: bedtime, asleep: 420, deep: early ? 50 : 40), score: early ? 80 : 72, factors: f)
        }
        let samples = (0..<20).map { sample($0, early: $0 % 2 == 0, dairy: $0 < 3) }
        let found = SleepPatternFinder.patterns(samples)

        guard let first = found.first else { return check(false, "sin patrones") }
        check(first.kind == .earlyDinner && first.delta == 8 && first.isClear, "cenar pronto: +8 puntos: \(first)")
        check(first.deepDiffMin == 10, "cenar pronto: +10 min de profundo: \(String(describing: first.deepDiffMin))")
        let dairy = found.first { $0.kind == .dairy }
        check(dairy?.withCount == 3 && dairy?.enoughNights == false && dairy?.isClear == false, "lácteos: 3 noches, no basta")
        check(!found.contains { $0.kind == .bigDinner || $0.kind == .training }, "sin cenas grandes ni entrenos no hay comparación")
    }
}
