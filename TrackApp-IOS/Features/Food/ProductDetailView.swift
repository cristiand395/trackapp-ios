//
//  ProductDetailView.swift
//  TrackApp-IOS
//
//  Ficha de un producto de la biblioteca: foto, nombre, tienda/marca, macros,
//  unidades de consumo con lo que aporta cada una, ingredientes y enlace a la
//  tienda. Desde aquí se registra o se edita.
//

import SwiftUI

struct ProductDetailView: View {
    @Bindable var meal: SavedMeal
    /// nil = solo consulta (desde Gestionar).
    var onLog: ((SavedMeal) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var editing = false

    /// Peso al que se refieren los macros guardados (100 g en productos).
    private var baseG: Double {
        let w = (meal.breakdown ?? []).reduce(0) { $0 + $1.weightG }
        return Double(w > 0 ? w : 100)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if !meal.imageURL.isEmpty {
                        ProductThumb(url: meal.imageURL, size: 240)
                            .frame(maxWidth: .infinity)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(meal.name.capitalizedFirst)
                                .font(.body(22, weight: .semibold))
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            if let url = URL(string: meal.productURL), !meal.productURL.isEmpty {
                                Link(destination: url) {
                                    Label("Ver producto", systemImage: "arrow.up.right")
                                        .font(.body(13, weight: .semibold))
                                        .labelStyle(.titleAndIcon)
                                        .fixedSize()
                                }
                                .foregroundStyle(Color.brandText)
                            }
                        }
                        HStack(spacing: 6) {
                            if !meal.store.isEmpty { tag(meal.store, filled: true) }
                            if !meal.brand.isEmpty, meal.brand.localizedCaseInsensitiveCompare(meal.store) != .orderedSame {
                                tag(meal.brand, filled: false)
                            }
                            if meal.packageG > 0 { tag("\(meal.packageG) g", filled: false) }
                        }
                    }

                    section("Por \(Fmt.grams(baseG)) g") { macroGrid }

                    if !(meal.portions ?? []).isEmpty || meal.packageG > 0 {
                        section("Cómo lo comes") {
                            VStack(spacing: 0) {
                                ForEach(Array((meal.portions ?? []).enumerated()), id: \.element.id) { i, p in
                                    if i > 0 { Divider().overlay(Color.hairline) }
                                    portionRow("1 \(p.name)", grams: p.grams)
                                }
                                if meal.packageG > 0 {
                                    if !(meal.portions ?? []).isEmpty { Divider().overlay(Color.hairline) }
                                    portionRow("Envase entero", grams: Double(meal.packageG))
                                }
                            }
                        }
                    }

                    if !meal.ingredients.isEmpty {
                        section("Ingredientes") {
                            Text(meal.ingredients).font(.body(13))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    if let onLog {
                        Button("Registrar") {
                            dismiss()
                            onLog(meal)
                        }
                        .buttonStyle(PrimaryButtonStyle())
                    }
                }
                .padding(.horizontal, Metrics.hPadding)
                .padding(.vertical, 16)
            }
            .background(Color.appBackground)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } }
                ToolbarItem(placement: .primaryAction) { Button("Editar") { editing = true } }
            }
            .sheet(isPresented: $editing) {
                SavedMealEditor(meal: meal, onDone: { editing = false })
            }
        }
    }

    private func tag(_ text: String, filled: Bool) -> some View {
        Text(text)
            .font(.body(12, weight: .semibold))
            .padding(.horizontal, 10).padding(.vertical, 4)
            .foregroundStyle(filled ? Color.white : Color.brandText)
            .background(filled ? Color.brandText : Color.brandText.opacity(0.12), in: .capsule)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.body(11, weight: .semibold)).tracking(0.8)
                .foregroundStyle(Color.mutedForeground)
            Card(padding: 12) { content().frame(maxWidth: .infinity, alignment: .leading) }
        }
    }

    private var macroGrid: some View {
        HStack(spacing: 0) {
            macro("kcal", Fmt.int(meal.kcal), .kcal)
            macro("Prot", Fmt.decimal(meal.proteinG) + " g", .protein)
            macro("Carb", Fmt.decimal(meal.carbsG) + " g", .carbs)
            macro("Grasa", Fmt.decimal(meal.fatG) + " g", .fat)
            macro("Fibra", Fmt.decimal(meal.fiberG) + " g", .mutedForeground)
        }
    }

    private func macro(_ label: String, _ value: String, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.body(15, weight: .semibold)).monospacedDigit().foregroundStyle(color)
            Text(label).font(.body(11)).foregroundStyle(Color.mutedForeground)
        }
        .frame(maxWidth: .infinity)
    }

    private func portionRow(_ title: String, grams: Double) -> some View {
        let f = grams / baseG
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title.capitalizedFirst).font(.body(14, weight: .medium))
                Spacer()
                Text("\(Fmt.grams(grams)) g").font(.body(13)).monospacedDigit()
                    .foregroundStyle(Color.mutedForeground)
            }
            Text("\(Fmt.int(Int((Double(meal.kcal) * f).rounded()))) kcal · P \(Fmt.decimal(meal.proteinG * f)) g · C \(Fmt.decimal(meal.carbsG * f)) g · G \(Fmt.decimal(meal.fatG * f)) g")
                .font(.body(12)).monospacedDigit().foregroundStyle(Color.mutedForeground)
        }
        .padding(.vertical, 8)
    }
}
