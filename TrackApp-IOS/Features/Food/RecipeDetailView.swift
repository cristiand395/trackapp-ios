//
//  RecipeDetailView.swift
//  TrackApp-IOS
//
//  Ficha de una receta: foto del plato (IA), macros por porción, cantidad,
//  «Agregar a <toma>», ingredientes enlazados a su guardado y pasos que se
//  tachan al tocarlos (mockup previews/2026-12-08-recetas.html).
//

import SwiftUI
import SwiftData

struct RecipeDetailView: View {
    @Bindable var meal: SavedMeal
    var onLogged: () -> Void

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(FoodTotalsStore.self) private var foodTotals
    @Query private var allMeals: [SavedMeal]

    @State private var photo: UIImage?
    @State private var photoLoading = false
    @State private var photoError: String?
    @State private var quantity: Double = 1
    /// Gramos de la unidad elegida en «Porción»; nil = la porción de la receta.
    @State private var unitG: Double?
    /// Pasos tachados (solo en memoria).
    @State private var done: Set<Int> = []
    @State private var detailMeal: SavedMeal?
    @State private var editing = false
    @State private var errorMessage: String?

    private var servingG: Double { Double(meal.servingG) }
    private var items: [FoodBreakdownItem] { meal.breakdown ?? [] }
    private var isDairy: Bool { meal.name.localizedCaseInsensitiveContains("(lácteo)") }
    private var currentSlot: MealSlot { MealSlot.at(minute: RecipesList.minuteOfDay(.now)) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                summaryCard
                amountCard
                if let errorMessage {
                    Text(errorMessage).font(.body(13)).foregroundStyle(Color.destructive)
                }
                if !items.isEmpty {
                    SectionHeader("Ingredientes · toca para ver la ficha")
                    Card { VStack(spacing: 0) { ForEach(Array(items.enumerated()), id: \.offset) { ingredientRow($0.offset, $0.element) } } }
                }
                SectionHeader("Preparación")
                Card { stepsList }
            }
            .frame(maxWidth: Metrics.contentMaxWidth)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Metrics.hPadding)
            .padding(.vertical, 16)
        }
        .screenBackground()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { Button("Editar") { editing = true } }
        }
        .sheet(item: $detailMeal) { ProductDetailView(meal: $0) }
        .sheet(isPresented: $editing) { SavedMealEditor(meal: meal, onDone: { editing = false }) }
        .task { await loadPhoto(regenerate: false) }
    }

    // MARK: - Foto y resumen

    private var summaryCard: some View {
        VStack(spacing: 0) {
            hero
            VStack(spacing: 0) {
                Text(meal.name.capitalizedFirst)
                    .font(.display(26))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                if let slot = MealSlot(rawValue: meal.slot) {
                    let time = MealSlot.minutes(meal.suggestedTime) != nil ? meal.suggestedTime : slot.defaultTime
                    Label("\(slot.label) · \(RecipesList.shortTime(time))", systemImage: "clock")
                        .font(.body(15, weight: .medium))
                        .padding(.top, 8)
                }
                if meal.prepNight {
                    Label("Se prepara la noche antes", systemImage: "moon.fill")
                        .font(.body(13, weight: .medium))
                        .foregroundStyle(Color.sleepDeep)
                        .padding(.top, 6)
                }
                Text("Datos por 1 porción (\(Fmt.grams(servingG)) g)")
                    .font(.body(13))
                    .foregroundStyle(Color.mutedForeground)
                    .padding(.top, 14).padding(.bottom, 10)
                macroTiles
                macroBar.padding(.top, 16)
            }
            .padding(.horizontal, 16).padding(.top, 18).padding(.bottom, 16)
        }
        .background(Color.card, in: .rect(cornerRadius: Radius.card))
        .clipShape(.rect(cornerRadius: Radius.card))
        .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Color.hairline))
    }

    private var hero: some View {
        ZStack {
            LinearGradient(colors: [Color.muted.opacity(0.4), Color.muted], startPoint: .topLeading, endPoint: .bottomTrailing)
            if let photo {
                Image(uiImage: photo).resizable().scaledToFill()
            } else if photoLoading {
                VStack(spacing: 8) {
                    ProgressView()
                    Text("Creando la foto del plato…").font(.body(12)).foregroundStyle(Color.mutedForeground)
                }
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "fork.knife").font(.system(size: 34)).foregroundStyle(Color.mutedForeground)
                    if let photoError {
                        Text(photoError).font(.body(12)).foregroundStyle(Color.mutedForeground)
                            .multilineTextAlignment(.center).padding(.horizontal, 24)
                    }
                    Button("Reintentar") { Task { await loadPhoto(regenerate: true) } }
                        .font(.body(13, weight: .semibold)).foregroundStyle(Color.brandText)
                }
            }
        }
        .frame(height: 230)
        .frame(maxWidth: .infinity)
        .clipped()
        .overlay(alignment: .topLeading) {
            if !isDairy {
                Label("Sin lácteos", systemImage: "checkmark.circle.fill")
                    .font(.body(13, weight: .semibold))
                    .foregroundStyle(.black)
                    .labelStyle(TintedIconLabel(tint: .green))
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(.white.opacity(0.92), in: .capsule)
                    .padding(14)
            }
        }
        .overlay(alignment: .topTrailing) {
            Button { Task { await loadPhoto(regenerate: true) } } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.body(16, weight: .semibold))
                    .foregroundStyle(.black)
                    .frame(width: 36, height: 36)
                    .background(.white.opacity(0.92), in: .circle)
            }
            .disabled(photoLoading)
            .accessibilityLabel("Generar otra foto")
            .padding(12)
        }
        .overlay(alignment: .bottomTrailing) {
            if photo != nil {
                Text("Imagen generada con IA")
                    .font(.body(10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.8))
                    .shadow(radius: 2)
                    .padding(10)
            }
        }
    }

    private var macroTiles: some View {
        HStack(spacing: 8) {
            tile(Fmt.int(meal.kcal), "kcal", .appForeground)
            tile("\(Fmt.int(Int(meal.proteinG.rounded()))) g", "proteínas", .protein)
            tile("\(Fmt.int(Int(meal.carbsG.rounded()))) g", "carbs", .carbs)
            tile("\(Fmt.int(Int(meal.fatG.rounded()))) g", "grasas", .fat)
        }
    }

    private func tile(_ value: String, _ label: String, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.display(20)).monospacedDigit().foregroundStyle(color)
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(label).font(.body(12)).foregroundStyle(Color.mutedForeground)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Color.appBackground, in: .rect(cornerRadius: 14))
    }

    /// Reparto de las kcal: proteína y carbohidratos a 4 kcal/g, grasa a 9.
    private var macroBar: some View {
        let parts: [(String, Double, Color)] = [
            ("Proteínas", meal.proteinG * 4, .protein), ("Carbohidratos", meal.carbsG * 4, .carbs), ("Grasas", meal.fatG * 9, .fat),
        ]
        let total = max(parts.reduce(0) { $0 + $1.1 }, 1)
        return VStack(spacing: 8) {
            GeometryReader { geo in
                HStack(spacing: 3) {
                    ForEach(parts, id: \.0) { p in
                        Capsule().fill(p.2).frame(width: max(0, (geo.size.width - 6) * p.1 / total))
                    }
                }
            }
            .frame(height: 7)
            HStack {
                ForEach(parts, id: \.0) { p in
                    HStack(spacing: 5) {
                        Circle().fill(p.2).frame(width: 8, height: 8)
                        Text(p.0)
                        Text("\(Int((p.1 / total * 100).rounded())) %").foregroundStyle(Color.mutedForeground)
                    }
                    if p.0 != "Grasas" { Spacer(minLength: 4) }
                }
            }
            .font(.body(12))
            .lineLimit(1).minimumScaleFactor(0.8)
        }
    }

    // MARK: - Cantidad y registrar

    private var unitLabel: String {
        guard let unitG else { return "Porción (\(Fmt.grams(servingG)) g)" }
        if let p = (meal.portions ?? []).first(where: { $0.grams == unitG }) { return "\(p.name.capitalizedFirst) (\(Fmt.grams(unitG)) g)" }
        return "\(Fmt.grams(unitG)) g"
    }

    private var amountCard: some View {
        Card {
            VStack(spacing: 12) {
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Cantidad").font(.body(13, weight: .semibold))
                        Menu {
                            ForEach([0.5, 1, 1.5, 2, 3], id: \.self) { q in Button(Self.qty(q)) { quantity = q } }
                        } label: { box(Self.qty(quantity)) }
                    }
                    .frame(width: 72)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Porción").font(.body(13, weight: .semibold))
                        Menu {
                            Button("Porción (\(Fmt.grams(servingG)) g)") { unitG = nil }
                            ForEach(meal.portions ?? []) { p in
                                Button("\(p.name.capitalizedFirst) (\(Fmt.grams(p.grams)) g)") { unitG = p.grams }
                            }
                            Button("100 g") { unitG = 100 }
                            Button("1 g") { unitG = 1 }
                        } label: {
                            box(unitLabel, chevron: true)
                        }
                    }
                }
                HStack(spacing: 1) {
                    Button("Agregar a \(currentSlot.label)") { log(at: .now) }
                        .font(.body(16, weight: .semibold))
                        .foregroundStyle(Color.primaryForeground)
                        .frame(maxWidth: .infinity, minHeight: Metrics.minHitTarget)
                        .background(Color.brand, in: UnevenRoundedRectangle(topLeadingRadius: 22, bottomLeadingRadius: 22))
                    Menu {
                        ForEach(MealSlot.allCases.filter { $0 != currentSlot }, id: \.self) { slot in
                            Button("Agregar a \(slot.label) (\(RecipesList.shortTime(slot.defaultTime)))") { log(at: time(of: slot)) }
                        }
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.body(15, weight: .semibold))
                            .foregroundStyle(Color.primaryForeground)
                            .frame(width: 52, height: Metrics.minHitTarget)
                            .background(Color.brand, in: UnevenRoundedRectangle(bottomTrailingRadius: 22, topTrailingRadius: 22))
                    }
                    .accessibilityLabel("Agregar a otra toma")
                }
            }
        }
    }

    /// "1", "1,5": sin decimales de más.
    private static func qty(_ q: Double) -> String { q.formatted(.number.locale(Fmt.locale)) }

    private func box(_ text: String, chevron: Bool = false) -> some View {
        HStack(spacing: 8) {
            Text(text).lineLimit(1).minimumScaleFactor(0.8)
            if chevron { Image(systemName: "chevron.down").font(.body(12, weight: .semibold)) }
        }
        .font(.body(15))
        .foregroundStyle(Color.appForeground)
        .frame(maxWidth: .infinity, minHeight: 42)
        .background(Color.appBackground, in: .rect(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.hairline))
    }

    /// Hora habitual de esa toma hoy, nunca en el futuro (Salud rechaza muestras futuras).
    private func time(of slot: MealSlot) -> Date {
        let m = MealSlot.minutes(slot.defaultTime) ?? 0
        let date = Calendar.current.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: .now) ?? .now
        return min(date, .now)
    }

    /// Registra como FoodLog, igual que un guardado desde «Guardados».
    private func log(at loggedAt: Date) {
        errorMessage = nil
        let factor = quantity * (unitG ?? servingG) / servingG
        let base = items.isEmpty
            ? [FoodBreakdownItem(name: meal.name, weightG: meal.servingG, kcal: meal.kcal, proteinG: meal.proteinG,
                                 carbsG: meal.carbsG, fatG: meal.fatG, fiberG: meal.fiberG)]
            : items
        let breakdown = FoodMath.scaleBreakdown(base, factor: factor)
        let t = FoodMath.computeTotals(breakdown)
        let entry = FoodLog(loggedAt: loggedAt, foodDescription: meal.name, kcal: t.kcal, proteinG: t.proteinG,
                            carbsG: t.carbsG, fatG: t.fatG, fiberG: t.fiberG, source: .saved, breakdown: breakdown)
        context.insert(entry)
        meal.timesUsed += 1
        meal.lastUsedAt = .now
        do {
            try context.save()
        } catch {
            errorMessage = "No se pudo guardar: \(error.localizedDescription)"
            return
        }
        let id = entry.id
        Task {
            await HealthKitService.shared.saveNutrition(
                foodLogID: id, loggedAt: loggedAt, kcal: t.kcal,
                proteinG: t.proteinG, carbsG: t.carbsG, fatG: t.fatG, fiberG: t.fiberG)
            await foodTotals.refreshToday()
            await foodTotals.refreshRecent(daysBack: 90)
        }
        // Primero se cierra la ficha y luego Registrar comida: con la ficha encima,
        // el dismiss de Registrar comida no hace nada.
        dismiss()
        Task {
            try? await Task.sleep(for: .milliseconds(450))
            onLogged()
        }
    }

    // MARK: - Ingredientes y pasos

    /// El guardado del ingrediente: por su id y, si no lo trae, por nombre.
    private func linked(_ item: FoodBreakdownItem) -> SavedMeal? {
        if let id = item.savedFoodID, let m = allMeals.first(where: { $0.id == id }) { return m }
        return allMeals.first { $0.id != meal.id && $0.name.localizedCaseInsensitiveCompare(item.name) == .orderedSame }
    }

    @ViewBuilder
    private func ingredientRow(_ index: Int, _ item: FoodBreakdownItem) -> some View {
        let target = linked(item)
        if index > 0 { Divider().overlay(Color.hairline) }
        Button { detailMeal = target } label: {
            HStack(spacing: 12) {
                if let target, !target.imageURL.isEmpty {
                    ProductThumb(url: target.imageURL)
                } else {
                    Image(systemName: "carrot")
                        .foregroundStyle(Color.mutedForeground)
                        .frame(width: 40, height: 40)
                        .background(Color.muted, in: .rect(cornerRadius: 10))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name.capitalizedFirst).font(.body(14, weight: .medium)).foregroundStyle(Color.appForeground)
                        .multilineTextAlignment(.leading)
                    let origin = target?.originLabel ?? ""
                    Text(origin.isEmpty ? "\(item.kcal) kcal" : "\(origin) · \(item.kcal) kcal")
                        .font(.body(12)).foregroundStyle(Color.mutedForeground)
                }
                Spacer(minLength: 8)
                Text("\(item.weightG) g").font(.body(14, weight: .semibold)).monospacedDigit()
                if target != nil {
                    Image(systemName: "chevron.right").font(.body(12, weight: .semibold)).foregroundStyle(Color.mutedForeground)
                }
            }
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(target == nil)
    }

    private var stepsList: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(RecipeSteps.parse(meal.steps).enumerated()), id: \.offset) { i, line in
                switch line {
                case .heading(let text):
                    Text(text).font(.body(13, weight: .semibold)).foregroundStyle(Color.mutedForeground)
                        .padding(.top, i == 0 ? 0 : 12).padding(.bottom, 4)
                case .step(let number, let text):
                    let isDone = done.contains(i)
                    Button {
                        if isDone { done.remove(i) } else { done.insert(i) }
                    } label: {
                        HStack(alignment: .top, spacing: 12) {
                            ZStack {
                                Circle().fill(isDone ? Color.protein : Color.accentTinted)
                                if isDone {
                                    Image(systemName: "checkmark").font(.body(12, weight: .bold)).foregroundStyle(.white)
                                } else {
                                    Text("\(number)").font(.body(13, weight: .semibold)).foregroundStyle(Color.brandText)
                                }
                            }
                            .frame(width: 26, height: 26)
                            Text(text)
                                .font(.body(14))
                                .strikethrough(isDone)
                                .foregroundStyle(isDone ? Color.mutedForeground : Color.appForeground)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(isDone ? "Marcado como hecho" : "Toca para tacharlo")
                }
            }
        }
    }

    // MARK: - Foto

    private func loadPhoto(regenerate: Bool) async {
        if !regenerate, photo == nil { photo = RecipePhotoStore.cached(meal) }
        guard regenerate || photo == nil else { return }
        photoLoading = true
        photoError = nil
        defer { photoLoading = false }
        do {
            let image = try await RecipePhotoStore.image(for: meal, regenerate: regenerate)
            photo = image
            try? context.save()   // photoPath nuevo: sube a Supabase en la próxima sincronización
        } catch {
            if photo == nil { photoError = error.localizedDescription }
        }
    }
}

/// Etiqueta con el icono de otro color que el texto.
private struct TintedIconLabel: LabelStyle {
    var tint: Color
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon.foregroundStyle(tint)
            configuration.title
        }
    }
}
