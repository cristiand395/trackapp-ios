//
//  SavedMealsManagerView.swift
//  TrackApp-IOS
//
//  "Comidas guardadas" (§10.5): creación manual + listas de suplementos y comidas
//  con edición (SavedMealEditor) y borrado.
//

import SwiftUI
import SwiftData

/// Criterio de ordenación de la lista de guardados (se recuerda entre sesiones).
enum SavedMealSort: String, CaseIterable, Identifiable {
    case mostUsed, alphabetical, newest
    var id: String { rawValue }
    var label: String {
        switch self {
        case .mostUsed: "Más usados"
        case .alphabetical: "A-Z"
        case .newest: "Recientes"
        }
    }
}

struct SavedMealsManagerView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppSettings.self) private var settings
    @Query(sort: [
        SortDescriptor(\SavedMeal.timesUsed, order: .reverse),
        SortDescriptor(\SavedMeal.lastUsedAt, order: .reverse),
        SortDescriptor(\SavedMeal.createdAt, order: .reverse)
    ]) private var allMeals: [SavedMeal]

    // Form
    @State private var kind: SavedMealKind = .meal
    @State private var name = ""
    @State private var weightG = 100
    @State private var kcal = 0
    @State private var proteinG: Double = 0
    @State private var carbsG: Double = 0
    @State private var fatG: Double = 0
    @State private var fiberG: Double = 0
    @State private var successMessage: String?
    @State private var storeLink = ""
    @State private var importingStore = false
    @State private var storeError: String?

    // Edición / borrado / recálculo
    @State private var pendingDelete: SavedMeal?
    @State private var recalcingID: UUID?
    @State private var editingMeal: SavedMeal?
    @State private var detailMeal: SavedMeal?
    @State private var pendingRecalc: SavedMeal?
    @AppStorage("savedMealSort") private var sortRaw = SavedMealSort.mostUsed.rawValue

    private var sort: SavedMealSort { SavedMealSort(rawValue: sortRaw) ?? .mostUsed }

    /// El @Query ya viene por "más usados"; los otros criterios se aplican aquí.
    private func sorted(_ items: [SavedMeal]) -> [SavedMeal] {
        switch sort {
        case .mostUsed: return items
        case .alphabetical:
            return items.sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
        case .newest: return items.sorted { $0.createdAt > $1.createdAt }
        }
    }

    private var meals: [SavedMeal] { sorted(allMeals.filter { $0.kind == .meal && $0.steps.isEmpty }) }
    private var recipes: [SavedMeal] { sorted(allMeals.filter { $0.kind == .meal && !$0.steps.isEmpty }) }
    private var supplements: [SavedMeal] { sorted(allMeals.filter { $0.kind == .supplement }) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                storeImportCard
                creationForm

                if !allMeals.isEmpty {
                    Picker("Orden", selection: $sortRaw) {
                        ForEach(SavedMealSort.allCases) { s in Text(s.label).tag(s.rawValue) }
                    }
                    .pickerStyle(.segmented)
                }

                if allMeals.isEmpty {
                    Text("Aún no tienes comidas guardadas.")
                        .font(.body(13))
                        .foregroundStyle(Color.mutedForeground)
                } else {
                    if !recipes.isEmpty {
                        listSection(title: "Recetas", items: recipes, perHundred: false)
                    }
                    if !supplements.isEmpty {
                        listSection(title: "Suplementos", items: supplements, perHundred: true)
                    }
                    if !meals.isEmpty {
                        // El label "Comidas" solo se muestra si hay otra sección.
                        listSection(title: supplements.isEmpty && recipes.isEmpty ? nil : "Comidas", items: meals, perHundred: false)
                    }
                }
            }
            .frame(maxWidth: Metrics.contentMaxWidth)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Metrics.hPadding)
            .padding(.vertical, 20)
        }
        .background(Color.appBackground)
        .scrollDismissesKeyboard(.interactively)
        .keyboardDoneToolbar()
        .navigationTitle("Comidas guardadas")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editingMeal) { meal in
            SavedMealEditor(meal: meal, onDone: { editingMeal = nil })
        }
        .sheet(item: $detailMeal) { meal in ProductDetailView(meal: meal) }
        .confirmationDialog(
            pendingRecalc.map { "¿Recalcular «\($0.name)» con USDA?" } ?? "",
            isPresented: Binding(get: { pendingRecalc != nil }, set: { if !$0 { pendingRecalc = nil } }),
            titleVisibility: .visible
        ) {
            Button("Sobrescribir con USDA", role: .destructive) {
                if let m = pendingRecalc { recalcMeal(m) }
                pendingRecalc = nil
            }
            Button("Cancelar", role: .cancel) { pendingRecalc = nil }
        } message: {
            Text("Se REEMPLAZARÁN kcal, macros y fibra por los valores estimados de USDA. Si los introdujiste tú desde la tabla nutricional del producto, los tuyos son más exactos: cancela y edítalos a mano.")
        }
        .confirmationDialog(
            pendingDelete.map { "¿Borrar «\($0.name)»?" } ?? "",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Borrar", role: .destructive) { if let m = pendingDelete { context.delete(m); try? context.save() }; pendingDelete = nil }
            Button("Cancelar", role: .cancel) { pendingDelete = nil }
        }
    }

    // MARK: - Importar de tienda

    private var storeImportCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                Text("Añadir producto de tienda")
                    .font(.body(12, weight: .medium)).foregroundStyle(Color.mutedForeground)
                HStack(spacing: 8) {
                    TextField("Pega el enlace de tienda.consum.es", text: $storeLink)
                        .textFieldStyle(.plain).keyboardType(.URL)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .padding(10)
                        .background(Color.muted, in: .rect(cornerRadius: 10))
                    Button(action: importStoreProduct) {
                        if importingStore { ProgressView().controlSize(.small) }
                        else { Image(systemName: "arrow.down.circle.fill").font(.title2) }
                    }
                    .foregroundStyle(Color.brandText)
                    .disabled(importingStore || storeLink.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if let storeError {
                    Text(storeError).font(.body(12)).foregroundStyle(Color.destructive)
                }
            }
        }
    }

    /// Crea el guardado (por 100 g) y abre el editor para revisar macros y unidades.
    private func importStoreProduct() {
        importingStore = true
        storeError = nil
        Task {
            defer { importingStore = false }
            do {
                let p = try await StoreProductClient.fetch(storeLink)
                if let existing = allMeals.first(where: { $0.productURL == p.productURL }) {
                    editingMeal = existing
                    storeLink = ""
                    return
                }
                var name = String(p.name.prefix(120))
                if allMeals.contains(where: { $0.name == name }) { name += " (\(p.store))" }
                let n = p.nutrition
                let totals = FoodTotals(kcal: Int((n?.kcal100 ?? 0).rounded()),
                                        proteinG: FoodMath.round1(n?.protein100 ?? 0),
                                        carbsG: FoodMath.round1(n?.carbs100 ?? 0),
                                        fatG: FoodMath.round1(n?.fat100 ?? 0),
                                        fiberG: FoodMath.round1(n?.fiber100 ?? 0))
                let meal = SavedMeal(name: name, kcal: totals.kcal, proteinG: totals.proteinG,
                                     carbsG: totals.carbsG, fatG: totals.fatG, fiberG: totals.fiberG,
                                     breakdown: [FoodBreakdownItem(name: name, weightG: 100, kcal: totals.kcal,
                                                                   proteinG: totals.proteinG, carbsG: totals.carbsG,
                                                                   fatG: totals.fatG, fiberG: totals.fiberG)])
                meal.brand = p.brand
                meal.store = p.store
                meal.productURL = p.productURL
                meal.imageURL = p.imageURL
                meal.packageG = p.packageG
                meal.ingredients = n?.ingredients ?? ""
                context.insert(meal)
                try context.save()
                storeLink = ""
                editingMeal = meal
            } catch {
                storeError = error.localizedDescription
            }
        }
    }

    // MARK: - Form de creación

    private var creationForm: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                Picker("Tipo", selection: $kind) {
                    Text("Comida").tag(SavedMealKind.meal)
                    Text("Suplemento").tag(SavedMealKind.supplement)
                }
                .pickerStyle(.segmented)

                Text(kind == .supplement ? "Valores por 100g" : "Valores de la porción")
                    .font(.body(12, weight: .medium))
                    .foregroundStyle(Color.mutedForeground)

                TextField(kind == .supplement ? "Nombre (ej: Proteína Whey)" : "Nombre (ej: Tortilla de 2 huevos)", text: $name)
                    .textFieldStyle(.plain)
                    .padding(10)
                    .background(Color.muted, in: .rect(cornerRadius: 10))

                HStack(spacing: 8) {
                    if kind == .meal {
                        LabeledIntField(label: "g", value: $weightG)
                    }
                    LabeledIntField(label: "kcal", value: $kcal)
                    LabeledDecimalField(label: "P", value: $proteinG)
                    LabeledDecimalField(label: "C", value: $carbsG)
                    LabeledDecimalField(label: "G", value: $fatG)
                    LabeledDecimalField(label: "Fib", value: $fiberG)
                }

                Button(kind == .supplement ? "Guardar suplemento" : "Guardar comida", action: saveManual)
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)

                if let successMessage {
                    Text(successMessage)
                        .font(.body(12))
                        .foregroundStyle(Color.brandText)
                }
            }
        }
    }

    private func saveManual() {
        let trimmed = String(name.prefix(120)).trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        let w = kind == .supplement ? 100 : weightG
        let breakdown = [FoodBreakdownItem(name: trimmed, weightG: w, kcal: kcal,
                                           proteinG: FoodMath.round1(proteinG),
                                           carbsG: FoodMath.round1(carbsG),
                                           fatG: FoodMath.round1(fatG),
                                           fiberG: FoodMath.round1(fiberG))]
        // Upsert por nombre — solo dentro del MISMO tipo: convertir una comida en
        // suplemento (o al revés) destruiría su historial y sus valores base.
        let descriptor = FetchDescriptor<SavedMeal>(predicate: #Predicate { $0.name == trimmed })
        if let existing = try? context.fetch(descriptor).first {
            guard existing.kind == kind else {
                successMessage = "Ya existe \(existing.kind == .supplement ? "un suplemento" : "una comida") llamado «\(trimmed)»: usa otro nombre."
                return
            }
            existing.kcal = kcal
            existing.proteinG = FoodMath.round1(proteinG)
            existing.carbsG = FoodMath.round1(carbsG)
            existing.fatG = FoodMath.round1(fatG)
            existing.fiberG = FoodMath.round1(fiberG)
            existing.breakdown = breakdown
        } else {
            context.insert(SavedMeal(name: trimmed, kind: kind, kcal: kcal,
                                     proteinG: FoodMath.round1(proteinG),
                                     carbsG: FoodMath.round1(carbsG),
                                     fatG: FoodMath.round1(fatG),
                                     fiberG: FoodMath.round1(fiberG), breakdown: breakdown))
        }
        try? context.save()
        let message = "\(kind == .supplement ? "Suplemento" : "Comida") guardado «\(trimmed)»"
        successMessage = message
        Task {
            try? await Task.sleep(for: .seconds(2))
            if successMessage == message { successMessage = nil }
        }
        // Reset del form
        name = ""; kcal = 0; proteinG = 0; carbsG = 0; fatG = 0; fiberG = 0; weightG = 100
    }

    // MARK: - Listas

    @ViewBuilder
    private func listSection(title: String?, items: [SavedMeal], perHundred: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                Text(title.uppercased())
                    .font(.body(12, weight: .semibold))
                    .tracking(1.2)
                    .foregroundStyle(Color.mutedForeground)
            }
            Card(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, meal in
                        if index > 0 { Divider().overlay(Color.hairline).padding(.leading, 16) }
                        row(meal, perHundred: perHundred)
                    }
                }
            }
        }
    }

    private func row(_ meal: SavedMeal, perHundred: Bool) -> some View {
        HStack(spacing: 10) {
            if !meal.imageURL.isEmpty { ProductThumb(url: meal.imageURL) }
            VStack(alignment: .leading, spacing: 3) {
                // Tocar nombre/macros abre el editor de valores.
                Button { if meal.isStoreProduct { detailMeal = meal } else { editingMeal = meal } } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            Text(meal.name.capitalizedFirst)
                                .font(.body(14, weight: .medium))
                                .foregroundStyle(Color.appForeground)
                                .lineLimit(1)
                            Image(systemName: "square.and.pencil")
                                .font(.body(10)).foregroundStyle(Color.mutedForeground)
                        }
                        Text(macroLine(meal) + (perHundred ? " / 100g" : ""))
                            .font(.body(12))
                            .monospacedDigit()
                            .foregroundStyle(Color.mutedForeground)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if let warning = sanityMessage(meal) {
                    HStack(spacing: 5) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.body(11))
                            .foregroundStyle(Color.carbs)
                        Text(warning)
                            .font(.body(11))
                            .foregroundStyle(Color.mutedForeground)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                // Recalcular SIEMPRE disponible (los guardados antiguos no tienen
                // fibra: se rellena al volver a consultar USDA).
                if !(meal.breakdown ?? []).isEmpty {
                    Button { pendingRecalc = meal } label: {
                        if recalcingID == meal.id {
                            ProgressView().controlSize(.small)
                        } else {
                            // Acción destructiva: presentación discreta y con
                            // confirmación (sobrescribe valores introducidos a mano).
                            Label("Recalcular con USDA", systemImage: "arrow.clockwise")
                                .font(.body(11))
                                .foregroundStyle(Color.mutedForeground)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(recalcingID != nil)
                }
            }
            Spacer(minLength: 8)
            Button { toggleQuickAction(meal) } label: {
                Image(systemName: meal.isQuickAction ? "star.fill" : "star")
                    .foregroundStyle(meal.isQuickAction ? Color.carbs : Color.mutedForeground)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(meal.isQuickAction ? "Quitar de acciones rápidas" : "Añadir a acciones rápidas")
            Button { pendingDelete = meal } label: {
                Image(systemName: "trash").foregroundStyle(Color.destructive)
            }.buttonStyle(.plain)
        }
        .padding(16)
    }

    private func toggleQuickAction(_ meal: SavedMeal) {
        meal.isQuickAction.toggle()
        try? context.save()
        QuickActionsUpdater.refresh(context: context, mode: settings.quickActionMode)
    }

    // MARK: - Datos sospechosos + recálculo (por alimento, nunca en lote)

    /// Primer aviso de coherencia del guardado (nil = todo bien).
    private func sanityMessage(_ meal: SavedMeal) -> String? {
        let items = meal.breakdown ?? [FoodBreakdownItem(
            name: meal.name, weightG: 0, kcal: meal.kcal,
            proteinG: meal.proteinG, carbsG: meal.carbsG, fatG: meal.fatG,
            fiberG: meal.fiberG)]
        return FoodSanity.check(items).first?.message
    }

    /// Re-consulta USDA y SOBRESCRIBE los valores. Solo desde el diálogo de
    /// confirmación: los valores que el usuario copió de una tabla nutricional son
    /// más exactos que la estimación de USDA.
    private func recalcMeal(_ meal: SavedMeal) {
        guard recalcingID == nil else { return }
        recalcingID = meal.id
        Task {
            var items = meal.breakdown ?? []
            var changed = false
            for i in items.indices {
                if let updated = await NutritionRecalc.recalc(items[i]) {
                    items[i] = updated
                    changed = true
                }
            }
            if changed {
                let t = FoodMath.computeTotals(items)
                meal.kcal = t.kcal
                meal.proteinG = t.proteinG
                meal.carbsG = t.carbsG
                meal.fatG = t.fatG
                meal.fiberG = t.fiberG
                meal.breakdown = items
                try? context.save()
                flashMessage("«\(meal.name.capitalizedFirst)» recalculado: \(t.kcal) kcal · \(Fmt.decimal(t.fiberG)) g fibra.")
            } else {
                flashMessage("No se pudo recalcular «\(meal.name)»: renombra sus alimentos (en inglés funciona mejor) o edítalo a mano.")
            }
            recalcingID = nil
        }
    }

    private func macroLine(_ meal: SavedMeal) -> String {
        "\(meal.kcal) kcal · P \(Fmt.decimal(meal.proteinG))g · C \(Fmt.decimal(meal.carbsG))g · G \(Fmt.decimal(meal.fatG))g · Fib \(Fmt.decimal(meal.fiberG))g"
    }



    private func flashMessage(_ message: String) {
        successMessage = message
        Task {
            try? await Task.sleep(for: .seconds(4))
            if successMessage == message { successMessage = nil }
        }
    }

}

#Preview {
    let container = try! ModelContainer(
        for: UserProfile.self, FoodLog.self, SavedMeal.self,
        configurations: ModelConfiguration(isStoredInMemoryOnly: true)
    )
    return NavigationStack { SavedMealsManagerView() }
        .environment(AppSettings())
        .modelContainer(container)
}
