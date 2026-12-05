//
//  FoodPreviewView.swift
//  TrackApp-IOS
//
//  Preview editable del borrador (§10.3): convergen aquí los 4 modos. Recalcula
//  totales en vivo desde el desglose y persiste el FoodLog al guardar.
//

import SwiftUI
import SwiftData

struct FoodPreviewView: View {
    @Bindable var draft: FoodDraft
    let loggedAt: Date
    /// Si se pasa, se EDITA este registro en vez de crear uno nuevo.
    var editing: FoodLog? = nil
    var onDiscard: () -> Void
    var onSaved: () -> Void

    @Environment(\.modelContext) private var context
    @Environment(FoodTotalsStore.self) private var foodTotals

    @State private var errorMessage: String?
    @State private var recalcing: Set<UUID> = []
    @State private var showIngredientPicker = false
    /// Copia del ítem al empezar a editar su peso: los macros se reescalan SIEMPRE
    /// desde esta base (no en cadena por pulsación, que acumularía redondeos).
    @State private var weightEditBase: [UUID: FoodBreakdownItem] = [:]
    /// Ingredientes abiertos para editar. El resto se ve como una fila compacta,
    /// para que un plato de varios ingredientes no empuje Guardar fuera de vista.
    @State private var expanded: Set<UUID> = []

    private var totals: FoodTotals { draft.totals }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // 1. Nombre
            TextField("Nombre de la comida", text: Binding(
                get: { draft.name },
                set: { draft.name = $0; draft.nameIsAutomatic = false }
            ))
                .font(.body(16, weight: .semibold))
                .textFieldStyle(.plain)
                .padding(14)
                .background(Color.card, in: .rect(cornerRadius: Radius.base))
                .overlay(RoundedRectangle(cornerRadius: Radius.base).strokeBorder(Color.hairline))

            // 2. Selector de ración / gramos (solo si sigue anclado a un guardado)
            if draft.isFromSaved {
                if !draft.portions.isEmpty, draft.savedKind == .supplement || draft.baseTotalWeightG != nil {
                    portionSteppers
                }
                if draft.savedKind == .supplement {
                    gramsSelector
                } else if draft.baseTotalWeightG != nil {
                    mealGramsSelector   // comidas con peso: gramos exactos
                } else {
                    rationSelector      // comidas sin pesos: ración clásica
                }
            }

            // 3. Totales
            totalsGrid

            // 3b. Avisos de datos sospechosos (match USDA erróneo, kcal a 0…)
            sanityWarnings

            // 3b'. Preparación dudosa: pregunta cuál es (pechuga a la plancha o empanada…).
            variantPicker

            // 3c. Nota del análisis (p. ej. divergencia con el total de la receta).
            if let note = draft.analysisNote {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "info.circle.fill")
                        .font(.body(14)).foregroundStyle(Color.brandText)
                    Text(note).font(.body(12)).foregroundStyle(Color.mutedForeground)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.brand.opacity(0.08), in: .rect(cornerRadius: Radius.base))
            }

            // 3d. Preparación (receta).
            if !draft.steps.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("PREPARACIÓN")
                        .font(.body(11, weight: .semibold)).tracking(0.8)
                        .foregroundStyle(Color.mutedForeground)
                    Text(draft.steps).font(.body(13))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.card, in: .rect(cornerRadius: Radius.base))
            }

            // 4. Desglose
            Text("Desglose")
                .font(.body(12, weight: .semibold))
                .tracking(1.2)
                .foregroundStyle(Color.mutedForeground)

            if draft.items.count == 1, let only = draft.items.first {
                itemCard(only.id)   // un solo alimento: editor abierto, sin toque extra
            } else if !draft.items.isEmpty {
                Card(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(draft.items.enumerated()), id: \.element.id) { index, item in
                            if index > 0 { Divider().overlay(Color.hairline).padding(.leading, 14) }
                            if expanded.contains(item.id) {
                                itemEditor(item.id).padding(12)
                            } else {
                                itemRow(item)
                            }
                        }
                    }
                }
            }

            // 5. Añadir alimento: desde guardados ("armar plato") o manual.
            HStack(spacing: 10) {
                DashedEmptyBox(action: { showIngredientPicker = true }) {
                    HStack(spacing: 6) {
                        Image(systemName: "star")
                        Text("De guardados")
                    }
                    .font(.body(14, weight: .medium))
                    .foregroundStyle(Color.brandText)
                }
                DashedEmptyBox(action: {
                    draft.addEmptyItem()
                    if let id = draft.items.last?.id { expanded.insert(id) }   // vacío: hay que rellenarlo
                }) {
                    HStack(spacing: 6) {
                        Image(systemName: "plus")
                        Text("Manual")
                    }
                    .font(.body(14, weight: .medium))
                    .foregroundStyle(Color.brandText)
                }
            }

            // 6. Guardar como favorito
            favoriteCard

            // 7. Error
            if let errorMessage {
                Text(errorMessage)
                    .font(.body(13))
                    .foregroundStyle(Color.destructive)
            }

        }
        // 8. Descartar / Guardar fijos abajo: siempre a mano, tenga el plato los
        // ingredientes que tenga. Barra inferior de la NavigationStack que la
        // contiene: un inset aquí dentro quedaría al final del scroll.
        .toolbar {
            ToolbarItem(placement: .bottomBar) { actionBar }
                .sharedBackgroundVisibility(.hidden)   // los botones ya son cápsulas
        }
        .sheet(isPresented: $showIngredientPicker) {
            SavedIngredientPicker { meal in
                draft.addIngredient(from: meal)
                showIngredientPicker = false
            }
        }
    }

    // MARK: - Selectores

    /// Una fila por unidad ("Rebanada · 29 g"): − / + suma o quita una unidad y los
    /// atajos ½ · 1 · 1½ · 2 · 3 cubren las mitades (fruta que no se pesa).
    private var portionSteppers: some View {
        VStack(spacing: 8) {
            ForEach(draft.portions) { portion in
                let count = draft.grams > 0 ? Double(draft.grams) / portion.grams : 0
                // Al medio más cercano: la rueda de gramos puede dejar valores sueltos.
                // Piezas pequeñas (almendra de 1,2 g): los gramos son enteros, así que
                // se acepta el número de piezas que da exactamente esos gramos al redondear.
                let gramsOf = { (n: Double) in Int((n * portion.grams).rounded()) }
                let whole = count.rounded()
                let half = gramsOf(whole) == draft.grams ? whole : (count * 2).rounded() / 2
                let exact = abs(count - half) < 0.05 || gramsOf(half) == draft.grams
                VStack(spacing: 10) {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(portion.name.capitalizedFirst).font(.body(14, weight: .medium))
                            Text("\(Fmt.grams(portion.grams)) g / unidad")
                                .font(.body(11)).foregroundStyle(Color.mutedForeground)
                        }
                        Spacer()
                        Button { setUnits(max(0.5, (exact ? half : half.rounded(.up)) - 1), portion) } label: {
                            Image(systemName: "minus.circle.fill").font(.title2)
                        }
                        .disabled(exact && half <= 0.5)
                        Text(exact ? Self.unitsLabel(half) : "–")
                            .font(.body(16, weight: .semibold)).monospacedDigit()
                            .frame(minWidth: 32)
                        Button { setUnits((exact ? half : half.rounded(.down)) + 1, portion) } label: {
                            Image(systemName: "plus.circle.fill").font(.title2)
                        }
                    }
                    HStack(spacing: 6) {
                        ForEach([0.5, 1, 1.5, 2, 3], id: \.self) { n in
                            Button(Self.unitsLabel(n)) { setUnits(n, portion) }
                                .buttonStyle(ChipButtonStyle(selected: exact && half == n))
                        }
                        Spacer(minLength: 0)
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.brandText)
                .padding(12)
                .background(Color.card, in: .rect(cornerRadius: Radius.base))
                .overlay(RoundedRectangle(cornerRadius: Radius.base).strokeBorder(Color.hairline))
            }
        }
    }

    /// 0.5 → "½", 1.5 → "1½", 2 → "2".
    static func unitsLabel(_ n: Double) -> String {
        let whole = Int(n)
        let hasHalf = n - Double(whole) >= 0.25
        if !hasHalf { return "\(whole)" }
        return whole == 0 ? "½" : "\(whole)½"
    }

    private func setUnits(_ n: Double, _ portion: FoodPortion) {
        draft.applyGrams(max(1, Int((max(0.5, n) * portion.grams).rounded())))
    }

    private var rationSelector: some View {
        Picker("Ración", selection: Binding(get: { draft.ration }, set: { draft.applyRation($0) })) {
            ForEach(FoodMath.rations, id: \.self) { r in
                Text(r == 0.5 ? "×0.5" : (r == 1 ? "×1" : "×2")).tag(r)
            }
        }
        .pickerStyle(.segmented)
    }

    private var gramsSelector: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ForEach(FoodMath.gramPresets, id: \.self) { g in
                    Button("\(g) g") { draft.applyGrams(g) }
                        .buttonStyle(ChipButtonStyle(selected: draft.grams == g))
                }
                Spacer()
                Text("\(draft.grams) g")
                    .font(.body(15, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Color.brandText)
            }
            // Rueda de gramos (mismo patrón que peso/grasa en el objetivo).
            Picker("Gramos", selection: Binding(get: { draft.grams }, set: { draft.applyGrams($0) })) {
                ForEach(gramValues, id: \.self) { g in
                    Text("\(g) g").tag(g)
                }
            }
            .pickerStyle(.wheel)
            .frame(height: 120)
            .frame(maxWidth: .infinity)
            .background(Color.card, in: .rect(cornerRadius: Radius.base))
            .overlay(RoundedRectangle(cornerRadius: Radius.base).strokeBorder(Color.hairline))
            .clipped()
        }
    }

    /// 1–500 g de 1 en 1; si la ración parseada supera 500, se incluye para que la
    /// rueda no quede sin selección.
    private var gramValues: [Int] {
        draft.grams > 500 ? Array(1...500) + [draft.grams] : Array(1...500)
    }

    /// Selector de gramos para COMIDAS guardadas: los presets salen del peso total
    /// de la base (½ / 1 / ×2 raciones) y la rueda permite gramos exactos.
    private var mealGramsSelector: some View {
        let baseW = draft.baseTotalWeightG ?? 100
        let presets: [(String, Int)] = [
            ("½ ración", max(1, Int((Double(baseW) * 0.5).rounded()))),
            ("1 ración", baseW),
            ("×2", baseW * 2)
        ]
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                // Con unidades (plátano, rebanada) los atajos de arriba ya cubren las mitades.
                if draft.portions.isEmpty {
                    ForEach(presets, id: \.1) { p in
                        Button(p.0) { draft.applyGrams(p.1) }
                            .buttonStyle(ChipButtonStyle(selected: draft.grams == p.1))
                    }
                }
                Spacer()
                Text("\(draft.grams) g")
                    .font(.body(15, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Color.brandText)
            }
            Picker("Gramos", selection: Binding(get: { draft.grams }, set: { draft.applyGrams($0) })) {
                ForEach(mealGramValues(baseW: baseW), id: \.self) { g in
                    Text("\(g) g").tag(g)
                }
            }
            .pickerStyle(.wheel)
            .frame(height: 120)
            .frame(maxWidth: .infinity)
            .background(Color.card, in: .rect(cornerRadius: Radius.base))
            .overlay(RoundedRectangle(cornerRadius: Radius.base).strokeBorder(Color.hairline))
            .clipped()
            if let per100 = draft.baseKcalPer100 {
                Text(draft.portions.isEmpty ? "≈ \(Fmt.int(per100)) kcal / 100 g · ración completa: \(Fmt.int(baseW)) g"
                                            : "≈ \(Fmt.int(per100)) kcal / 100 g")
                    .font(.body(11))
                    .foregroundStyle(Color.mutedForeground)
            }
        }
    }

    /// Rueda de 5 en 5 hasta ~3 raciones (mín. 500 g de rango), incluyendo el valor
    /// actual si cae fuera de la malla.
    private func mealGramValues(baseW: Int) -> [Int] {
        let top = max(500, baseW * 3)
        var values = Array(stride(from: 5, through: top, by: 5))
        if !values.contains(draft.grams), draft.grams > 0 {
            values.append(draft.grams)
            values.sort()
        }
        return values
    }

    // MARK: - Totales

    private var totalsGrid: some View {
        HStack(spacing: 10) {
            totalCard("Kcal", value: Fmt.int(totals.kcal), color: .kcal)
            totalCard("Prot", value: Fmt.decimal(totals.proteinG), color: .protein)
            totalCard("Carbs", value: Fmt.decimal(totals.carbsG), color: .carbs)
            totalCard("Grasa", value: Fmt.decimal(totals.fatG), color: .fat)
            totalCard("Fibra", value: Fmt.decimal(totals.fiberG), color: .protein)
        }
    }

    private func totalCard(_ label: String, value: String, color: Color) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.display(18))
                .monospacedDigit()
                .foregroundStyle(color)
            Text(label)
                .font(.body(11))
                .foregroundStyle(Color.mutedForeground)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(color.opacity(0.10), in: .rect(cornerRadius: Radius.base))
    }

    // MARK: - Avisos de coherencia (§10.4+)

    @ViewBuilder
    private var sanityWarnings: some View {
        let warnings = FoodSanity.check(draft.items)
        if !warnings.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(warnings) { w in
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: w.isCritical ? "exclamationmark.triangle.fill" : "questionmark.circle.fill")
                            .font(.body(14))
                            .foregroundStyle(w.isCritical ? Color.destructive : Color.carbs)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(w.itemName.capitalizedFirst)
                                .font(.body(13, weight: .semibold))
                                .foregroundStyle(Color.appForeground)
                            Text(w.message)
                                .font(.body(12))
                                .foregroundStyle(Color.mutedForeground)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 4)
                        if let item = draft.items.first(where: { $0.id == w.id }),
                           item.weightG > 0, !item.name.isEmpty {
                            Button { recalcItem(item) } label: {
                                if recalcing.contains(w.id) {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Label("Recalcular", systemImage: "arrow.clockwise")
                                        .font(.body(12, weight: .semibold))
                                        .foregroundStyle(Color.brandText)
                                }
                            }
                            .buttonStyle(.plain)
                            .disabled(recalcing.contains(w.id))
                        }
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.carbs.opacity(0.10), in: .rect(cornerRadius: Radius.base))
            .overlay(RoundedRectangle(cornerRadius: Radius.base).strokeBorder(Color.carbs.opacity(0.35)))
        }
    }

    /// Re-consulta USDA para el ítem sospechoso y sustituye sus macros.
    @ViewBuilder
    private var variantPicker: some View {
        let pending = draft.items.filter { (draft.variants[$0.id]?.count ?? 0) > 1 }
        if !pending.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("¿CÓMO ESTABA?")
                    .font(.body(11, weight: .semibold)).tracking(0.8)
                    .foregroundStyle(Color.mutedForeground)
                ForEach(pending) { item in
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(item.name.capitalizedFirst) · \(item.weightG) g")
                            .font(.body(13, weight: .medium))
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(Array((draft.variants[item.id] ?? []).enumerated()), id: \.offset) { index, variant in
                                    Button(variant.label) {
                                        draft.applyVariant(index, to: item.id)
                                        weightEditBase[item.id] = nil // nueva densidad de referencia
                                    }
                                    .buttonStyle(ChipButtonStyle(selected: draft.chosenVariant[item.id] == index))
                                }
                            }
                        }
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.card, in: .rect(cornerRadius: Radius.base))
            .overlay(RoundedRectangle(cornerRadius: Radius.base).strokeBorder(Color.hairline))
        }
    }

    private func recalcItem(_ item: FoodBreakdownItem) {
        guard !recalcing.contains(item.id) else { return }
        recalcing.insert(item.id)
        errorMessage = nil
        Task {
            if let updated = await NutritionRecalc.recalc(item), let i = itemIndex(item.id) {
                weightEditBase[item.id] = nil // valores nuevos = nueva densidad de referencia
                draft.updateItem(i) { $0 = updated }
            } else {
                errorMessage = "No se pudo recalcular «\(item.name)»: prueba a renombrarlo (en inglés funciona mejor) o corrige los valores a mano."
            }
            recalcing.remove(item.id)
        }
    }

    // MARK: - Ítem del desglose

    // Trabaja por `id` del ítem (no por índice) para ser robusto a borrados/reordenamientos.
    private var actionBar: some View {
        HStack(spacing: 12) {
            // En la barra inferior cada botón mide lo que su texto: anchos mínimos
            // para que llene el ancho (cabe en 375 pt) y no parta el texto.
            Button(role: .cancel, action: onDiscard) {
                Text("Descartar").frame(minWidth: 110)
            }
            .buttonStyle(SecondaryButtonStyle())
            Button(action: save) {
                Text("Guardar · \(Fmt.int(totals.kcal)) kcal").lineLimit(1).frame(minWidth: 200)
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(!draft.canSave)
        }
    }

    /// Ingrediente plegado: nombre, gramos y kcal. Tocar abre el editor.
    private func itemRow(_ item: FoodBreakdownItem) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.2)) { _ = expanded.insert(item.id) }
        } label: {
            HStack(spacing: 10) {
                Text(item.name.isEmpty ? "Sin nombre" : item.name)
                    .font(.body(14))
                    .foregroundStyle(item.name.isEmpty ? Color.mutedForeground : Color.appForeground)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text("\(item.weightG) g · \(Fmt.int(item.kcal)) kcal")
                    .font(.body(13))
                    .monospacedDigit()
                    .foregroundStyle(Color.mutedForeground)
                Image(systemName: "chevron.down")
                    .font(.body(11, weight: .semibold))
                    .foregroundStyle(Color.mutedForeground)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Abre el ingrediente para editarlo")
    }

    private func itemCard(_ id: UUID) -> some View {
        Card(padding: 12) { itemEditor(id) }
    }

    private func itemEditor(_ id: UUID) -> some View {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    TextField("Alimento", text: stringBinding(id, \.name))
                        .font(.body(14))
                        .foregroundStyle(Color.appForeground)
                    Button {
                        if let i = itemIndex(id) { draft.deleteItem(i) }
                    } label: {
                        Image(systemName: "trash")
                            .foregroundStyle(Color.destructive)
                    }
                    .buttonStyle(.plain)
                    if draft.items.count > 1 {
                        Button {
                            withAnimation(.snappy(duration: 0.2)) { _ = expanded.remove(id) }
                        } label: {
                            Image(systemName: "chevron.up")
                                .font(.body(13, weight: .semibold))
                                .foregroundStyle(Color.mutedForeground)
                                .frame(width: 28, height: 28)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Plegar ingrediente")
                    }
                }

                HStack(spacing: 8) {
                    LabeledIntField(label: "g", value: weightBinding(id))
                    LabeledIntField(label: "kcal", value: intBinding(id, \.kcal))
                    LabeledDecimalField(label: "P", value: doubleBinding(id, \.proteinG))
                    LabeledDecimalField(label: "C", value: doubleBinding(id, \.carbsG))
                    LabeledDecimalField(label: "G", value: doubleBinding(id, \.fatG))
            LabeledDecimalField(label: "Fib", value: doubleBinding(id, \.fiberG))
                }
            }
    }

    private func itemIndex(_ id: UUID) -> Int? { draft.items.firstIndex { $0.id == id } }

    /// Peso del ítem: al editarlo, kcal y macros se reescalan proporcionalmente
    /// (misma densidad nutricional). Se escala desde la copia tomada al empezar la
    /// edición; editar un macro a mano fija esa nueva densidad como referencia.
    private func weightBinding(_ id: UUID) -> Binding<Int> {
        Binding(
            get: { draft.items.first { $0.id == id }?.weightG ?? 0 },
            set: { newValue in
                guard let i = itemIndex(id) else { return }
                let newW = max(0, newValue)
                let base = weightEditBase[id] ?? draft.items[i]
                if weightEditBase[id] == nil { weightEditBase[id] = base }
                draft.updateItem(i) {
                    $0.weightG = newW
                    guard base.weightG > 0 else { return } // sin peso base: no hay densidad
                    let factor = Double(newW) / Double(base.weightG)
                    $0.kcal = Int((Double(base.kcal) * factor).rounded())
                    $0.proteinG = FoodMath.round1(base.proteinG * factor)
                    $0.carbsG = FoodMath.round1(base.carbsG * factor)
                    $0.fatG = FoodMath.round1(base.fatG * factor)
                    $0.fiberG = FoodMath.round1(base.fiberG * factor)
                }
            }
        )
    }

    private func stringBinding(_ id: UUID, _ keyPath: WritableKeyPath<FoodBreakdownItem, String>) -> Binding<String> {
        Binding(
            get: { draft.items.first { $0.id == id }?[keyPath: keyPath] ?? "" },
            set: { newVal in if let i = itemIndex(id) { draft.updateItem(i) { $0[keyPath: keyPath] = newVal } } }
        )
    }

    private func intBinding(_ id: UUID, _ keyPath: WritableKeyPath<FoodBreakdownItem, Int>) -> Binding<Int> {
        Binding(
            get: { draft.items.first { $0.id == id }?[keyPath: keyPath] ?? 0 },
            set: { newVal in
                if let i = itemIndex(id) {
                    weightEditBase[id] = nil // macro editado a mano: nueva densidad de referencia
                    draft.updateItem(i) { $0[keyPath: keyPath] = max(0, newVal) }
                }
            }
        )
    }

    private func doubleBinding(_ id: UUID, _ keyPath: WritableKeyPath<FoodBreakdownItem, Double>) -> Binding<Double> {
        Binding(
            get: { draft.items.first { $0.id == id }?[keyPath: keyPath] ?? 0 },
            set: { newVal in
                if let i = itemIndex(id) {
                    weightEditBase[id] = nil // macro editado a mano: nueva densidad de referencia
                    draft.updateItem(i) { $0[keyPath: keyPath] = max(0, FoodMath.round1(newVal)) }
                }
            }
        )
    }

    // MARK: - Favorito

    private var favoriteCard: some View {
        Card(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                Toggle(isOn: $draft.saveAsFavorite) {
                    HStack(spacing: 8) {
                        Image(systemName: "star")
                            .foregroundStyle(Color.carbs)
                        Text("Guardar como favorito")
                            .font(.body(14, weight: .medium))
                    }
                }
                .tint(Color.brand)
                .onChange(of: draft.saveAsFavorite) { _, isOn in
                    // Si ya le has puesto nombre a la comida, ese es el del
                    // favorito: no hay que volver a escribirlo.
                    if isOn, draft.favoriteName.isEmpty, !draft.nameIsAutomatic {
                        draft.favoriteName = draft.name
                    }
                }

                if draft.saveAsFavorite {
                    TextField("Nombre del favorito", text: Binding(
                        get: { draft.favoriteName },
                        set: { newValue in
                            draft.favoriteName = newValue
                            // Si la comida aún lleva el nombre que puso la app,
                            // este vale para las dos cosas.
                            if draft.nameIsAutomatic { draft.name = newValue }
                        }
                    ))
                        .textFieldStyle(.plain)
                        .padding(10)
                        .background(Color.muted, in: .rect(cornerRadius: 10))
                    Text(draft.nameIsAutomatic
                         ? "Este nombre se usará también para el registro de hoy. Si ya existe un guardado así, se actualizará."
                         : "Si ya existe uno con ese nombre, se actualizará.")
                        .font(.body(11))
                        .foregroundStyle(Color.mutedForeground)
                }
            }
        }
    }

    // MARK: - Guardar (§10.3)

    private func save() {
        errorMessage = nil
        guard draft.canSave else { return }

        let t = FoodMath.computeTotals(draft.items) // desde el breakdown, ignora pantalla
        var desc = draft.name.isEmpty ? "Comida" : String(draft.name.prefix(1000))
        // El nombre del favorito pisa el automático; la marca de lácteo se mantiene.
        if draft.dairyMarked, draft.nameIsAutomatic, !desc.localizedCaseInsensitiveContains("lácteo") {
            desc += " (lácteo)"
        }

        // El favorito PRIMERO: si no se puede guardar, se sale sin haber creado
        // nada. Antes se creaba el registro y luego un rollback lo deshacía junto
        // con el favorito, así que un nombre en conflicto tiraba las dos cosas.
        if draft.saveAsFavorite {
            let rawName = draft.favoriteName.isEmpty ? desc : draft.favoriteName
            let favName = String(rawName.prefix(120)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !favName.isEmpty else {
                errorMessage = "Ponle un nombre al favorito."
                return
            }
            guard upsertFavorite(name: favName, totals: t, breakdown: draft.items) else { return }
        }

        let targetID: UUID
        let targetLoggedAt: Date
        if let editing {
            // Editar el registro existente (no crear otro).
            editing.foodDescription = desc
            editing.kcal = t.kcal
            editing.proteinG = t.proteinG
            editing.carbsG = t.carbsG
            editing.fatG = t.fatG
            editing.fiberG = t.fiberG
            editing.breakdown = draft.items
            targetID = editing.id
            targetLoggedAt = editing.loggedAt
        } else {
            let log = FoodLog(
                loggedAt: loggedAt,
                foodDescription: desc,
                kcal: t.kcal, proteinG: t.proteinG, carbsG: t.carbsG, fatG: t.fatG, fiberG: t.fiberG,
                source: draft.source, breakdown: draft.items
            )
            context.insert(log)
            targetID = log.id
            targetLoggedAt = loggedAt

            // Bump del guardado de origen (solo al crear).
            if let originID = draft.originSavedMealID {
                let descriptor = FetchDescriptor<SavedMeal>(predicate: #Predicate { $0.id == originID })
                if let origin = try? context.fetch(descriptor).first {
                    origin.timesUsed += 1
                    origin.lastUsedAt = .now
                }
            }
        }

        do {
            try context.save()
        } catch {
            errorMessage = "No se pudo guardar: \(error.localizedDescription)"
            return
        }

        // Escribir la nutrición en Salud (§13). Al editar, reemplaza las muestras previas.
        let isEditing = editing != nil
        Task {
            if isEditing {
                await HealthKitService.shared.replaceNutrition(
                    foodLogID: targetID, loggedAt: targetLoggedAt, kcal: t.kcal,
                    proteinG: t.proteinG, carbsG: t.carbsG, fatG: t.fatG, fiberG: t.fiberG)
            } else {
                await HealthKitService.shared.saveNutrition(
                    foodLogID: targetID, loggedAt: targetLoggedAt, kcal: t.kcal,
                    proteinG: t.proteinG, carbsG: t.carbsG, fatG: t.fatG, fiberG: t.fiberG)
            }
            await foodTotals.refreshToday()
            await foodTotals.refreshRecent(daysBack: 90)
        }
        onSaved()
    }

    /// Crea/actualiza el favorito. Los SUPLEMENTOS se guardan por contrato con
    /// valores por 100 g: escribirles la porción actual (p. ej. la dosis de 30 g)
    /// corrompería su base y cada re-guardado la encogería más. false = error puesto.
    private func upsertFavorite(name: String, totals t: FoodTotals, breakdown: [FoodBreakdownItem]) -> Bool {
        let descriptor = FetchDescriptor<SavedMeal>(predicate: #Predicate { $0.name == name })
        let existing = try? context.fetch(descriptor).first

        // ¿El favorito es (o sería) un suplemento? Solo si el borrador sigue anclado
        // a su base por-100g podemos guardarlo sin corromperlo.
        if existing?.kind == .supplement || draft.savedKind == .supplement {
            guard draft.savedKind == .supplement, let base = draft.savedBase, let ref = base.first else {
                errorMessage = "«\(name)» es un suplemento (valores por 100 g). Edítalo desde Comidas guardadas o usa otro nombre."
                return false
            }
            let baseTotals = FoodMath.computeTotals(base)
            let meal: SavedMeal
            if let existing {
                meal = existing
                existing.kcal = baseTotals.kcal
                existing.proteinG = baseTotals.proteinG
                existing.carbsG = baseTotals.carbsG
                existing.fatG = baseTotals.fatG
                existing.fiberG = baseTotals.fiberG
                existing.breakdown = [ref]
            } else {
                meal = SavedMeal(name: name, kind: .supplement, kcal: baseTotals.kcal,
                                 proteinG: baseTotals.proteinG, carbsG: baseTotals.carbsG,
                                 fatG: baseTotals.fatG, fiberG: baseTotals.fiberG, breakdown: [ref])
                context.insert(meal)
            }
            // Ficha del envase: no se pisa con vacío lo que ya tenga.
            if !draft.brand.isEmpty { meal.brand = draft.brand }
            if !draft.ingredients.isEmpty { meal.ingredients = draft.ingredients }
            return true
        }

        if let existing {
            // Actualizar solo kcal/macros/breakdown; preservar kind/timesUsed/lastUsedAt.
            existing.kcal = t.kcal
            existing.proteinG = t.proteinG
            existing.carbsG = t.carbsG
            existing.fatG = t.fatG
            existing.fiberG = t.fiberG
            existing.breakdown = breakdown
        } else {
            context.insert(SavedMeal(name: name, kind: .meal, kcal: t.kcal,
                                     proteinG: t.proteinG, carbsG: t.carbsG, fatG: t.fatG,
                                     fiberG: t.fiberG, breakdown: breakdown))
        }
        return true
    }
}

// MARK: - Picker de ingredientes guardados ("armar plato")

struct SavedIngredientPicker: View {
    var onPick: (SavedMeal) -> Void

    @Environment(\.dismiss) private var dismiss
    @Query(sort: [
        SortDescriptor(\SavedMeal.timesUsed, order: .reverse),
        SortDescriptor(\SavedMeal.name)
    ]) private var meals: [SavedMeal]
    @State private var search = ""

    private var filtered: [SavedMeal] {
        let q = search.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return meals }
        return meals.filter { $0.name.localizedStandardContains(q) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    TextField("Buscar guardado…", text: $search)
                        .font(.body(15))
                        .padding(12)
                        .background(Color.card, in: .rect(cornerRadius: Radius.base))
                        .overlay(RoundedRectangle(cornerRadius: Radius.base).strokeBorder(Color.hairline))

                    if meals.isEmpty {
                        Text("Aún no tienes comidas guardadas. Guarda alguna con ⭐ al registrar y aparecerá aquí.")
                            .font(.body(13)).foregroundStyle(Color.mutedForeground)
                    } else {
                        Card(padding: 0) {
                            VStack(spacing: 0) {
                                ForEach(Array(filtered.prefix(30).enumerated()), id: \.element.id) { index, meal in
                                    if index > 0 { Divider().overlay(Color.hairline).padding(.leading, 16) }
                                    row(meal)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, Metrics.hPadding)
                .padding(.vertical, 16)
            }
            .background(Color.appBackground)
            .navigationTitle("Añadir de guardados")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
            }
        }
        .halfSheet()
    }

    private func row(_ meal: SavedMeal) -> some View {
        let baseW = (meal.breakdown ?? []).reduce(0) { $0 + $1.weightG }
        return Button { onPick(meal) } label: {
            HStack(spacing: 12) {
                Image(systemName: meal.kind == .supplement ? "pills.fill" : "fork.knife")
                    .font(.body(14))
                    .foregroundStyle(Color.brand)
                    .frame(width: 34, height: 34)
                    .background(Color.brand.opacity(0.12), in: .rect(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 2) {
                    Text(meal.name.capitalizedFirst)
                        .font(.body(14, weight: .medium))
                        .foregroundStyle(Color.appForeground)
                        .lineLimit(1)
                    Text(subtitle(meal, baseW: baseW))
                        .font(.body(11)).monospacedDigit()
                        .foregroundStyle(Color.mutedForeground)
                }
                Spacer(minLength: 8)
                Image(systemName: "plus.circle.fill")
                    .font(.body(20))
                    .foregroundStyle(Color.brand)
            }
            .padding(12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func subtitle(_ meal: SavedMeal, baseW: Int) -> String {
        if meal.kind == .supplement {
            return "\(meal.kcal) kcal / 100 g · P \(Fmt.decimal(meal.proteinG))g"
        }
        if baseW > 0 {
            let per100 = Int((Double(meal.kcal) * 100 / Double(baseW)).rounded())
            return "ración \(baseW) g · ≈ \(per100) kcal / 100 g"
        }
        return "\(meal.kcal) kcal por ración (sin peso de referencia)"
    }
}
