//
//  SavedMealsManagerView.swift
//  TrackApp-IOS
//
//  "Comidas guardadas" (§10.5): creación manual + listas de suplementos y comidas
//  con rename inline y borrado.
//

import SwiftUI
import SwiftData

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

    // Rename / delete / recalc
    @State private var renamingID: UUID?
    @State private var renameText = ""
    @State private var pendingDelete: SavedMeal?
    @State private var recalcingID: UUID?
    @State private var editingMeal: SavedMeal?
    @State private var isRecalcingAll = false
    @State private var recalcProgress: (done: Int, total: Int) = (0, 0)
    @FocusState private var renameFocused: Bool

    private var meals: [SavedMeal] { allMeals.filter { $0.kind == .meal } }
    private var supplements: [SavedMeal] { allMeals.filter { $0.kind == .supplement } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                creationForm

                bulkRecalcBanner

                if allMeals.isEmpty {
                    Text("Aún no tienes comidas guardadas.")
                        .font(.body(13))
                        .foregroundStyle(Color.mutedForeground)
                } else {
                    if !supplements.isEmpty {
                        listSection(title: "Suplementos", items: supplements, perHundred: true)
                    }
                    if !meals.isEmpty {
                        // El label "Comidas" solo se muestra si también hay suplementos.
                        listSection(title: supplements.isEmpty ? nil : "Comidas", items: meals, perHundred: false)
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
        .confirmationDialog(
            pendingDelete.map { "¿Borrar «\($0.name)»?" } ?? "",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Borrar", role: .destructive) { if let m = pendingDelete { context.delete(m); try? context.save() }; pendingDelete = nil }
            Button("Cancelar", role: .cancel) { pendingDelete = nil }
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
            if renamingID == meal.id {
                TextField("Nombre", text: $renameText)
                    .focused($renameFocused)
                    .font(.body(14, weight: .medium))
                    .onSubmit { commitRename(meal) }
                Button { commitRename(meal) } label: {
                    Image(systemName: "checkmark").foregroundStyle(Color.brandText)
                }.buttonStyle(.plain)
                Button { renamingID = nil } label: {
                    Image(systemName: "xmark").foregroundStyle(Color.mutedForeground)
                }.buttonStyle(.plain)
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    // Tocar nombre/macros abre el editor de valores.
                    Button { editingMeal = meal } label: {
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
                        Button { recalcMeal(meal) } label: {
                            if recalcingID == meal.id {
                                ProgressView().controlSize(.small)
                            } else {
                                Label(meal.fiberG == 0 ? "Recalcular (sin fibra)" : "Recalcular con USDA",
                                      systemImage: "arrow.clockwise")
                                    .font(.body(12, weight: .semibold))
                                    .foregroundStyle(meal.fiberG == 0 ? Color.carbs : Color.brandText)
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(recalcingID != nil || isRecalcingAll)
                    }
                }
                Spacer(minLength: 8)
                Button { toggleQuickAction(meal) } label: {
                    Image(systemName: meal.isQuickAction ? "star.fill" : "star")
                        .foregroundStyle(meal.isQuickAction ? Color.carbs : Color.mutedForeground)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(meal.isQuickAction ? "Quitar de acciones rápidas" : "Añadir a acciones rápidas")
                Button { startRename(meal) } label: {
                    Image(systemName: "pencil").foregroundStyle(Color.mutedForeground)
                }.buttonStyle(.plain)
                Button { pendingDelete = meal } label: {
                    Image(systemName: "trash").foregroundStyle(Color.destructive)
                }.buttonStyle(.plain)
            }
        }
        .padding(16)
    }

    private func toggleQuickAction(_ meal: SavedMeal) {
        meal.isQuickAction.toggle()
        try? context.save()
        QuickActionsUpdater.refresh(context: context, mode: settings.quickActionMode)
    }

    private func macroLine(_ meal: SavedMeal) -> String {
        "\(meal.kcal) kcal · P \(Fmt.decimal(meal.proteinG))g · C \(Fmt.decimal(meal.carbsG))g · G \(Fmt.decimal(meal.fatG))g · Fib \(Fmt.decimal(meal.fiberG))g"
    }

    // MARK: - Recalcular en lote

    /// Guardados con desglose cuya fibra sigue a 0 (creados antes de registrarla).
    private var mealsMissingFiber: [SavedMeal] {
        allMeals.filter { !($0.breakdown ?? []).isEmpty && $0.fiberG == 0 }
    }

    @ViewBuilder
    private var bulkRecalcBanner: some View {
        let pending = mealsMissingFiber.count
        if pending > 0 || isRecalcingAll {
            Card {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.clockwise.circle.fill")
                            .font(.body(16)).foregroundStyle(Color.brand)
                        Text(isRecalcingAll
                             ? "Actualizando \(recalcProgress.done)/\(recalcProgress.total)…"
                             : "\(pending) guardado\(pending == 1 ? "" : "s") sin fibra")
                            .font(.body(14, weight: .semibold))
                            .foregroundStyle(Color.appForeground)
                    }
                    Text("Se guardaron antes de registrar la fibra. Vuelve a consultar USDA para rellenarla (y de paso corregir cualquier valor obsoleto).")
                        .font(.body(11)).foregroundStyle(Color.mutedForeground)
                    if isRecalcingAll {
                        ProgressView(value: Double(recalcProgress.done),
                                     total: Double(max(1, recalcProgress.total)))
                            .tint(Color.brand)
                    } else {
                        Button(action: recalcAll) {
                            Label("Actualizar todos con USDA", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(PrimaryButtonStyle())
                    }
                }
            }
        }
    }

    // MARK: - Datos sospechosos + recálculo

    /// Primer aviso de coherencia del guardado (nil = todo bien).
    private func sanityMessage(_ meal: SavedMeal) -> String? {
        let items = meal.breakdown ?? [FoodBreakdownItem(
            name: meal.name, weightG: 0, kcal: meal.kcal,
            proteinG: meal.proteinG, carbsG: meal.carbsG, fatG: meal.fatG)]
        return FoodSanity.check(items).first?.message
    }

    /// Re-consulta USDA para cada ítem del desglose y actualiza el guardado.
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

    /// Recalcula TODOS los guardados con desglose (para rellenar datos que antes no
    /// existían, como la fibra). Secuencial: la caché de USDA evita repetir consultas.
    private func recalcAll() {
        guard !isRecalcingAll else { return }
        isRecalcingAll = true
        let targets = allMeals.filter { !($0.breakdown ?? []).isEmpty }
        recalcProgress = (0, targets.count)
        Task {
            var updated = 0
            for meal in targets {
                var items = meal.breakdown ?? []
                var changed = false
                for i in items.indices {
                    if let new = await NutritionRecalc.recalc(items[i]) {
                        items[i] = new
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
                    updated += 1
                }
                recalcProgress.done += 1
            }
            try? context.save()
            isRecalcingAll = false
            flashMessage("Actualizados \(updated) de \(targets.count) guardados con los datos más recientes (incluida la fibra).")
        }
    }

    private func flashMessage(_ message: String) {
        successMessage = message
        Task {
            try? await Task.sleep(for: .seconds(4))
            if successMessage == message { successMessage = nil }
        }
    }

    private func startRename(_ meal: SavedMeal) {
        renameText = meal.name
        renamingID = meal.id
        renameFocused = true
    }

    private func commitRename(_ meal: SavedMeal) {
        let trimmed = String(renameText.prefix(120)).trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty { meal.name = trimmed; try? context.save() }
        renamingID = nil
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
