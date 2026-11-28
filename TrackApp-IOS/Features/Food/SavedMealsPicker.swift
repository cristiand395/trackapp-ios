//
//  SavedMealsPicker.swift
//  TrackApp-IOS
//
//  Lista de guardados (§10.2): comidas, recetas y suplementos juntos.
//  Recetas arriba; buscador solo si hay > 6; tap abre la preview.
//

import SwiftUI
import SwiftData

struct SavedMealsPicker: View {
    var onSelect: (SavedMeal) -> Void
    var onManage: () -> Void

    @Query(sort: [
        SortDescriptor(\SavedMeal.timesUsed, order: .reverse),
        SortDescriptor(\SavedMeal.lastUsedAt, order: .reverse),
        SortDescriptor(\SavedMeal.createdAt, order: .reverse)
    ]) private var allMeals: [SavedMeal]

    @State private var search = ""
    @State private var detailMeal: SavedMeal?

    private var showSearch: Bool { allMeals.count > 6 }
    /// Sin buscador visible no se filtra: si se borran guardados con una búsqueda
    /// puesta, la lista quedaría vacía sin forma de limpiarla.
    private var isSearching: Bool { showSearch && !search.isEmpty }

    private var items: [SavedMeal] {
        guard isSearching else { return allMeals.filter { $0.steps.isEmpty } }
        return allMeals.filter { $0.name.localizedStandardContains(search) || $0.brand.localizedStandardContains(search) }
    }
    /// Recetas arriba (sin búsqueda): por usos quedarían al final de la lista.
    private var recipes: [SavedMeal] { isSearching ? [] : allMeals.filter { !$0.steps.isEmpty } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if showSearch {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Color.mutedForeground)
                    TextField("Buscar…", text: $search)
                        .textFieldStyle(.plain)
                }
                .padding(10)
                .background(Color.muted, in: .rect(cornerRadius: 12))
            }

            if !recipes.isEmpty {
                sectionTitle("Recetas")
                list(recipes)
                sectionTitle("Comidas")
            }

            if items.isEmpty && recipes.isEmpty {
                Text(emptyMessage)
                    .font(.body(13))
                    .foregroundStyle(Color.mutedForeground)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
            } else if !items.isEmpty {
                list(items)
            }

            Button(action: onManage) {
                Text("Gestionar")
                    .font(.body(13, weight: .medium))
                    .foregroundStyle(Color.brandText)
            }
            .buttonStyle(.plain)
        }
        .sheet(item: $detailMeal) { meal in ProductDetailView(meal: meal, onLog: onSelect) }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.body(12, weight: .semibold))
            .tracking(1.2)
            .foregroundStyle(Color.mutedForeground)
    }

    private func list(_ meals: [SavedMeal]) -> some View {
        Card(padding: 0) {
            VStack(spacing: 0) {
                ForEach(Array(meals.enumerated()), id: \.element.id) { index, meal in
                    if index > 0 { Divider().overlay(Color.hairline).padding(.leading, 16) }
                    Button { if meal.isStoreProduct { detailMeal = meal } else { onSelect(meal) } } label: { row(meal) }
                        .buttonStyle(.plain)
                }
            }
        }
    }

    private func row(_ meal: SavedMeal) -> some View {
        HStack(spacing: 12) {
            if !meal.imageURL.isEmpty { ProductThumb(url: meal.imageURL) }
            VStack(alignment: .leading, spacing: 3) {
                Text(meal.name.capitalizedFirst)
                    .font(.body(14, weight: .medium))
                    .foregroundStyle(Color.appForeground)
                    .lineLimit(1)
                if !meal.originLabel.isEmpty {
                    Text(meal.originLabel)
                        .font(.body(11)).foregroundStyle(Color.mutedForeground).lineLimit(1)
                }
                Text("\(meal.kcal) kcal · P \(Fmt.decimal(meal.proteinG))g · C \(Fmt.decimal(meal.carbsG))g · G \(Fmt.decimal(meal.fatG))g")
                    .font(.body(12))
                    .monospacedDigit()
                    .foregroundStyle(Color.mutedForeground)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(.body(12, weight: .semibold))
                .foregroundStyle(Color.mutedForeground)
        }
        .padding(16)
        .contentShape(Rectangle())
    }

    private var emptyMessage: String {
        if isSearching { return "Sin resultados." }
        return "Aún no tienes comidas guardadas. Analiza una comida y marca «Guardar como favorito», o créala desde Gestionar."
    }
}
