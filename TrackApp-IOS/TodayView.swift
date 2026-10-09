//
//  TodayView.swift
//  TrackApp-IOS
//
//  Pantalla "Hoy" (§9): columna única scrolleable con header, energía (ring +
//  balance 7 días), macros, actividad y comidas del día.
//
//  Todos los valores proceden de SwiftData, HealthKit y del motor de objetivos;
//  cuando falta un dato se muestra su estado vacío en vez de inventar una muestra.
//

import SwiftUI
import SwiftData

struct TodayView: View {
    @Environment(HealthMetricsStore.self) private var health
    @Environment(FoodTotalsStore.self) private var foodTotals
    @Environment(AppRouter.self) private var router
    @Environment(AppSettings.self) private var settings

    @Query private var profiles: [UserProfile]
    @Query private var todaysMeals: [FoodLog]

    @State private var showGoalSheet = false
    @State private var showSleepDetail = false
    /// Día mostrado en la sección Comidas (inicio del día); navegable una semana
    /// completa hacia atrás y otra hacia delante con MealsWeekStrip.
    @State private var mealsDay = Calendar.current.startOfDay(for: .now)
    init() {
        let (start, end) = Self.todayBounds()
        _todaysMeals = Query(
            filter: #Predicate<FoodLog> { $0.loggedAt >= start && $0.loggedAt < end }
        )
    }

    // MARK: - Datos derivados

    private var profile: UserProfile? { profiles.first }

    /// Una sola proyección compartida con Ajustes y los planes. Excluye la ingesta
    /// parcial de hoy, así que no cambia antes/después de cada comida.
    private var currentGoal: GoalProjection.Result {
        GoalProjection.current(
            weighIns: health.weighIns, waistSamples: health.waistSamples,
            kcalByDay: foodTotals.kcalByDay, healthTDEE: health.averageTDEE(),
            stepsByDay: health.stepsByDay,
            profile: profile)
    }

    /// Sin objetivo configurado se mantiene el estado vacío de la pantalla.
    private var baseGoalKcal: Int? {
        guard profile?.goalKcal != nil else { return nil }
        return currentGoal.kcal
    }
    private var goalProteinG: Int? {
        guard profile?.goalProteinG != nil else { return nil }
        return currentGoal.proteinG
    }

    private var eatenKcal: Int { todaysMeals.reduce(0) { $0 + $1.kcal } }

    private var eatenMacros: (p: Int, c: Int, f: Int, fib: Int) {
        let p = todaysMeals.reduce(0.0) { $0 + $1.proteinG }
        let c = todaysMeals.reduce(0.0) { $0 + $1.carbsG }
        let f = todaysMeals.reduce(0.0) { $0 + $1.fatG }
        let fib = todaysMeals.reduce(0.0) { $0 + $1.fiberG }
        return (Int(p.rounded()), Int(c.rounded()), Int(f.rounded()), Int(fib.rounded()))
    }

    private var adjustedGoal: Int? { health.adjustedGoalToday(baseGoalKcal: baseGoalKcal) }
    private var activityBonus: Int {
        guard let base = baseGoalKcal, let adj = adjustedGoal else { return 0 }
        return max(0, adj - base)
    }
    private var remaining: Int? { adjustedGoal.map { $0 - eatenKcal } }

    /// Aviso bajo el anillo cuando te pasas del objetivo. Si tu peso baja pese a
    /// "pasarte", no sugiere caminar (sería contradictorio): avisa de que el objetivo
    /// puede estar bajo. Si de verdad estás en exceso, sugiere pasos para compensar.
    private var energyHint: EnergyHint? {
        guard let rem = remaining, rem < 0 else { return nil }
        let weightChange = health.weighIns.count >= WeightTrendMath.minPoints
            ? health.compositionTrend().weightChangeKg : nil
        // Si el peso baja de forma apreciable, el "de más" es engañoso → objetivo bajo.
        if let change = weightChange, change < -0.2 {
            let ready = currentGoal.isProjection
            let text: String
            if ready {
                text = "Bajas de peso aunque comes de más: actualiza tu objetivo a tu gasto real en Ajustes › Recomendaciones."
            } else {
                let logged = AdaptiveMaintenance.loggedDays(kcalByDay: foodTotals.kcalByDay)
                let left = max(0, AdaptiveMaintenance.minLoggedDays - logged)
                text = "Bajas de peso aunque comes de más. Registra \(left) día\(left == 1 ? "" : "s") distinto\(left == 1 ? "" : "s") más con comidas (\(logged)/\(AdaptiveMaintenance.minLoggedDays)) para recalibrar tu objetivo."
            }
            return EnergyHint(icon: "exclamationmark.triangle.fill", text: text, isWarning: true)
        }
        let weight = health.latestWeighIn?.weightKg ?? 70
        let (steps, minutes) = ActivityBurn.estimate(excessKcal: -rem, weightKg: weight)
        guard steps > 0 else { return nil }
        return EnergyHint(icon: "figure.walk", text: "≈ \(Fmt.int(steps)) pasos (~\(minutes) min) para compensar")
    }

    private var weeklyBalance: WeekBalance {
        health.weeklyBalance(baseGoalKcal: baseGoalKcal, kcalByDay: foodTotals.kcalByDay)
    }

    // Actividad real de HealthKit; sin dato → "—" (sin fallback de muestra).
    private var steps: Int? { health.stepsToday() }
    private var activeKcal: Int? { health.activeKcalToday() }
    private var sleepMinutes: Int? { health.sleepMinutesToday() }
    private var sleepSegments: Int? { health.sleepSegmentsToday() }

    private var macros: TodayMacros {
        let goalFatG = baseGoalKcal.map { Int((Double($0) * 0.25 / 9).rounded()) }
        let goalCarbsG: Int? = {
            guard let base = baseGoalKcal, let p = goalProteinG, let f = goalFatG else { return nil }
            return Int(((Double(base) - Double(p) * 4 - Double(f) * 9) / 4).rounded())
        }()
        var m = TodayMacros()
        m.protein = .init(eaten: eatenMacros.p, goal: goalProteinG)
        m.carbs = .init(eaten: eatenMacros.c, goal: goalCarbsG)
        m.fat = .init(eaten: eatenMacros.f, goal: goalFatG)
        m.fiber = .init(eaten: eatenMacros.fib,
                        goal: baseGoalKcal.map { NutritionTargets.fiber(forKcal: $0) })
        return m
    }

    // MARK: - Body

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Metrics.sectionSpacing) {
                header

                if let flash = settings.goalFlash {
                    Button { settings.goalFlash = nil } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "sparkles")
                            Text(flash).font(.body(13, weight: .medium))
                            Spacer(minLength: 4)
                            Image(systemName: "xmark").font(.body(11))
                        }
                        .foregroundStyle(Color.brandText)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.brand.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                }

                // ENERGÍA
                SectionHeader("Energía")
                EnergyCard(
                    eatenKcal: eatenKcal,
                    baseGoalKcal: baseGoalKcal,
                    adjustedGoalKcal: adjustedGoal,
                    macros: macros,
                    onTapGoal: { showGoalSheet = true },
                    onConfigureGoal: { router.go(to: .settings) }
                )
                // ACTIVIDAD
                SectionHeader("Actividad")
                ActivitySection(
                    steps: steps,
                    activeKcal: activeKcal,
                    sleepMinutes: sleepMinutes,
                    sleepSegments: sleepSegments,
                    onTapSleep: { showSleepDetail = true })

                // PESO
                SectionHeader("Peso")
                WeighInCard(week: WeighInWeekMath.compute(weighIns: health.weighIns))

                SupplementsSection()

                // COMIDAS
                SectionHeader("Comidas") {
                    Button { router.logFood(on: mealsDay) } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "plus")
                            Text("Añadir")
                        }
                        .font(.body(14, weight: .medium))
                        .foregroundStyle(Color.brandText)
                    }
                    .buttonStyle(.plain)
                    .disabled(mealsDay > Calendar.current.startOfDay(for: .now))
                    .opacity(mealsDay > Calendar.current.startOfDay(for: .now) ? 0.35 : 1)
                }
                MealsWeekStrip(selectedDay: $mealsDay)
                MealsSection(day: mealsDay)
                    .id(mealsDay)
            }
            .frame(maxWidth: Metrics.contentMaxWidth)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, Metrics.hPadding)
            .padding(.vertical, 20)
        }
        .screenBackground()
        .refreshable { await forceSync() }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            // Tras medianoche la tira cambia de rango: volver a hoy si mirábamos "hoy".
            let today = Calendar.current.startOfDay(for: .now)
            if let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: today),
               mealsDay == yesterday || MealsWeekRange.weekOffset(of: mealsDay) < MealsWeekRange.offsets.lowerBound {
                mealsDay = today
            }
        }
        .sheet(isPresented: $showGoalSheet) {
            TodayGoalSheet(
                baseGoalKcal: baseGoalKcal ?? 0,
                activityBonus: activityBonus,
                activeKcalToday: health.activeKcalToday(),
                avgActiveKcal: health.avgActiveKcalExcludingToday(),
                eatenKcal: eatenKcal,
                macros: macros,
                balance: weeklyBalance,
                hint: energyHint
            )
        }
        .sheet(isPresented: $showSleepDetail) {
            SleepDetailSheet(insight: health.sleepInsight())
        }
    }

    /// "hace un momento" para refrescos recientes; relativo para el resto.
    private func updatedText(_ date: Date) -> String {
        -date.timeIntervalSinceNow < 60 ? "hace un momento" : Fmt.relative(date)
    }

    /// Fuerza sincronización con Salud + recálculo de comidas (pull-to-refresh).
    private func forceSync() async {
        await health.refresh()
        await foodTotals.refreshToday()
        await foodTotals.refreshRecent(daysBack: 90)
    }

    // MARK: - Header (§9.1)

    /// Cuánto le queda a la firma. Solo grita cuando de verdad toca renovarla.
    @ViewBuilder
    private var expiryBadge: some View {
        if let days = BuildExpiry.daysLeft() {
            let urgent = days <= BuildExpiry.warningThresholdDays
            let label = days < 0 ? "caducada"
                      : (days == 0 ? "caduca hoy" : "\(days) d")
            Text(label.uppercased())
                .font(.body(10, weight: .bold))
                .tracking(0.6)
                .foregroundStyle(urgent ? Color.destructive : Color.mutedForeground)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background((urgent ? Color.destructive : Color.mutedForeground).opacity(0.12),
                            in: .capsule)
                .accessibilityLabel(days < 0 ? "La firma ha caducado"
                                             : "Quedan \(days) días de firma")
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(Fmt.longDate(Date()).uppercased())
                        .font(.body(12, weight: .medium))
                        .tracking(1.2)
                        .foregroundStyle(Color.mutedForeground)
                    expiryBadge
                }
                if let last = health.lastRefreshedAt {
                    Text("Actualizado \(updatedText(last))")
                        .font(.body(12))
                        .foregroundStyle(Color.mutedForeground)
                }
            }
            Spacer()
            HStack(spacing: 10) {
                AppearanceButton()
                AvatarButton()
            }
        }
    }

    private static func todayBounds() -> (Date, Date) {
        var cal = Calendar.current
        cal.timeZone = .current
        let start = cal.startOfDay(for: Date())
        let end = cal.date(byAdding: .day, value: 1, to: start) ?? start
        return (start, end)
    }
}

#Preview {
    let container = try! ModelContainer(
        for: UserProfile.self, FoodLog.self, SavedMeal.self,
        configurations: ModelConfiguration(isStoredInMemoryOnly: true)
    )
    return TodayView()
        .environment(HealthMetricsStore())
        .environment(FoodTotalsStore(context: container.mainContext))
        .environment(AppRouter())
        .environment(AppSettings())
        .modelContainer(container)
}
