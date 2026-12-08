//
//  SleepView.swift
//  TrackApp-IOS
//
//  Pestaña Sueño: la noche elegida en la semana (puntuación, fases y constantes),
//  lo que hiciste antes de acostarte y los patrones de tus propias noches.
//  Las noches llegan de Salud (HealthMetricsStore); comidas, suplementos y
//  entrenos, de SwiftData. Especificación: previews/2026-12-08-sueno.html.
//

import SwiftUI
import SwiftData

struct SleepView: View {
    @Environment(HealthMetricsStore.self) private var health

    /// Inicio (00:00) del día elegido: la noche que termina ese día.
    @State private var selectedDay = MealsWeekRange.calendar.startOfDay(for: .now)

    @Query private var meals: [FoodLog]
    @Query private var intakes: [SupplementIntake]
    @Query private var supplements: [Supplement]
    @Query private var workouts: [Workout]

    /// Noches para buscar patrones: unos dos meses.
    static let patternNights = 60

    init() {
        // Lo que se puede elegir en la semana (12 semanas) más la víspera.
        let start = Calendar.current.date(byAdding: .day, value: -100, to: .now) ?? .distantPast
        _meals = Query(filter: #Predicate<FoodLog> { $0.loggedAt >= start }, sort: \FoodLog.loggedAt)
        _intakes = Query(filter: #Predicate<SupplementIntake> { $0.takenAt >= start })
        _workouts = Query(filter: #Predicate<Workout> { $0.date >= start })
    }

    var body: some View {
        let nights = health.sleepNights
        let scores = Dictionary(nights.map { ($0.day, SleepScoring.score($0, previous: nights)) }) { _, last in last }
        let day = DayKey.string(selectedDay)
        let today = DayKey.string(.now)
        let night = nights.last { $0.day == day }
        let inputs = inputs

        ScrollView {
            VStack(alignment: .leading, spacing: Metrics.sectionSpacing) {
                SleepWeekStrip(selectedDay: $selectedDay, scores: scores)

                if nights.isEmpty {
                    SleepEmptyBox(title: "Sin noches de sueño",
                                   subtitle: "Duerme con el Apple Watch y deja que la app lea el sueño de Salud.")
                } else if let night, let score = scores[night.day] {
                    let before = nights.filter { $0.day < night.day }.suffix(SleepScoring.baselineNights)
                    SleepScoreCard(
                        night: night, score: score,
                        averageAsleep: before.isEmpty ? nil : before.map(\.asleepMin).reduce(0, +) / before.count,
                        onsetDeviation: SleepScoring.onsetDeviationMin(night, previous: nights))
                    SleepStagesCard(
                        night: night,
                        baseline: Array(nights.filter { $0.day < night.day && $0.hasStages }.suffix(SleepScoring.baselineNights)))
                    SleepVitalsCard(
                        readiness: day == today ? health.sleepReadiness() : nil,
                        hrv: vital(night) { $0.hrvRmssdMs } ?? vital(night) { $0.hrvMs },
                        heartRate: vital(night) { $0.heartRateAvg },
                        respiration: vital(night) { $0.respiratoryRate },
                        wristTemp: vital(night) { $0.wristTempC })
                    SleepFactorsCard(
                        bedtime: night.bedtime,
                        factors: inputs.factors(before: night.bedtime, lookbackHours: 14 * 24),
                        workouts: workouts)
                } else {
                    SleepEmptyBox(title: "Sin noche registrada",
                                   subtitle: day == today ? "Aún no ha llegado la noche de hoy desde Salud." : "Salud no tiene sueño de ese día.")
                }

                if !nights.isEmpty {
                    let samples = patternSamples(nights: nights.filter { $0.day <= today }.suffix(Self.patternNights),
                                                 scores: scores, inputs: inputs)
                    SleepPatternsCard(patterns: SleepPatternFinder.patterns(samples), nights: samples.count)
                    SleepTrendCard(nights: nights, selectedDay: day)
                }
            }
            .frame(maxWidth: Metrics.contentMaxWidth)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, Metrics.hPadding)
            .padding(.top, 20)
            .padding(.bottom, 84)   // la última tarjeta queda por encima del botón del coach
        }
        .screenBackground()
        .refreshable { await health.refresh() }
    }

    // MARK: - Datos

    private var inputs: SleepInputs {
        SleepInputs(meals: meals, intakes: intakes, supplements: supplements, workouts: workouts)
    }

    private func patternSamples(nights: ArraySlice<SleepNight>, scores: [String: SleepScore],
                                inputs: SleepInputs) -> [SleepPatternFinder.Sample] {
        nights.compactMap { night in
            guard let score = scores[night.day], inputs.hasMeals(before: night.bedtime) else { return nil }
            return .init(night: night, score: score.total, factors: inputs.factors(before: night.bedtime))
        }
    }

    /// Valor de la noche y su cambio frente a las anteriores. Solo si esa noche
    /// tiene el dato: si no, se compararía una noche vieja con su propia base.
    private func vital(_ night: SleepNight, _ value: (NightVitals) -> Double?) -> SleepVital? {
        guard let v = health.nightVitals[night.day].flatMap(value) else { return nil }
        let series = health.sleepNights.filter { $0.day <= night.day }.compactMap { health.nightVitals[$0.day].flatMap(value) }
        let change = SleepReadinessRules.lastVersusBaseline(series)
        return SleepVital(value: v, delta: change?.delta, pct: change?.pct)
    }
}

/// Comidas, suplementos y entrenos en el formato de las reglas de sueño
/// (también los usa el coach de sueño).
struct SleepInputs {
    var meals: [SleepMealInput]
    var intakes: [SleepIntakeInput]
    var workouts: [SleepWorkoutInput]

    init(meals: [FoodLog], intakes: [SupplementIntake], supplements: [Supplement], workouts: [Workout]) {
        let names = Dictionary(supplements.map { ($0.id, $0.name) }) { first, _ in first }
        self.meals = meals.map { SleepMealInput(time: $0.loggedAt, name: $0.foodDescription, kcal: $0.kcal, fatG: $0.fatG) }
        self.intakes = intakes.compactMap { i in names[i.supplementID].map { SleepIntakeInput(name: $0, time: i.takenAt) } }
        self.workouts = workouts.map { SleepWorkoutInput(name: $0.name, start: $0.date, durationMin: $0.durationMin) }
    }

    /// Solo lo cercano a la hora de acostarse: las reglas miran como mucho 16 h
    /// atrás, y filtrar aquí evita pasar cientos de nombres por las expresiones
    /// de lácteos y cafeína en cada noche. Más horas, para el último lácteo.
    func factors(before bedtime: Date, lookbackHours: Double = 16) -> SleepFactors {
        let from = bedtime.addingTimeInterval(-lookbackHours * 3600)
        return SleepFactorRules.factors(
            bedtime: bedtime,
            meals: meals.filter { $0.time >= from && $0.time < bedtime },
            intakes: intakes.filter { $0.time >= from && $0.time <= bedtime.addingTimeInterval(1800) },
            workouts: workouts.filter { $0.start >= from && $0.start < bedtime })
    }

    /// Alguna comida apuntada en las 16 h previas: un día sin registrar contaría
    /// como "sin lácteos" o "sin café" y ensuciaría la comparación de patrones.
    func hasMeals(before bedtime: Date) -> Bool {
        let from = bedtime.addingTimeInterval(-16 * 3600)
        return meals.contains { $0.time >= from && $0.time < bedtime }
    }
}

/// Constante nocturna con su diferencia frente a la base (nil sin base aún).
struct SleepVital {
    var value: Double
    var delta: Double?
    var pct: Double?
}

// MARK: - Semana

/// Semana (lunes–domingo) con la puntuación de cada noche, como la tira de
/// Alimentación pero hacia atrás: las noches de Salud llegan hasta 90 días.
struct SleepWeekStrip: View {
    @Environment(HealthMetricsStore.self) private var health
    @Binding var selectedDay: Date
    let scores: [String: SleepScore]

    static let offsets = -12...0

    private var cal: Calendar { MealsWeekRange.calendar }

    var body: some View {
        let offset = MealsWeekRange.weekOffset(of: selectedDay)
        let days = MealsWeekRange.days(ofWeekOffset: offset)
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                arrow("chevron.left", label: "Semana anterior", delta: -1, enabled: offset > Self.offsets.lowerBound)
                Spacer(minLength: 0)
                VStack(spacing: 1) {
                    Text(offset == 0 ? "Esta semana" : offset == -1 ? "Semana pasada" : "Hace \(-offset) semanas")
                        .font(.body(14, weight: .semibold))
                        .foregroundStyle(Color.appForeground)
                    Text(subtitle(days))
                        .font(.body(11))
                        .foregroundStyle(Color.mutedForeground)
                }
                Spacer(minLength: 0)
                arrow("chevron.right", label: "Semana siguiente", delta: 1, enabled: offset < Self.offsets.upperBound)
            }

            HStack(spacing: 4) {
                ForEach(days, id: \.self) { day in
                    dayChip(day, score: scores[DayKey.string(day)])
                }
            }

            if !cal.isDateInToday(selectedDay) {
                Button("Volver a hoy") { select(.now) }
                    .font(.body(12, weight: .medium))
                    .foregroundStyle(Color.brandText)
                    .buttonStyle(.plain)
            }
        }
    }

    /// "7 – 13 dic · Actualizado 07:12": la hora del último refresco de Salud
    /// va aquí, sin la fila de cabecera de las otras pestañas.
    private func subtitle(_ days: [Date]) -> String {
        var text = days.first.flatMap { first in days.last.map { "\(Fmt.shortDate(first)) – \(Fmt.shortDate($0))" } } ?? ""
        if let last = health.lastRefreshedAt {
            text += " · Actualizado " + (cal.isDateInToday(last) ? Fmt.time(last) : Fmt.shortDate(last))
        }
        return text
    }

    private func arrow(_ symbol: String, label: String, delta: Int, enabled: Bool) -> some View {
        Button {
            if let target = cal.date(byAdding: .weekOfYear, value: delta, to: selectedDay) {
                select(min(target, .now))
            }
        } label: {
            Image(systemName: symbol)
                .font(.body(15, weight: .semibold))
                .frame(width: 36, height: 36)
                .background(Color.card, in: .circle)
                .foregroundStyle(enabled ? Color.appForeground : Color.mutedForeground.opacity(0.4))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }

    private func dayChip(_ day: Date, score: SleepScore?) -> some View {
        let isSelected = cal.isDate(day, inSameDayAs: selectedDay)
        let isToday = cal.isDateInToday(day)
        let isFuture = day > .now
        let letter = day.formatted(.dateTime.weekday(.abbreviated).locale(cal.locale ?? .current)).prefix(2).capitalized
        return Button { select(day) } label: {
            VStack(spacing: 3) {
                Text(letter)
                    .font(.body(11, weight: .medium))
                Text("\(cal.component(.day, from: day))")
                    .font(.body(16, weight: .semibold))
                    .monospacedDigit()
                Text(score.map { "\($0.total)" } ?? "·")
                    .font(.body(10, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? Color.primaryForeground : score?.zone.color ?? Color.mutedForeground)
            }
            .foregroundStyle(isSelected ? Color.primaryForeground : isToday ? Color.brandText : Color.appForeground)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(isSelected ? Color.brand : Color.card, in: .rect(cornerRadius: Radius.base))
            .opacity(isFuture ? 0.5 : 1)
        }
        .buttonStyle(.plain)
        .disabled(isFuture)
        .accessibilityLabel(Fmt.longDate(day) + (score.map { ", puntuación \($0.total)" } ?? ", sin noche"))
    }

    private func select(_ day: Date) {
        withAnimation(.snappy(duration: 0.2)) { selectedDay = cal.startOfDay(for: day) }
    }
}
