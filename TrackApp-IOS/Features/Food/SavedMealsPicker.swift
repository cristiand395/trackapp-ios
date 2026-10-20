//
//  SavedMealsPicker.swift
//  TrackApp-IOS
//
//  Lista de guardados (§10.2): modos "Guardados" (meal) y "Suplem." (supplement).
//  Buscador solo si hay > 6; tap → abre preview.
//

import SwiftUI
import SwiftData

struct SavedMealsPicker: View {
    let kind: SavedMealKind
    var onSelect: (SavedMeal) -> Void
    var onManage: () -> Void

    @Query(sort: [
        SortDescriptor(\SavedMeal.timesUsed, order: .reverse),
        SortDescriptor(\SavedMeal.lastUsedAt, order: .reverse),
        SortDescriptor(\SavedMeal.createdAt, order: .reverse)
    ]) private var allMeals: [SavedMeal]

    @State private var search = ""

    private var ofKind: [SavedMeal] { allMeals.filter { $0.kind == kind } }
    private var showSearch: Bool { ofKind.count > 6 }
    /// Sin buscador visible no se filtra: si se borran guardados con una búsqueda
    /// puesta, la lista quedaría vacía sin forma de limpiarla.
    private var isSearching: Bool { showSearch && !search.isEmpty }

    private var items: [SavedMeal] {
        guard isSearching else { return ofKind }
        return ofKind.filter { $0.name.localizedStandardContains(search) }
    }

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

            if items.isEmpty {
                Text(emptyMessage)
                    .font(.body(13))
                    .foregroundStyle(Color.mutedForeground)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
            } else {
                Card(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, meal in
                            if index > 0 { Divider().overlay(Color.hairline).padding(.leading, 16) }
                            Button { onSelect(meal) } label: { row(meal) }
                                .buttonStyle(.plain)
                        }
                    }
                }
            }

            Button(action: onManage) {
                Text("Gestionar")
                    .font(.body(13, weight: .medium))
                    .foregroundStyle(Color.brandText)
            }
            .buttonStyle(.plain)
        }
    }

    private func row(_ meal: SavedMeal) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(meal.name.capitalizedFirst)
                    .font(.body(14, weight: .medium))
                    .foregroundStyle(Color.appForeground)
                    .lineLimit(1)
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
        return kind == .supplement
            ? "Aún no tienes suplementos. Créalos con sus valores por 100g desde Gestionar."
            : "Aún no tienes comidas guardadas. Analiza una comida y marca «Guardar como favorito», o créala desde Gestionar."
    }
}
