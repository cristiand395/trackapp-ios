//
//  ShoppingPlanView.swift
//  TrackApp-IOS
//
//  Plan de compra: eliges los días que quieres cubrir y qué guardados comes cada
//  uno de esos días (todos los elegidos se repiten en TODOS los días), y sale
//  cuánto hay que comprar y cuánto se gasta al día. Cálculo determinista, sin IA:
//  las cantidades de la compra no son opinables.
//

import SwiftUI
import SwiftData

struct ShoppingPlanView: View {
    @Environment(\.modelContext) private var context
    @Environment(HealthMetricsStore.self) private var health
    @Environment(FoodTotalsStore.self) private var foodTotals
    @Query private var profiles: [UserProfile]
    @Query(sort: [SortDescriptor(\SavedMeal.timesUsed, order: .reverse),
                  SortDescriptor(\SavedMeal.name)])
    private var allSavedMeals: [SavedMeal]
    @Query(sort: \ShoppingPlan.createdAt, order: .reverse) private var plans: [ShoppingPlan]

    /// Días marcados (1 = domingo … 7 = sábado, como Calendar).
    @State private var selectedDays: Set<Int> = [2, 3, 4, 5, 6, 7, 1]
    /// Alimentos elegidos. El CUÁNTO lo decide el reparto, no el usuario.
    @State private var selectedFoods: Set<UUID> = []
    /// Reparto automático para cuadrar el objetivo. Al apagarlo se pueden retocar
    /// las raciones a mano partiendo de las que propuso el reparto.
    @State private var autoDistribute = true
    @State private var manualServings: [UUID: Double] = [:]
    @State private var showConfig = false
    @State private var errorMessage: String?

    private var profile: UserProfile? { profiles.first }
    private var plan: ShoppingPlan? { plans.first }
    private var target: GoalProjection.Result {
        GoalProjection.current(weighIns: health.weighIns, waistSamples: health.waistSamples,
                               kcalByDay: foodTotals.kcalByDay,
                               healthTDEE: health.averageTDEE(),
                               stepsByDay: health.stepsByDay, profile: profile)
    }

    /// Reparto propuesto para la selección actual.
    private var solved: ShoppingPlanSolver.Result {
        let t = target
        let foods = savedMeals.filter { selectedFoods.contains($0.id) }.map { meal -> ShoppingPlanSolver.Food in
            let f = servingFactor(meal)
            return ShoppingPlanSolver.Food(id: meal.id,
                                           kcal: Int((Double(meal.kcal) * f).rounded()),
                                           proteinG: meal.proteinG * f,
                                           fatG: meal.fatG * f,
                                           cap: cap(for: meal))
        }
        return ShoppingPlanSolver.distribute(foods: foods, targetKcal: t.kcal, targetProteinG: t.proteinG)
    }

    /// Raciones que se aplican: las del reparto, o las retocadas a mano.
    private var servingsByFood: [UUID: Double] {
        autoDistribute ? solved.servings : manualServings
    }

    /// Tope de raciones/día que impone el límite de gramos del alimento.
    private func cap(for meal: SavedMeal) -> Double {
        guard meal.maxPerDayG > 0, meal.servingG > 0 else { return ShoppingPlanSolver.maxServings }
        return min(ShoppingPlanSolver.maxServings, Double(meal.maxPerDayG) / Double(meal.servingG))
    }

    /// ¿El reparto se ha quedado pegado al tope de este alimento?
    private func isCapped(_ meal: SavedMeal, servings: Double) -> Bool {
        meal.maxPerDayG > 0 && servings >= cap(for: meal) - 0.001
    }

    /// Los suplementos guardan sus macros por 100 g: se pasan a la ración real.
    private func servingFactor(_ meal: SavedMeal) -> Double {
        meal.kind == .supplement ? Double(meal.servingG) / 100.0 : 1.0
    }

    /// Los de "mi alimentación base" primero: son los que casi siempre se compran.
    private var savedMeals: [SavedMeal] {
        // Partición, no sorted: preserva el orden por uso/nombre dentro de cada grupo.
        allSavedMeals.filter(\.isStaple) + allSavedMeals.filter { !$0.isStaple }
    }
    private var dayCount: Int { selectedDays.count }

    /// Lunes primero, como se lee un calendario aquí.
    private static let weekOrder = [2, 3, 4, 5, 6, 7, 1]
    private static let dayInitials: [Int: String] = [2: "L", 3: "M", 4: "X", 5: "J", 6: "V", 7: "S", 1: "D"]
    private static let dayNames: [Int: String] = [2: "lunes", 3: "martes", 4: "miércoles", 5: "jueves",
                                                  6: "viernes", 7: "sábado", 1: "domingo"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if plan == nil || showConfig {
                    configSection
                } else if let plan {
                    resultSection(plan)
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
        .navigationTitle("Plan de compra")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Configuración

    private var configSection: some View {
        // El reparto resuelve el solver y la proyección: una vez por evaluación, no por fila.
        let servings = servingsByFood
        return VStack(alignment: .leading, spacing: 14) {
            SectionHeader("Días que cubre la compra")
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        ForEach(Self.weekOrder, id: \.self) { day in
                            dayChip(day)
                        }
                    }
                    Text(dayCount == 0
                         ? "Marca al menos un día."
                         : "\(dayCount) \(dayCount == 1 ? "día" : "días"). Cada uno lleva todos los alimentos que elijas abajo.")
                        .font(.body(11)).foregroundStyle(Color.mutedForeground)
                }
            }

            SectionHeader("Qué quieres comer esos días")
            if savedMeals.isEmpty {
                Text("No tienes alimentos guardados todavía. Guarda alguno desde el registro de comidas y vuelve aquí.")
                    .font(.body(12)).foregroundStyle(Color.mutedForeground)
            } else {
                Text("Marca los alimentos y la app calcula cuánto de cada uno necesitas al día para cuadrar tu objetivo. La cantidad aparece a la derecha de cada uno.")
                    .font(.body(12)).foregroundStyle(Color.mutedForeground)
                Card(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(savedMeals.enumerated()), id: \.element.id) { index, meal in
                            if index > 0 { Divider().overlay(Color.hairline).padding(.leading, 16) }
                            foodRow(meal, servings: servings[meal.id])
                        }
                    }
                }
            }

            if !selectedFoods.isEmpty {
                Card {
                    VStack(alignment: .leading, spacing: 6) {
                        Toggle("Repartir las cantidades por mí", isOn: $autoDistribute)
                            .tint(Color.brand).font(.body(14))
                        Text(autoDistribute
                             ? "La app decide las raciones de cada alimento para acercarse a tus kcal y proteína."
                             : "Ajusta tú las raciones con los botones de cada alimento.")
                            .font(.body(11)).foregroundStyle(Color.mutedForeground)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .onChange(of: autoDistribute) { _, isAuto in
                    // Al pasar a manual se parte de lo que propuso el reparto.
                    if !isAuto { manualServings = solved.servings }
                }

                dailySummary(servings: servings)
            }

            Button(action: build) {
                Label("Calcular la compra", systemImage: "cart.fill")
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(selectedDays.isEmpty || selectedFoods.isEmpty)

            if plan != nil {
                Button("Cancelar") { showConfig = false }
                    .buttonStyle(SecondaryButtonStyle())
            }
        }
    }

    private func dayChip(_ day: Int) -> some View {
        let on = selectedDays.contains(day)
        return Button {
            if on { selectedDays.remove(day) } else { selectedDays.insert(day) }
        } label: {
            Text(Self.dayInitials[day] ?? "?")
                .font(.body(13, weight: .semibold))
                .foregroundStyle(on ? Color.white : Color.mutedForeground)
                .frame(maxWidth: .infinity)
                .frame(height: 36)
                .background(on ? Color.brand : Color.appBackground, in: .rect(cornerRadius: Radius.base))
                .overlay(RoundedRectangle(cornerRadius: Radius.base)
                    .strokeBorder(on ? Color.clear : Color.hairline))
        }
        .buttonStyle(.plain)
    }

    private func foodRow(_ meal: SavedMeal, servings: Double?) -> some View {
        let selected = selectedFoods.contains(meal.id)
        return VStack(spacing: 0) {
            Button {
                if selected {
                    selectedFoods.remove(meal.id)
                    manualServings[meal.id] = nil
                } else {
                    selectedFoods.insert(meal.id)
                    manualServings[meal.id] = 1
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.body(20))
                        .foregroundStyle(selected ? Color.brand : Color.mutedForeground)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(meal.name.capitalizedFirst)
                                .font(.body(14, weight: .medium))
                                .foregroundStyle(Color.appForeground).lineLimit(1)
                            if meal.isStaple {
                                Text("BASE").font(.body(9, weight: .bold)).tracking(0.5)
                                    .foregroundStyle(Color.brandText)
                                    .padding(.horizontal, 5).padding(.vertical, 1)
                                    .background(Color.brand.opacity(0.14), in: .rect(cornerRadius: 4))
                            }
                        }
                        Text(subtitle(for: meal))
                            .font(.body(11)).monospacedDigit()
                            .foregroundStyle(Color.mutedForeground)
                    }
                    Spacer()
                    // Lo que la app ha decidido que comas de esto cada día.
                    if selected, let servings {
                        VStack(alignment: .trailing, spacing: 1) {
                            Text(amountLabel(meal, servings: servings))
                                .font(.body(13, weight: .bold)).monospacedDigit()
                                .foregroundStyle(Color.brandText)
                            if isCapped(meal, servings: servings) {
                                Text("en el tope").font(.body(10))
                                    .foregroundStyle(Color.carbs)
                            }
                        }
                    }
                }
                .padding(12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if selected {
                HStack(spacing: 10) {
                    Text("Máx. g/día").font(.body(12)).foregroundStyle(Color.mutedForeground)
                    Spacer()
                    TextField("Sin límite", text: Binding(
                        get: { meal.maxPerDayG > 0 ? String(meal.maxPerDayG) : "" },
                        set: { meal.maxPerDayG = min(9999, Int($0.filter(\.isNumber).prefix(4)) ?? 0) }
                    ))
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .font(.body(12)).monospacedDigit()
                    .frame(width: 88)
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .background(Color.appBackground, in: .rect(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.hairline))
                }
                .padding(.horizontal, 12).padding(.bottom, autoDistribute ? 12 : 8)
            }

            if selected, !autoDistribute, let servings {
                HStack(spacing: 10) {
                    Text("Ajustar raciones").font(.body(12)).foregroundStyle(Color.mutedForeground)
                    Spacer()
                    Text("\(Fmt.decimal(servings))").font(.body(12, weight: .medium))
                        .monospacedDigit().foregroundStyle(Color.appForeground)
                    Stepper("") {
                        manualServings[meal.id] = min(cap(for: meal), servings + ShoppingPlanSolver.step)
                    } onDecrement: {
                        manualServings[meal.id] = max(min(ShoppingPlanSolver.minServings, cap(for: meal)),
                                                      servings - ShoppingPlanSolver.step)
                    }
                    .labelsHidden()
                }
                .padding(.horizontal, 12).padding(.bottom, 12)
            }
        }
    }

    /// "180 g/día" — y las raciones sólo si no es exactamente una.
    private func amountLabel(_ meal: SavedMeal, servings: Double) -> String {
        let grams = Int((Double(meal.servingG) * servings).rounded())
        if servings == 1 { return "\(Fmt.int(grams)) g/día" }
        return "\(Fmt.int(grams)) g/día · \(Fmt.decimal(servings)) rac."
    }

    private func subtitle(for meal: SavedMeal) -> String {
        var parts = ["\(meal.kcal) kcal", "P \(Fmt.decimal(meal.proteinG))g"]
        parts.append(meal.kind == .supplement ? "ración 30 g (base 100 g)" : "ración \(meal.servingG) g")
        if meal.packageG > 0 { parts.append("envase \(Fmt.weight(meal.packageG))") }
        return parts.joined(separator: " · ")
    }

    // MARK: - Resumen diario (antes de calcular)

    /// Qué consigue el reparto: lo que suma al día frente al objetivo, y un aviso
    /// honesto si la selección no da para cuadrarlo por mucho que se ajuste.
    private func dailySummary(servings: [UUID: Double]) -> some View {
        let items = draftItems(servings: servings)
        let kcal = items.reduce(0.0) { $0 + Double($1.kcal) * $1.servingsPerDay }
        let protein = items.reduce(0.0) { $0 + $1.proteinG * $1.servingsPerDay }
        let carbs = items.reduce(0.0) { $0 + $1.carbsG * $1.servingsPerDay }
        let fat = items.reduce(0.0) { $0 + $1.fatG * $1.servingsPerDay }
        let fiber = items.reduce(0.0) { $0 + $1.fiberG * $1.servingsPerDay }
        let t = target
        let pct = t.kcal > 0 ? Int((kcal * 100 / Double(t.kcal)).rounded()) : 0
        let short = kcal < Double(t.kcal) * 0.95
        let over = kcal > Double(t.kcal) * 1.05
        let proteinShort = protein < Double(t.proteinG) * 0.95
        let fatFloor = ShoppingPlanSolver.minFatShareOfKcal * Double(t.kcal) / 9
        let fatShort = fat < fatFloor
        let capped = savedMeals.filter { selectedFoods.contains($0.id) }
            .filter { isCapped($0, servings: servings[$0.id] ?? 0) }
        let gap = Int((kcal - Double(t.kcal)).rounded())
        return VStack(alignment: .leading, spacing: 10) {
            Card {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Con este reparto, cada día")
                            .font(.body(13, weight: .medium)).foregroundStyle(Color.mutedForeground)
                        Spacer()
                        Text("\(pct)%").font(.body(15, weight: .bold)).monospacedDigit()
                            .foregroundStyle(short || over ? Color.carbs : Color.brandText)
                    }
                    Text("\(Fmt.int(Int(kcal.rounded()))) kcal")
                        .font(.display(24)).monospacedDigit()
                        .foregroundStyle(Color.appForeground)
                    macroBreakdown(kcal: kcal, protein: protein, carbs: carbs, fat: fat, fiber: fiber)
                    Divider().overlay(Color.hairline)
                    Text("Tu objetivo: \(Fmt.int(t.kcal)) kcal · \(t.proteinG) g prot."
                         + (t.isProjection ? " (proyectado con tus datos de ahora)" : ""))
                        .font(.body(11)).foregroundStyle(Color.mutedForeground)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if short || over {
                // Un tope propio y "no hay comida suficiente" se leen igual en el
                // número: hay que decir cuál de las dos cosas está pasando.
                let cause = capped.isEmpty
                    ? (short
                       ? "Con estos alimentos no se llega aunque se suban las raciones: añade algo más calórico o cuenta con completar el día fuera del plan."
                       : "Estos alimentos se pasan incluso en la ración mínima: quita alguno o ajusta las raciones a mano.")
                    : "Te frena el tope de \(capped.map { $0.name.capitalizedFirst }.joined(separator: ", ")). Súbelo o añade otro alimento."
                warning("\(Fmt.signedInt(gap)) kcal respecto a tu objetivo. " + cause)
            }
            if proteinShort {
                warning("La proteína se queda en \(Fmt.decimal(protein)) g de los \(t.proteinG) g que buscas. Añade una fuente proteica a la selección.")
            }
            if fatShort {
                warning("La grasa se queda en \(Fmt.decimal(fat)) g (mínimo recomendable ≈ \(Fmt.int(Int(fatFloor.rounded()))) g, el 20% de tus kcal). Añade aceite de oliva, aguacate, huevos o frutos secos.")
            }
        }
    }

    // MARK: - Desglose de macros

    /// Macros completos con el % de kcal que aporta cada uno: es lo que permite
    /// comprobar de un vistazo si el reparto cuadra y no solo si suma las kcal.
    private func macroBreakdown(kcal: Double, protein: Double, carbs: Double,
                                fat: Double, fiber: Double) -> some View {
        let atwater = 4 * protein + 4 * carbs + 9 * fat
        func pct(_ grams: Double, _ perGram: Double) -> Int {
            guard atwater > 0 else { return 0 }
            return Int((grams * perGram * 100 / atwater).rounded())
        }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 0) {
                macroCell("P", protein, pct(protein, 4), Color.protein)
                macroCell("C", carbs, pct(carbs, 4), Color.carbs)
                macroCell("G", fat, pct(fat, 9), Color.fat)
                macroCell("Fib", fiber, nil, Color.mutedForeground)
            }
            // Las kcal las suman los alimentos uno a uno; esto comprueba que
            // concuerdan con los macros por 4/4/9 (si no, algún guardado va mal).
            if kcal > 0, atwater > 0 {
                let off = abs(kcal - atwater) / max(kcal, atwater)
                Text(off > 0.10
                     ? "⚠︎ Los macros dan ~\(Fmt.int(Int(atwater.rounded()))) kcal por 4/4/9, no \(Fmt.int(Int(kcal.rounded()))). Revisa los valores de algún guardado."
                     : "Macros y kcal concuerdan (4/4/9 ≈ \(Fmt.int(Int(atwater.rounded()))) kcal).")
                    .font(.body(10))
                    .foregroundStyle(off > 0.10 ? Color.carbs : Color.mutedForeground)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func warning(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.body(13)).foregroundStyle(Color.carbs)
            Text(text).font(.body(11)).foregroundStyle(Color.mutedForeground)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.carbs.opacity(0.10), in: .rect(cornerRadius: Radius.base))
    }

    private func macroCell(_ label: String, _ grams: Double, _ pct: Int?, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.body(10, weight: .semibold)).tracking(0.4)
                .foregroundStyle(color)
            Text("\(Fmt.decimal(grams))g").font(.body(14, weight: .bold))
                .monospacedDigit().foregroundStyle(Color.appForeground)
            Text(pct.map { "\($0)%" } ?? " ")
                .font(.body(10)).monospacedDigit().foregroundStyle(Color.mutedForeground)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Resultado

    private func resultSection(_ plan: ShoppingPlan) -> some View {
        let days = plan.dayCount
        let items = plan.items
        let kcalDay = items.reduce(0.0) { $0 + Double($1.kcal) * $1.servingsPerDay }
        let proteinDay = items.reduce(0.0) { $0 + $1.proteinG * $1.servingsPerDay }
        let carbsDay = items.reduce(0.0) { $0 + $1.carbsG * $1.servingsPerDay }
        let fatDay = items.reduce(0.0) { $0 + $1.fatG * $1.servingsPerDay }
        let fiberDay = items.reduce(0.0) { $0 + $1.fiberG * $1.servingsPerDay }
        return VStack(alignment: .leading, spacing: 14) {
            Card {
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(days) \(days == 1 ? "día" : "días") · \(items.count) \(items.count == 1 ? "alimento" : "alimentos")")
                        .font(.body(15, weight: .bold)).foregroundStyle(Color.appForeground)
                    Text(daysLabel(plan.weekdays))
                        .font(.body(12)).foregroundStyle(Color.mutedForeground)
                        .fixedSize(horizontal: false, vertical: true)
                    Divider().overlay(Color.hairline).padding(.vertical, 2)
                    Text("CADA DÍA").font(.body(10, weight: .semibold)).tracking(0.8)
                        .foregroundStyle(Color.mutedForeground)
                    Text("\(Fmt.int(Int(kcalDay.rounded()))) kcal")
                        .font(.display(24)).monospacedDigit()
                        .foregroundStyle(Color.appForeground)
                    macroBreakdown(kcal: kcalDay, protein: proteinDay, carbs: carbsDay,
                                   fat: fatDay, fiber: fiberDay)
                    Divider().overlay(Color.hairline).padding(.vertical, 2)
                    Text("En total, los \(days) \(days == 1 ? "día" : "días"): "
                         + "\(Fmt.int(Int((kcalDay * Double(days)).rounded()))) kcal · "
                         + "P \(Fmt.decimal(proteinDay * Double(days)))g · "
                         + "C \(Fmt.decimal(carbsDay * Double(days)))g · "
                         + "G \(Fmt.decimal(fatDay * Double(days)))g · "
                         + "Fib \(Fmt.decimal(fiberDay * Double(days)))g")
                        .font(.body(11)).monospacedDigit().foregroundStyle(Color.mutedForeground)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            SectionHeader("Comprar")
            Card(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        if index > 0 { Divider().overlay(Color.hairline).padding(.leading, 16) }
                        buyRow(item, days: days)
                    }
                }
            }

            ShareLink(item: shareText(plan)) {
                Label("Compartir la lista", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(SecondaryButtonStyle())

            Button("Cambiar días o alimentos") {
                loadFrom(plan)
                showConfig = true
            }
            .buttonStyle(SecondaryButtonStyle())

            Text("Creado el \(plan.createdAt.formatted(date: .abbreviated, time: .shortened)).")
                .font(.body(11)).foregroundStyle(Color.mutedForeground)
        }
    }

    private func buyRow(_ item: ShoppingPlanItem, days: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(item.name.capitalizedFirst)
                    .font(.body(14, weight: .medium)).foregroundStyle(Color.appForeground)
                Spacer()
                Text(Fmt.weight(Int(item.totalG(days: days).rounded())))
                    .font(.body(14, weight: .bold)).monospacedDigit()
                    .foregroundStyle(Color.brandText)
            }
            if let packs = item.packages(days: days) {
                let left = item.leftoverG(days: days) ?? 0
                Text("Comprar \(packs) \(packs == 1 ? "envase" : "envases") de \(Fmt.weight(item.packageG))"
                     + (left >= 1 ? " · sobran \(Fmt.weight(Int(left.rounded())))" : " · justo"))
                    .font(.body(11)).monospacedDigit().foregroundStyle(Color.appForeground)
            }
            Text("\(Fmt.decimal(item.totalServings(days: days))) raciones · "
                 + "\(Fmt.decimal(item.servingsPerDay))/día (\(Fmt.int(Int(item.gramsPerDay.rounded()))) g)")
                .font(.body(11)).monospacedDigit().foregroundStyle(Color.mutedForeground)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func daysLabel(_ weekdays: [Int]) -> String {
        let names = Self.weekOrder.filter { weekdays.contains($0) }.compactMap { Self.dayNames[$0] }
        return names.isEmpty ? "Sin días" : names.joined(separator: ", ").capitalizedFirst
    }

    /// Texto para compartir: qué comprar y, debajo, cuánto se come al día de
    /// cada cosa — la lista sirve en el súper, las raciones sirven en la cocina.
    private func shareText(_ plan: ShoppingPlan) -> String {
        let days = plan.dayCount
        let items = plan.items
        var lines = ["Plan de compra — \(days) \(days == 1 ? "día" : "días") (\(daysLabel(plan.weekdays)))", ""]

        lines.append("COMPRAR")
        for item in items {
            var line = "• \(item.name.capitalizedFirst): \(Fmt.weight(Int(item.totalG(days: days).rounded())))"
            if let packs = item.packages(days: days) {
                line += " — \(packs) \(packs == 1 ? "envase" : "envases") de \(Fmt.weight(item.packageG))"
            }
            lines.append(line)
        }

        lines.append("")
        lines.append("CADA DÍA")
        for item in items {
            let grams = Int(item.gramsPerDay.rounded())
            let servings = item.servingsPerDay
            let detail = servings == 1 ? "" : " (\(Fmt.decimal(servings)) rac.)"
            lines.append("• \(item.name.capitalizedFirst): \(Fmt.int(grams)) g\(detail)")
        }

        let kcal = items.reduce(0.0) { $0 + Double($1.kcal) * $1.servingsPerDay }
        let protein = items.reduce(0.0) { $0 + $1.proteinG * $1.servingsPerDay }
        let carbs = items.reduce(0.0) { $0 + $1.carbsG * $1.servingsPerDay }
        let fat = items.reduce(0.0) { $0 + $1.fatG * $1.servingsPerDay }
        let fiber = items.reduce(0.0) { $0 + $1.fiberG * $1.servingsPerDay }
        lines.append("→ \(Fmt.int(Int(kcal.rounded()))) kcal · P \(Fmt.decimal(protein))g · "
                     + "C \(Fmt.decimal(carbs))g · G \(Fmt.decimal(fat))g · Fib \(Fmt.decimal(fiber))g")
        return lines.joined(separator: "\n")
    }

    // MARK: - Construcción

    /// Líneas del plan a partir de la selección actual, con los valores por
    /// ración ya escalados (los suplementos se guardan por 100 g).
    private func draftItems(servings servingsMap: [UUID: Double]) -> [ShoppingPlanItem] {
        savedMeals.compactMap { meal in
            guard selectedFoods.contains(meal.id), let servings = servingsMap[meal.id] else { return nil }
            let isSupp = meal.kind == .supplement
            let factor = servingFactor(meal)
            return ShoppingPlanItem(
                id: meal.id, name: meal.name, isSupplement: isSupp,
                servingsPerDay: servings, servingG: meal.servingG,
                kcal: Int((Double(meal.kcal) * factor).rounded()),
                proteinG: FoodMath.round1(meal.proteinG * factor),
                carbsG: FoodMath.round1(meal.carbsG * factor),
                fatG: FoodMath.round1(meal.fatG * factor),
                fiberG: FoodMath.round1(meal.fiberG * factor),
                packageG: meal.packageG)
        }
    }

    private func build() {
        errorMessage = nil
        let items = draftItems(servings: servingsByFood)
        guard !items.isEmpty, !selectedDays.isEmpty else { return }
        // Un solo plan vigente: el anterior se reemplaza.
        for old in plans { context.delete(old) }
        context.insert(ShoppingPlan(weekdays: Self.weekOrder.filter { selectedDays.contains($0) },
                                    items: items))
        do {
            try context.save()
            showConfig = false
        } catch {
            errorMessage = "No se pudo guardar el plan: \(String(error.localizedDescription.prefix(160)))"
        }
    }

    /// Vuelve a la configuración con lo que tenía el plan guardado. Se entra en
    /// manual: las raciones del plan mandan hasta que se pida repartir de nuevo.
    private func loadFrom(_ plan: ShoppingPlan) {
        selectedDays = Set(plan.weekdays)
        selectedFoods = Set(plan.items.map(\.id))
        manualServings = Dictionary(uniqueKeysWithValues: plan.items.map { ($0.id, $0.servingsPerDay) })
        autoDistribute = false
    }
}
