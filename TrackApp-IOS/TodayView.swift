//
//  TodayView.swift
//  TrackApp-IOS
//
//  Pestaña "Alimentación": resumen del día (energía + macros) y comidas. La
//  tarjeta de energía abre el detalle (actividad, sueño, pesaje, objetivo y
//  balance); el engranaje abre los ajustes de comida; "Añadir" abre Registrar
//  comida dentro de la misma pestaña.
//
//  Todos los valores proceden de SwiftData, HealthKit y del motor de objetivos;
//  cuando falta un dato se muestra su estado vacío en vez de inventar una muestra.
//

import SwiftUI
import SwiftData

struct TodayView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(HealthMetricsStore.self) private var health
    @Environment(FoodTotalsStore.self) private var foodTotals
    @Environment(AppRouter.self) private var router
    @Environment(AppSettings.self) private var settings

    @Query private var profiles: [UserProfile]
    @Query private var todaysMeals: [FoodLog]

    @State private var showGoalSheet = false
    @State private var showSleepDetail = false
    @State private var showLogFood = false
    @State private var showFoodSettings = false
    init() {
        let (start, end) = FoodTotalsStore.bounds(for: .now)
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
                let logged = AdaptiveMaintenance.coverage(kcalByDay: foodTotals.kcalByDay).loggedDays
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
        // Cada lectura de objetivo recalcula la proyección: leer una vez.
        let baseKcal = baseGoalKcal, goalP = goalProteinG, eaten = eatenMacros
        let goalFatG = baseKcal.map { Int((Double($0) * 0.25 / 9).rounded()) }
        let goalCarbsG: Int? = {
            guard let base = baseKcal, let p = goalP, let f = goalFatG else { return nil }
            return Int(((Double(base) - Double(p) * 4 - Double(f) * 9) / 4).rounded())
        }()
        var m = TodayMacros()
        m.protein = .init(eaten: eaten.p, goal: goalP)
        m.carbs = .init(eaten: eaten.c, goal: goalCarbsG)
        m.fat = .init(eaten: eaten.f, goal: goalFatG)
        m.fiber = .init(eaten: eaten.fib,
                        goal: baseKcal.map { NutritionTargets.fiber(forKcal: $0) })
        return m
    }

    // MARK: - Body

    var body: some View {
        // Cada lectura recalcula la proyección del objetivo: una por render.
        let baseGoalKcal = baseGoalKcal, macros = macros
        ScrollView {
            VStack(alignment: .leading, spacing: Metrics.sectionSpacing) {
                header

                if let warning = StoreRecovery.warning {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                        Text(warning).font(.body(13, weight: .medium))
                    }
                    .foregroundStyle(Color.destructive)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.destructive.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                }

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

                // Día elegido arriba; debajo, energía (hoy) o totales (otro día),
                // Comida / Suplementos y la lista de comidas. El día vive en
                // TodayDay, así que cambiarlo no vuelve a evaluar toda la pantalla.
                TodayDay(goalKcal: baseGoalKcal, goals: macros) {
                    EnergyCard(
                        eatenKcal: eatenKcal,
                        baseGoalKcal: baseGoalKcal,
                        adjustedGoalKcal: adjustedGoal,
                        macros: macros,
                        onTapGoal: { showGoalSheet = true },
                        onConfigureGoal: { showFoodSettings = true }
                    )
                }
            }
            .frame(maxWidth: Metrics.contentMaxWidth)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, Metrics.hPadding)
            .padding(.top, 20)
            .padding(.bottom, 84)   // la última tarjeta queda por encima del botón del coach
        }
        .screenBackground()
        .refreshable { await forceSync() }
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
            ) {
                // Actividad, sueño y peso viven dentro del detalle de energía.
                ActivitySection(
                    steps: steps,
                    activeKcal: activeKcal,
                    sleepMinutes: sleepMinutes,
                    sleepSegments: sleepSegments,
                    weighIn: WeighInWeekMath.compute(weighIns: health.weighIns),
                    onTapSleep: { showSleepDetail = true })
                .sheet(isPresented: $showSleepDetail) {
                    SleepDetailSheet(insight: health.sleepInsight())
                }
            }
        }
        .navigationDestination(isPresented: $showLogFood) { FoodView() }
        .navigationDestination(isPresented: $showFoodSettings) { SettingsView(scope: .food) }
        // "Añadir" (aquí o desde una acción rápida) deja el día en el router.
        .onAppear { if router.pendingFoodDay != nil { showLogFood = true } }
        .onChange(of: router.pendingFoodDay) { _, day in if day != nil { showLogFood = true } }
    }

    /// Fuerza sincronización con Salud + recálculo de comidas (pull-to-refresh).
    private func forceSync() async {
        await CloudSync.shared.pullFromClaude(context: modelContext) // comidas que apuntó Claude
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
                LastRefreshedText()
            }
            Spacer()
            HStack(spacing: 10) {
                Button { showFoodSettings = true } label: {
                    Image(systemName: "gearshape.fill")
                        .font(.body(17, weight: .semibold))
                        .foregroundStyle(Color.appForeground)
                        .frame(width: 40, height: 40)
                        .background(Color.card, in: .circle)
                        .overlay(Circle().strokeBorder(Color.hairline))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Ajustes de alimentación")
                AppearanceButton()
                AvatarButton()
            }
        }
    }
}

/// "Actualizado hace…" lee la hora del último refresco por su cuenta: cambia en
/// cada sincronización y, leída desde TodayView, repintaba la pantalla entera.
private struct LastRefreshedText: View {
    @Environment(HealthMetricsStore.self) private var health

    var body: some View {
        if let last = health.lastRefreshedAt {
            // "hace un momento" para refrescos recientes; relativo para el resto.
            Text("Actualizado \(-last.timeIntervalSinceNow < 60 ? "hace un momento" : Fmt.relative(last))")
                .font(.body(12))
                .foregroundStyle(Color.mutedForeground)
        }
    }
}

/// Día elegido con su tarjeta, los botones Comida / Suplementos y sus comidas.
private struct TodayDay<Energy: View>: View {
    let goalKcal: Int?
    let goals: TodayMacros
    @ViewBuilder let energy: () -> Energy

    /// Día mostrado (inicio del día); navegable una semana completa hacia atrás
    /// y otra hacia delante con MealsWeekStrip.
    @State private var day = Calendar.current.startOfDay(for: .now)

    var body: some View {
        let cal = Calendar.current
        MealsWeekStrip(selectedDay: $day)
        if cal.isDateInToday(day) {
            energy()
        } else if day < cal.startOfDay(for: .now) {
            DayTotalsCard(day: day, goalKcal: goalKcal, goals: goals)
                .id(day)
        }
        DayActions(day: day)
            .id(day)
        SectionHeader("Comidas")
        MealsSection(day: day, goalKcal: goalKcal, goals: goals)
            .id(day)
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
