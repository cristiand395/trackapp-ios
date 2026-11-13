//
//  SavedMealEditor.swift
//  TrackApp-IOS
//
//  Edición directa de un alimento guardado: nombre, peso de ración y valores
//  (kcal/P/C/G/Fib). Al cambiar los totales, el desglose de ingredientes se ajusta
//  proporcionalmente para seguir cuadrando (no se pierde el detalle, que alimenta
//  el escalado por gramos y la lista de la compra).
//

import SwiftUI
import SwiftData

struct SavedMealEditor: View {
    @Bindable var meal: SavedMeal
    var onDone: () -> Void

    @Environment(\.modelContext) private var context

    @State private var name = ""
    @State private var weightG = 100
    @State private var kcal = 0
    @State private var proteinG: Double = 0
    @State private var carbsG: Double = 0
    @State private var fatG: Double = 0
    @State private var fiberG: Double = 0
    @State private var packageG = 0
    @State private var steps = ""
    @State private var errorMessage: String?
    @State private var loaded = false

    private var isSupplement: Bool { meal.kind == .supplement }
    private var itemCount: Int { (meal.breakdown ?? []).count }

    /// Densidad resultante, para comprobar de un vistazo que los valores cuadran.
    private var kcalPer100: Int? {
        guard weightG > 0 else { return nil }
        return Int((Double(kcal) * 100 / Double(weightG)).rounded())
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    field("Nombre") {
                        TextField("Nombre", text: $name).font(.body(15, weight: .medium))
                    }

                    field(isSupplement ? "Valores por 100 g" : "Peso de la ración (g)") {
                        if isSupplement {
                            Text("Los suplementos se guardan siempre por 100 g.")
                                .font(.body(12)).foregroundStyle(Color.mutedForeground)
                        } else {
                            LabeledIntField(value: $weightG)
                        }
                    }

                    field("Formato del envase (g) — opcional") {
                        VStack(alignment: .leading, spacing: 4) {
                            LabeledIntField(value: $packageG)
                            Text("Cómo se vende en el súper. El plan de compra lo usa para decirte cuántos paquetes coger, no solo cuántos gramos.")
                                .font(.body(11)).foregroundStyle(Color.mutedForeground)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    Text("VALORES\(isSupplement ? " (por 100 g)" : " DE LA RACIÓN")")
                        .font(.body(11, weight: .semibold)).tracking(0.8)
                        .foregroundStyle(Color.mutedForeground)
                    Card(padding: 12) {
                        VStack(spacing: 10) {
                            HStack(spacing: 8) {
                                LabeledIntField(label: "kcal", value: $kcal)
                                LabeledDecimalField(label: "P", value: $proteinG)
                                LabeledDecimalField(label: "C", value: $carbsG)
                            }
                            HStack(spacing: 8) {
                                LabeledDecimalField(label: "G", value: $fatG)
                                LabeledDecimalField(label: "Fib", value: $fiberG)
                                Spacer()
                            }
                            if let per100 = kcalPer100, !isSupplement {
                                Text("≈ \(Fmt.int(per100)) kcal / 100 g")
                                    .font(.body(11)).monospacedDigit()
                                    .foregroundStyle(Color.mutedForeground)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }

                    // Coherencia con los macros (misma regla que el aviso del preview).
                    if let note = atwaterNote {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "questionmark.circle.fill")
                                .font(.body(13)).foregroundStyle(Color.carbs)
                            Text(note).font(.body(11)).foregroundStyle(Color.mutedForeground)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.carbs.opacity(0.10), in: .rect(cornerRadius: Radius.base))
                    }

                    if itemCount > 1 {
                        field("Ingredientes") {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(meal.breakdown ?? []) { item in
                                    Text("\(item.name.capitalizedFirst) · \(item.weightG) g · \(item.kcal) kcal · P \(Fmt.decimal(item.proteinG))g")
                                        .font(.body(12)).monospacedDigit()
                                }
                            }
                        }
                    }

                    if !isSupplement {
                        field("Preparación (receta) — opcional") {
                            TextField("Pasos. Si lo rellenas, aparece en Recetas.", text: $steps, axis: .vertical)
                                .font(.body(13))
                                .lineLimit(3...12)
                        }
                    }

                    if itemCount > 1 {
                        Text("Este guardado tiene \(itemCount) ingredientes. Al cambiar los valores, se reparten entre ellos proporcionalmente para que el desglose siga cuadrando.")
                            .font(.body(11)).foregroundStyle(Color.mutedForeground)
                    }

                    if let errorMessage {
                        Text(errorMessage).font(.body(12)).foregroundStyle(Color.destructive)
                    }
                }
                .padding(.horizontal, Metrics.hPadding)
                .padding(.vertical, 16)
            }
            .background(Color.appBackground)
            .scrollDismissesKeyboard(.interactively)
            .keyboardDoneToolbar()
            .navigationTitle("Editar guardado")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { onDone() } }
                ToolbarItem(placement: .confirmationAction) { Button("Guardar", action: save).fontWeight(.semibold) }
            }
            .onAppear(perform: load)
        }
        .presentationDetents([.large])
    }

    private var atwaterNote: String? {
        let atwater = 4 * proteinG + 4 * carbsG + 9 * fatG
        guard kcal > 50, atwater > 0 else { return nil }
        let deviation = abs(Double(kcal) - atwater) / max(Double(kcal), atwater)
        guard deviation > FoodSanity.atwaterTolerance else { return nil }
        return "Las kcal (\(kcal)) no cuadran con los macros (~\(Int(atwater.rounded())) kcal por 4/4/9). Revísalo si no es intencionado."
    }

    private func field<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased())
                .font(.body(11, weight: .semibold)).tracking(0.8)
                .foregroundStyle(Color.mutedForeground)
            content()
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.card, in: .rect(cornerRadius: Radius.base))
                .overlay(RoundedRectangle(cornerRadius: Radius.base).strokeBorder(Color.hairline))
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        name = meal.name
        let baseW = (meal.breakdown ?? []).reduce(0) { $0 + $1.weightG }
        weightG = baseW > 0 ? baseW : 100
        kcal = meal.kcal
        proteinG = meal.proteinG
        carbsG = meal.carbsG
        fatG = meal.fatG
        fiberG = meal.fiberG
        packageG = meal.packageG
        steps = meal.steps
    }

    private func save() {
        let trimmed = String(name.prefix(120)).trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { errorMessage = "Ponle un nombre."; return }
        // El nombre es único: comprobar que no choca con otro guardado.
        if trimmed != meal.name {
            let existing = try? context.fetch(FetchDescriptor<SavedMeal>(
                predicate: #Predicate { $0.name == trimmed })).first
            if existing != nil {
                errorMessage = "Ya existe otro guardado llamado «\(trimmed)»."
                return
            }
        }

        let totals = FoodTotals(kcal: max(0, kcal),
                                proteinG: FoodMath.round1(max(0, proteinG)),
                                carbsG: FoodMath.round1(max(0, carbsG)),
                                fatG: FoodMath.round1(max(0, fatG)),
                                fiberG: FoodMath.round1(max(0, fiberG)))

        meal.name = trimmed
        meal.kcal = totals.kcal
        meal.proteinG = totals.proteinG
        meal.carbsG = totals.carbsG
        meal.fatG = totals.fatG
        meal.fiberG = totals.fiberG
        meal.packageG = max(0, packageG)
        meal.steps = steps.trimmingCharacters(in: .whitespacesAndNewlines)

        // Mantener el desglose coherente con los nuevos totales y peso.
        var items = meal.breakdown ?? []
        if items.isEmpty {
            items = [FoodBreakdownItem(name: trimmed,
                                       weightG: isSupplement ? 100 : max(0, weightG),
                                       kcal: totals.kcal, proteinG: totals.proteinG,
                                       carbsG: totals.carbsG, fatG: totals.fatG,
                                       fiberG: totals.fiberG)]
        } else {
            if !isSupplement, weightG > 0 {
                items = FoodMath.redistributeWeight(items, totalG: weightG)
            }
            items = FoodMath.syncBreakdown(items, to: totals)
        }
        meal.breakdown = items

        do {
            try context.save()
            onDone()
        } catch {
            errorMessage = "No se pudo guardar: \(String(error.localizedDescription.prefix(160)))"
        }
    }
}
