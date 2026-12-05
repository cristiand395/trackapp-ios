//
//  MealsSection.swift
//  TrackApp-IOS
//
//  Sección Comidas de Hoy (§9.7): lista de comidas del día seleccionado en
//  MealsWeekStrip con acciones (repetir / borrar) o caja punteada vacía.
//  "Añadir" → tab Comidas con la fecha del día. Los días futuros no admiten
//  registros (Salud rechaza muestras futuras): muestran el plan semanal.
//

import SwiftUI
import SwiftData

struct MealsSection: View {
    @Environment(\.modelContext) private var context
    @Environment(AppRouter.self) private var router
    @Environment(FoodTotalsStore.self) private var foodTotals

    @Query private var meals: [FoodLog]
    @Query(sort: \WeekPlan.createdAt, order: .reverse) private var plans: [WeekPlan]
    @Query private var dayFlags: [FoodDayFlag]

    let day: Date
    /// Objetivo actual (sin el extra por actividad): referencia para los días que no son hoy.
    var goalKcal: Int? = nil
    var goals = TodayMacros()

    @State private var pendingDelete: DeleteTarget?
    @State private var editTarget: EditTarget?

    private struct EditTarget: Identifiable { let id: UUID; let meal: FoodLog }
    // Captura el nombre como texto para no leer el modelo tras borrarlo (evita crash SwiftData).
    private struct DeleteTarget: Identifiable { let id: UUID; let name: String; let meal: FoodLog }

    init(day: Date = .now, goalKcal: Int? = nil, goals: TodayMacros = TodayMacros()) {
        let (start, end) = FoodTotalsStore.bounds(for: day)
        self.day = start
        self.goalKcal = goalKcal
        self.goals = goals
        _meals = Query(
            filter: #Predicate<FoodLog> { $0.loggedAt >= start && $0.loggedAt < end },
            sort: \.loggedAt, order: .reverse
        )
        let key = DayKey.string(start)
        _dayFlags = Query(filter: #Predicate<FoodDayFlag> { $0.day == key })
    }

    var body: some View {
        Group {
            if meals.isEmpty && isFuture {
                futureDay
            } else if meals.isEmpty {
                DashedEmptyBox(action: { router.logFood(on: day) }) {
                    VStack(spacing: 4) {
                        Text("Sin comidas registradas")
                            .font(.body(14, weight: .medium))
                            .foregroundStyle(Color.appForeground)
                        Text("Toca para añadir la primera")
                            .font(.body(12))
                            .foregroundStyle(Color.mutedForeground)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Card(padding: 0) {
                        VStack(spacing: 0) {
                            ForEach(Array(meals.enumerated()), id: \.element.id) { index, meal in
                                if index > 0 {
                                    Divider().overlay(Color.hairline).padding(.leading, 16)
                                }
                                Button { editTarget = EditTarget(id: meal.id, meal: meal) } label: {
                                    MealRow(meal: meal, onRepeat: { repeatMeal(meal) })
                                }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    Button { editTarget = EditTarget(id: meal.id, meal: meal) } label: {
                                        Label("Editar", systemImage: "pencil")
                                    }
                                    Button { repeatMeal(meal) } label: {
                                        Label("Repetir", systemImage: "arrow.counterclockwise")
                                    }
                                    Button(role: .destructive) {
                                        pendingDelete = DeleteTarget(id: meal.id, name: meal.foodDescription, meal: meal)
                                    } label: {
                                        Label("Borrar", systemImage: "trash")
                                    }
                                }
                            }
                        }
                    }
                    incompleteToggle
                }
            }
        }
        .confirmationDialog(
            pendingDelete.map { "¿Borrar «\($0.name)»?" } ?? "",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Borrar", role: .destructive) { if let t = pendingDelete { delete(t) } }
            Button("Cancelar", role: .cancel) { pendingDelete = nil }
        }
        .sheet(item: $editTarget) { target in
            EditMealView(meal: target.meal)
        }
    }

    // MARK: - Día incompleto

    private var isIncomplete: Bool { dayFlags.first?.incomplete ?? false }

    /// Marca el día como incompleto para que no cuente al estimar el gasto.
    private var incompleteToggle: some View {
        Toggle(isOn: Binding(get: { isIncomplete }, set: setIncomplete)) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Faltan comidas este día")
                    .font(.body(13, weight: .medium))
                    .foregroundStyle(Color.appForeground)
                Text(isIncomplete
                     ? "No cuenta para calcular tu gasto: un día a medias parecería un día de comer poco."
                     : "Márcalo si se te olvidó registrar algo y ya no te acuerdas.")
                    .font(.body(11))
                    .foregroundStyle(Color.mutedForeground)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .tint(Color.brandText)
        .padding(.horizontal, 4)
        .padding(.top, 4)
    }

    private func setIncomplete(_ on: Bool) {
        if on, dayFlags.isEmpty {
            context.insert(FoodDayFlag(day: DayKey.string(day)))
        } else if on {
            dayFlags.forEach { $0.incomplete = true }
        } else {
            dayFlags.forEach { context.delete($0) }
        }
        try? context.save()
        Task { await foodTotals.refreshRecent(daysBack: 90) }
    }

    // MARK: - Día futuro

    private var isFuture: Bool { day > Calendar.current.startOfDay(for: .now) }

    /// Clave del plan semanal ("lunes"…"domingo") para el día mostrado.
    private var planDayKey: String {
        let keys = ["domingo", "lunes", "martes", "miercoles", "jueves", "viernes", "sabado"]
        return keys[Calendar.current.component(.weekday, from: day) - 1]
    }

    private var plannedMeals: [PlannedMeal] {
        guard let plan = plans.first, let ids = plan.schedule[planDayKey] else { return [] }
        let byID = Dictionary(plan.meals.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return ids.compactMap { byID[$0] }
    }

    @ViewBuilder
    private var futureDay: some View {
        let plannedMeals = plannedMeals   // decodifica el JSON del plan: una vez
        if plannedMeals.isEmpty {
            DashedEmptyBox(action: nil) {
                VStack(spacing: 4) {
                    Text("Día futuro")
                        .font(.body(14, weight: .medium))
                        .foregroundStyle(Color.appForeground)
                    Text("Podrás registrar comidas cuando llegue el día")
                        .font(.body(12))
                        .foregroundStyle(Color.mutedForeground)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text("Plan semanal · \(Fmt.int(plannedMeals.reduce(0) { $0 + $1.kcal })) kcal")
                    .font(.body(12, weight: .medium))
                    .foregroundStyle(Color.mutedForeground)
                Card(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(plannedMeals.enumerated()), id: \.offset) { index, meal in
                            if index > 0 { Divider().overlay(Color.hairline).padding(.leading, 16) }
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(meal.slot.capitalizedFirst) · \(meal.title)")
                                    .font(.body(13, weight: .medium))
                                    .foregroundStyle(Color.appForeground)
                                Text("\(meal.kcal) kcal · P \(Fmt.decimal(meal.proteinG))g")
                                    .font(.body(11))
                                    .foregroundStyle(Color.mutedForeground)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Acciones

    private func repeatMeal(_ meal: FoodLog) {
        let copy = FoodLog(
            loggedAt: .now,
            foodDescription: meal.foodDescription,
            kcal: meal.kcal, proteinG: meal.proteinG, carbsG: meal.carbsG, fatG: meal.fatG,
            fiberG: meal.fiberG, source: .manual, breakdown: meal.breakdown
        )
        context.insert(copy)
        try? context.save()
        let id = copy.id, at = copy.loggedAt, kcal = copy.kcal
        let p = copy.proteinG, c = copy.carbsG, f = copy.fatG, fib = copy.fiberG
        Task {
            await HealthKitService.shared.saveNutrition(foodLogID: id, loggedAt: at, kcal: kcal,
                                                        proteinG: p, carbsG: c, fatG: f, fiberG: fib)
            await foodTotals.refreshToday(); await foodTotals.refreshRecent(daysBack: 90)
        }
    }

    private func delete(_ target: DeleteTarget) {
        let id = target.id
        pendingDelete = nil           // soltar la referencia ANTES de borrar (evita leer modelo borrado)
        context.delete(target.meal)
        try? context.save()
        Task {
            await HealthKitService.shared.deleteNutrition(foodLogID: id)
            await foodTotals.refreshToday(); await foodTotals.refreshRecent(daysBack: 90)
        }
    }
}

// MARK: - Totales del día elegido

/// Kcal y macros de un día que no es hoy (hoy lo enseña la tarjeta de energía).
struct DayTotalsCard: View {
    @Query private var meals: [FoodLog]
    let goalKcal: Int?
    let goals: TodayMacros

    init(day: Date, goalKcal: Int?, goals: TodayMacros) {
        let (start, end) = FoodTotalsStore.bounds(for: day)
        self.goalKcal = goalKcal
        self.goals = goals
        _meals = Query(filter: #Predicate<FoodLog> { $0.loggedAt >= start && $0.loggedAt < end })
    }

    var body: some View {
        let sum = { (v: (FoodLog) -> Double) in Int(meals.reduce(0.0) { $0 + v($1) }.rounded()) }
        var m = goals
        m.protein.eaten = sum(\.proteinG)
        m.carbs.eaten = sum(\.carbsG)
        m.fat.eaten = sum(\.fatG)
        m.fiber.eaten = sum(\.fiberG)
        let kcal = meals.reduce(0) { $0 + $1.kcal }
        return Card {
            HStack(alignment: .center, spacing: 16) {
                VStack(spacing: 2) {
                    Text(Fmt.int(kcal))
                        .font(.display(30))
                        .monospacedDigit()
                        .foregroundStyle(Color.appForeground)
                    Text(goalKcal.map { "de \(Fmt.int($0)) kcal" } ?? "kcal")
                        .font(.body(12))
                        .foregroundStyle(Color.mutedForeground)
                }
                .frame(maxWidth: .infinity)
                CompactMacrosSummary(macros: m)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

// MARK: - Editar comida registrada

private struct EditMealView: View {
    let meal: FoodLog
    @Environment(\.dismiss) private var dismiss
    @State private var draft: FoodDraft

    init(meal: FoodLog) {
        self.meal = meal
        _draft = State(initialValue: .fromLog(meal))
    }

    @Environment(\.modelContext) private var context

    /// El registro no guarda de qué guardado salió: se busca por nombre para
    /// recuperar sus unidades (rebanada, pieza…) sin cambiar los gramos actuales.
    private func loadPortions() {
        guard draft.portions.isEmpty, draft.baseTotalWeightG != nil else { return }
        let name = meal.foodDescription
        let descriptor = FetchDescriptor<SavedMeal>(predicate: #Predicate { $0.name == name })
        let found = (try? context.fetch(descriptor))?.first { !($0.portions ?? []).isEmpty }
        draft.portions = (found?.portions ?? []).filter { $0.grams > 0 }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                FoodPreviewView(
                    draft: draft,
                    loggedAt: meal.loggedAt,
                    editing: meal,
                    onDiscard: { dismiss() },
                    onSaved: { dismiss() }
                )
                .padding(.horizontal, Metrics.hPadding)
                .padding(.vertical, 16)
            }
            .background(Color.appBackground)
            .scrollDismissesKeyboard(.interactively)
            .keyboardDoneToolbar()
            .navigationTitle("Editar comida")
            .navigationBarTitleDisplayMode(.inline)
            .task { loadPortions() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
            }
        }
    }
}

// MARK: - Fila de comida

private struct MealRow: View {
    let meal: FoodLog
    var onRepeat: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(meal.foodDescription)
                    .font(.body(14))
                    .foregroundStyle(Color.appForeground)
                    .lineLimit(1)
                    .truncationMode(.tail)

                HStack(spacing: 10) {
                    Text(Fmt.time(meal.loggedAt))
                        .foregroundStyle(Color.mutedForeground)
                    macroDot(.protein, meal.proteinG)
                    macroDot(.carbs, meal.carbsG)
                    macroDot(.fat, meal.fatG)
                }
                .font(.body(12))
                .monospacedDigit()
            }

            Spacer(minLength: 8)

            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(Fmt.int(meal.kcal))
                    .font(.display(18))
                    .monospacedDigit()
                    .foregroundStyle(Color.appForeground)
                Text("kcal")
                    .font(.body(11))
                    .foregroundStyle(Color.mutedForeground)
            }
        }
        .padding(16)
        .contentShape(Rectangle())
    }

    private func macroDot(_ color: Color, _ grams: Double) -> some View {
        HStack(spacing: 3) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text("\(Int(grams.rounded()))g")
                .foregroundStyle(Color.mutedForeground)
        }
    }
}
