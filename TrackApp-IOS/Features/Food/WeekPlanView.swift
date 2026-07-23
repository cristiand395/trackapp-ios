//
//  WeekPlanView.swift
//  TrackApp-IOS
//
//  Plan semanal de comidas: eliges los huecos del día (desayuno/comida/cena/
//  entremeses) y en qué guardados basarlo (selección múltiple); la IA genera una
//  rotación de 7 días alineada con tu objetivo PROYECTADO (calculado al momento,
//  no el del lunes pasado) + lista de la compra agregada.
//

import SwiftUI
import SwiftData

struct WeekPlanView: View {
    @Environment(\.modelContext) private var context
    @Environment(HealthMetricsStore.self) private var health
    @Environment(FoodTotalsStore.self) private var foodTotals
    @Query private var profiles: [UserProfile]
    @Query(sort: [SortDescriptor(\SavedMeal.timesUsed, order: .reverse), SortDescriptor(\SavedMeal.name)])
    private var savedMeals: [SavedMeal]
    @Query private var pantryItems: [PantryItem]
    @Query(sort: \WeekPlan.createdAt, order: .reverse) private var plans: [WeekPlan]

    // Configuración
    @State private var breakfastOn = true
    @State private var lunchOn = true
    @State private var dinnerOn = true
    @State private var snacks = 1
    @State private var selectedFoods: Set<UUID> = []
    @State private var showConfig = false

    @State private var isGenerating = false
    @State private var errorMessage: String?
    @State private var mealToLog: FoodDraft?

    private var profile: UserProfile? { profiles.first }
    private var plan: WeekPlan? { plans.first }
    private static let dayOrder = ["lunes", "martes", "miercoles", "jueves", "viernes", "sabado", "domingo"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                targetHeader

                if plan == nil || showConfig {
                    configSection
                } else if let plan {
                    planSection(plan)
                }

                if let errorMessage {
                    Text(errorMessage).font(.body(13)).foregroundStyle(Color.destructive)
                }
            }
            .frame(maxWidth: Metrics.contentMaxWidth)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Metrics.hPadding)
            .padding(.vertical, 16)
        }
        .background(Color.appBackground)
        .navigationTitle("Plan semanal")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $mealToLog) { draft in
            NavigationStack {
                ScrollView {
                    FoodPreviewView(draft: draft, loggedAt: .now,
                                    onDiscard: { mealToLog = nil },
                                    onSaved: { mealToLog = nil })
                        .padding(.horizontal, Metrics.hPadding)
                        .padding(.vertical, 16)
                }
                .background(Color.appBackground)
                .navigationTitle("Registrar del plan")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { mealToLog = nil } }
                }
            }
        }
    }

    // MARK: - Objetivo proyectado

    /// Objetivo calculado AHORA con el motor adaptativo (proyección del lunes).
    private func projectedTarget() -> (kcal: Int, protein: Int, isProjection: Bool) {
        if let adaptive = AdaptiveMaintenance.estimate(kcalByDay: foodTotals.kcalByDay, weighIns: health.weighIns),
           let w = health.latestWeighIn?.weightKg {
            let navy = BodyFat.navyMale(
                waistCm: health.waistSamples.max(by: { $0.date < $1.date })?.cm,
                neckCm: profile?.neckCm, heightCm: profile?.heightCm)
            let fat = BodyFat.blended(bia: health.latestWeighIn?.bodyFatPct, navy: navy) ?? 18
            let wt = WaistTrendMath.compute(samples: health.waistSamples)
            let t = AdaptiveGoal.compute(
                maintenanceKcal: adaptive.maintenanceKcal,
                weightKg: w, workingFatPct: fat,
                goalWeightKg: profile?.goalWeightKg ?? w,
                observedRateKgPerWeek: adaptive.weeklyRateRawKg,
                waistCmPerWeek: wt.slopeCmPerDay.map { $0 * 7 })
            return (t.kcal, t.proteinG, true)
        }
        return (profile?.goalKcal ?? 2500, profile?.goalProteinG ?? 130, false)
    }

    private var targetHeader: some View {
        let t = projectedTarget()
        return Card {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Objetivo diario del plan").font(.body(13, weight: .medium)).foregroundStyle(Color.mutedForeground)
                    Spacer()
                    Text("\(Fmt.int(t.kcal)) kcal · \(t.protein) g prot")
                        .font(.body(15, weight: .bold)).monospacedDigit().foregroundStyle(Color.brandText)
                }
                Text(t.isProjection
                     ? "Proyección calculada ahora con tus datos (≈ lo que aplicará el lunes; el ajuste semanal está acotado a ±150 kcal y lo absorben las porciones, no la compra)."
                     : "Usando tu objetivo guardado (aún sin datos para proyectar).")
                    .font(.body(11)).foregroundStyle(Color.mutedForeground)
            }
        }
    }

    // MARK: - Configuración

    private var configSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader("Comidas del día")
            Card {
                VStack(spacing: 10) {
                    Toggle("Desayuno", isOn: $breakfastOn).tint(Color.brand)
                    Divider().overlay(Color.hairline)
                    Toggle("Comida", isOn: $lunchOn).tint(Color.brand)
                    Divider().overlay(Color.hairline)
                    Toggle("Cena", isOn: $dinnerOn).tint(Color.brand)
                    Divider().overlay(Color.hairline)
                    HStack {
                        Text("Entremeses")
                        Spacer()
                        Stepper(value: $snacks, in: 0...3) {
                            Text("\(snacks)").font(.body(15, weight: .medium)).monospacedDigit()
                        }
                        .fixedSize()
                    }
                }
                .font(.body(14))
            }

            SectionHeader("Basado en tus guardados")
            Text("Elige los que quieres que el plan use como base (opcional, selección múltiple). También usará tu alimentación base.")
                .font(.body(12)).foregroundStyle(Color.mutedForeground)
            if savedMeals.isEmpty {
                Text("No tienes guardados todavía.").font(.body(12)).foregroundStyle(Color.mutedForeground)
            } else {
                Card(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(savedMeals.prefix(25).enumerated()), id: \.element.id) { index, meal in
                            if index > 0 { Divider().overlay(Color.hairline).padding(.leading, 16) }
                            foodRow(meal)
                        }
                    }
                }
            }

            Button(action: generate) {
                Label(isGenerating ? "Generando plan…" : "Generar plan semanal", systemImage: "sparkles")
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(isGenerating || slots.isEmpty)

            if plan != nil {
                Button("Cancelar") { showConfig = false }
                    .buttonStyle(SecondaryButtonStyle())
            }
        }
    }

    private func foodRow(_ meal: SavedMeal) -> some View {
        let selected = selectedFoods.contains(meal.id)
        return Button {
            if selected { selectedFoods.remove(meal.id) } else { selectedFoods.insert(meal.id) }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.body(20))
                    .foregroundStyle(selected ? Color.brand : Color.mutedForeground)
                VStack(alignment: .leading, spacing: 2) {
                    Text(meal.name.capitalizedFirst).font(.body(14, weight: .medium))
                        .foregroundStyle(Color.appForeground).lineLimit(1)
                    Text("\(meal.kcal) kcal · P \(Fmt.decimal(meal.proteinG))g\(meal.kind == .supplement ? " / 100g" : "")")
                        .font(.body(11)).monospacedDigit().foregroundStyle(Color.mutedForeground)
                }
                Spacer()
            }
            .padding(12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var slots: [String] {
        var out: [String] = []
        if breakfastOn { out.append("desayuno") }
        if lunchOn { out.append("comida") }
        if dinnerOn { out.append("cena") }
        out.append(contentsOf: Array(repeating: "entremés", count: snacks))
        return out
    }

    private func generate() {
        errorMessage = nil
        guard let gemini = GeminiClient.fromKeychain() else {
            errorMessage = "Configura tu API key de Gemini en Ajustes."
            return
        }
        let t = projectedTarget()
        let chosen = savedMeals.filter { selectedFoods.contains($0.id) }
        let foodLines = chosen.map { meal -> String in
            let baseW = (meal.breakdown ?? []).reduce(0) { $0 + $1.weightG }
            let ref = meal.kind == .supplement ? "por 100 g" : (baseW > 0 ? "ración \(baseW) g" : "por ración")
            return "«\(meal.name)» (\(ref)): \(meal.kcal) kcal, P \(Fmt.decimal(meal.proteinG))g, C \(Fmt.decimal(meal.carbsG))g, G \(Fmt.decimal(meal.fatG))g"
        }
        isGenerating = true
        Task {
            do {
                let parse = try await gemini.generateWeekPlan(
                    targetKcal: t.kcal, targetProteinG: t.protein, slots: slots,
                    savedFoods: foodLines, baseIngredients: pantryItems.map(\.name),
                    avoid: profile?.avoidedFoods)
                let meals = parse.meals.map { m in
                    PlannedMeal(id: m.id, slot: m.slot, title: m.title, items: m.items.map { i in
                        PlannedItem(name: i.name, grams: Int(i.grams.rounded()),
                                    kcal: Int(i.kcal.rounded()),
                                    proteinG: FoodMath.round1(i.protein_g ?? 0),
                                    carbsG: FoodMath.round1(i.carbs_g ?? 0),
                                    fatG: FoodMath.round1(i.fat_g ?? 0))
                    })
                }
                // Un solo plan activo: borra los anteriores.
                for old in plans { context.delete(old) }
                context.insert(WeekPlan(targetKcal: t.kcal, targetProteinG: t.protein,
                                        meals: meals, schedule: parse.schedule,
                                        shopping: parse.shopping_list?.map { ShoppingSection(category: $0.category, entries: $0.entries) } ?? [],
                                        note: parse.note))
                try? context.save()
                showConfig = false
            } catch {
                errorMessage = (error as? GeminiError)?.errorDescription
                    ?? "No se pudo generar: \(String(error.localizedDescription.prefix(180)))"
            }
            isGenerating = false
        }
    }

    // MARK: - Plan generado

    private func planSection(_ plan: WeekPlan) -> some View {
        let mealsByID = Dictionary(uniqueKeysWithValues: plan.meals.map { ($0.id, $0) })
        return VStack(alignment: .leading, spacing: 14) {
            if let note = plan.note, !note.isEmpty {
                Text(note).font(.body(12)).foregroundStyle(Color.mutedForeground)
            }

            ForEach(Self.dayOrder, id: \.self) { day in
                if let ids = plan.schedule[day], !ids.isEmpty {
                    dayCard(day: day, meals: ids.compactMap { mealsByID[$0] })
                }
            }

            if !plan.shopping.isEmpty {
                SectionHeader("Lista de la compra (semana)")
                Card {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(plan.shopping, id: \.category) { section in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(section.category.uppercased())
                                    .font(.body(11, weight: .semibold)).tracking(0.8)
                                    .foregroundStyle(Color.brandText)
                                ForEach(section.entries, id: \.self) { entry in
                                    Text("· \(entry)").font(.body(13)).foregroundStyle(Color.appForeground)
                                }
                            }
                        }
                    }
                }
            }

            Text("Generado \(Fmt.shortDate(plan.createdAt)) · objetivo \(Fmt.int(plan.targetKcal)) kcal")
                .font(.body(11)).foregroundStyle(Color.mutedForeground)
            Button {
                showConfig = true
            } label: {
                Label("Regenerar plan", systemImage: "arrow.clockwise")
            }
            .buttonStyle(SecondaryButtonStyle())
        }
    }

    private func dayCard(day: String, meals: [PlannedMeal]) -> some View {
        let total = meals.reduce(0) { $0 + $1.kcal }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(day.capitalizedFirst).font(.body(14, weight: .semibold)).foregroundStyle(Color.appForeground)
                Spacer()
                Text("\(Fmt.int(total)) kcal").font(.body(12)).monospacedDigit().foregroundStyle(Color.mutedForeground)
            }
            Card(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(Array(meals.enumerated()), id: \.offset) { index, meal in
                        if index > 0 { Divider().overlay(Color.hairline).padding(.leading, 16) }
                        mealRow(meal)
                    }
                }
            }
        }
    }

    private func mealRow(_ meal: PlannedMeal) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(meal.slot.capitalizedFirst) · \(meal.title)")
                    .font(.body(13, weight: .medium)).foregroundStyle(Color.appForeground)
                Text("\(meal.kcal) kcal · P \(Fmt.decimal(meal.proteinG))g · " +
                     meal.items.map { "\($0.name) \($0.grams)g" }.joined(separator: ", "))
                    .font(.body(11)).foregroundStyle(Color.mutedForeground)
                    .lineLimit(2)
            }
            Spacer(minLength: 6)
            Button {
                logMeal(meal)
            } label: {
                Image(systemName: "plus.circle.fill").font(.body(22)).foregroundStyle(Color.brand)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Registrar \(meal.title)")
        }
        .padding(12)
    }

    /// Abre el preview para registrar una comida del plan (editable antes de guardar).
    private func logMeal(_ meal: PlannedMeal) {
        let items = meal.items.map {
            FoodBreakdownItem(name: $0.name, weightG: $0.grams, kcal: $0.kcal,
                              proteinG: $0.proteinG, carbsG: $0.carbsG, fatG: $0.fatG)
        }
        mealToLog = FoodDraft(name: meal.title, items: items, source: .manual)
    }
}
