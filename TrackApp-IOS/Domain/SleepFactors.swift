//
//  SleepFactors.swift
//  TrackApp-IOS
//
//  Lo que hiciste antes de dormir (cena, lácteos, café, suplementos, entreno) y
//  qué patrones salen al comparar tus propias noches. Los umbrales son los de la
//  literatura (cafeína a menos de 8 h, cenar a menos de 2-3 h, entreno intenso a
//  menos de 1 h); el efecto real lo dicen tus noches. Lógica pura.
//

import Foundation

nonisolated struct SleepMealInput: Equatable, Sendable {
    var time: Date
    var name: String
    var kcal: Int
    var fatG: Double
}

nonisolated struct SleepIntakeInput: Equatable, Sendable {
    var name: String
    var time: Date
}

nonisolated struct SleepWorkoutInput: Equatable, Sendable {
    var name: String
    var start: Date
    var durationMin: Int?
}

nonisolated enum SleepVerdict: Equatable, Sendable { case favor, neutral, against }

nonisolated struct SleepFactors: Equatable, Sendable {
    struct Dinner: Equatable, Sendable {
        var time: Date
        var gapMin: Int
        var kcal: Int
        var fatG: Double
        var verdict: SleepVerdict
    }
    struct Timed: Equatable, Sendable {
        var name: String
        var time: Date
        var gapMin: Int
        var verdict: SleepVerdict
    }
    var dinner: Dinner?
    /// Lácteo en las 12 h antes de acostarte, y el último antes de acostarte.
    var dairy: Bool
    var lastDairy: Date?
    var caffeine: Timed?
    var supplements: [SleepIntakeInput]
    /// `time` es el final del entreno.
    var workout: Timed?
}

nonisolated enum SleepFactorRules {
    static let dinnerFavorGapMin = 180
    static let dinnerAgainstGapMin = 120
    static let bigDinnerKcal = 900
    static let caffeineAgainstGapMin = 480
    static let workoutAgainstGapMin = 60
    static let workoutFavorGapMin = 120
    /// Comidas a menos de 45 min de la última son parte de la misma cena.
    static let dinnerClusterMin = 45.0

    /// - meals: comidas de los días cercanos (pueden sobrar; se filtran por hora).
    static func factors(bedtime: Date, meals: [SleepMealInput], intakes: [SleepIntakeInput],
                        workouts: [SleepWorkoutInput]) -> SleepFactors {
        func gap(_ date: Date) -> Int { Int((bedtime.timeIntervalSince(date) / 60).rounded()) }
        func within(_ date: Date, hours: Double) -> Bool { date < bedtime && bedtime.timeIntervalSince(date) <= hours * 3600 }

        let evening = meals.filter { within($0.time, hours: 8) }.sorted { $0.time < $1.time }
        var dinner: SleepFactors.Dinner?
        if let last = evening.last {
            let cluster = evening.filter { last.time.timeIntervalSince($0.time) <= dinnerClusterMin * 60 }
            let kcal = cluster.reduce(0) { $0 + $1.kcal }
            let g = gap(last.time)
            let verdict: SleepVerdict = g < dinnerAgainstGapMin || kcal > bigDinnerKcal ? .against
                : g >= dinnerFavorGapMin ? .favor : .neutral
            dinner = .init(time: last.time, gapMin: g, kcal: kcal, fatG: cluster.reduce(0) { $0 + $1.fatG }, verdict: verdict)
        }

        let dairyMeals = meals.filter { $0.time < bedtime && isDairy($0.name) }
        let coffee = meals.filter { within($0.time, hours: 16) && isCaffeinated($0.name) }.max { $0.time < $1.time }

        var workout: SleepFactors.Timed?
        if let w = workouts.filter({ within($0.start, hours: 16) }).max(by: { $0.start < $1.start }) {
            let end = min(w.start.addingTimeInterval(Double(w.durationMin ?? 60) * 60), bedtime)
            let g = gap(end)
            let verdict: SleepVerdict = g < workoutAgainstGapMin ? .against : g >= workoutFavorGapMin ? .favor : .neutral
            workout = .init(name: w.name, time: end, gapMin: g, verdict: verdict)
        }

        return SleepFactors(
            dinner: dinner,
            dairy: dairyMeals.contains { within($0.time, hours: 12) },
            lastDairy: dairyMeals.map(\.time).max(),
            caffeine: coffee.map {
                .init(name: $0.name, time: $0.time, gapMin: gap($0.time),
                      verdict: gap($0.time) < caffeineAgainstGapMin ? .against : .neutral)
            },
            // Lo que se toma al acostarse a veces se apunta un rato después.
            supplements: intakes.filter { within($0.time, hours: 6) || ($0.time >= bedtime && $0.time.timeIntervalSince(bedtime) <= 1800) }
                .sorted { $0.time < $1.time },
            workout: workout)
    }

    /// La app marca las comidas con leche añadiendo «(lácteo)» al nombre.
    static func isDairy(_ name: String) -> Bool {
        fold(name).contains("(lacteo)")
    }

    static func isCaffeinated(_ name: String) -> Bool {
        let text = fold(name)
        if text.contains("descafeinado") || text.contains("decaf") { return false }
        return text.range(of: #"\b(cafe|cafes|coffee|espresso|expreso|cortado|capuchino|cappuccino|latte|carajillo|coca[- ]?cola|cola zero|pepsi|red bull|monster|bebida energetica|matcha|te (verde|negro|rojo|chai)|chai|yerba mate|pre-?entreno|pre-?workout|cafeina|caffeine)\b"#,
                          options: .regularExpression) != nil
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
    }
}

/// Una comparación entre tus noches: con el factor y sin él.
nonisolated struct SleepPattern: Equatable, Sendable {
    enum Kind: Equatable, Sendable { case earlyDinner, bigDinner, dairy, caffeine, training, supplement(String) }
    var kind: Kind
    var withCount: Int
    var withoutCount: Int
    var withScore: Double
    var withoutScore: Double
    /// Minutos de sueño profundo de más (+) o de menos (−); nil sin noches con fases suficientes.
    var deepDiffMin: Int?
    var delta: Int { Int((withScore - withoutScore).rounded()) }
    /// Hay noches de sobra en los dos grupos para comparar.
    var enoughNights: Bool { withCount >= SleepPatternFinder.minNights && withoutCount >= SleepPatternFinder.minNights }
    var isClear: Bool { enoughNights && abs(withScore - withoutScore) >= SleepPatternFinder.clearDelta }
}

nonisolated enum SleepPatternFinder {
    static let minNights = 8
    static let clearDelta = 3.0

    struct Sample: Equatable, Sendable {
        var night: SleepNight
        var score: Int
        var factors: SleepFactors
    }

    /// Patrones con al menos una noche con el factor: los claros primero, por tamaño del efecto.
    static func patterns(_ samples: [Sample]) -> [SleepPattern] {
        let withDinner = samples.filter { $0.factors.dinner != nil }
        var groups: [(SleepPattern.Kind, [Sample], (Sample) -> Bool)] = [
            (.earlyDinner, withDinner, { ($0.factors.dinner?.gapMin ?? 0) >= SleepFactorRules.dinnerFavorGapMin }),
            (.bigDinner, withDinner, { ($0.factors.dinner?.kcal ?? 0) > SleepFactorRules.bigDinnerKcal }),
            (.dairy, samples, { $0.factors.dairy }),
            (.caffeine, samples, { $0.factors.caffeine?.verdict == .against }),
            (.training, samples, { $0.factors.workout != nil }),
        ]
        let supplementNames = Set(samples.flatMap { $0.factors.supplements.map(\.name) })
        for name in supplementNames.sorted() {
            groups.append((.supplement(name), samples, { $0.factors.supplements.contains { $0.name == name } }))
        }

        return groups.compactMap { kind, pool, test -> SleepPattern? in
            let with = pool.filter(test)
            let without = pool.filter { !test($0) }
            guard !with.isEmpty, !without.isEmpty else { return nil }
            func mean(_ list: [Sample], _ value: (Sample) -> Double) -> Double {
                list.reduce(0) { $0 + value($1) } / Double(list.count)
            }
            let stagedWith = with.filter(\.night.hasStages), stagedWithout = without.filter(\.night.hasStages)
            let deep: Int? = stagedWith.count >= minNights && stagedWithout.count >= minNights
                ? Int((mean(stagedWith) { Double($0.night.deepMin) } - mean(stagedWithout) { Double($0.night.deepMin) }).rounded())
                : nil
            return SleepPattern(kind: kind, withCount: with.count, withoutCount: without.count,
                                withScore: mean(with) { Double($0.score) }, withoutScore: mean(without) { Double($0.score) },
                                deepDiffMin: deep)
        }
        .sorted { ($0.isClear ? 1 : 0, abs($0.withScore - $0.withoutScore)) > ($1.isClear ? 1 : 0, abs($1.withScore - $1.withoutScore)) }
    }
}
