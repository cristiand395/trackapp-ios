//
//  PantryView.swift
//  TrackApp-IOS
//
//  "Mi alimentación base": ingredientes, comidas y suplementos que el usuario
//  quiere como mínimo en su dieta. El Coach cocina con ellos y arma la compra.
//

import SwiftUI
import SwiftData

struct PantryView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \PantryItem.createdAt, order: .reverse) private var items: [PantryItem]
    @Query(sort: [
        SortDescriptor(\SavedMeal.timesUsed, order: .reverse),
        SortDescriptor(\SavedMeal.createdAt, order: .reverse)
    ]) private var allMeals: [SavedMeal]
    @Query private var profiles: [UserProfile]
    @State private var newItem = ""
    @FocusState private var fieldFocused: Bool
    @State private var avoided = ""
    @State private var loaded = false

    private var profile: UserProfile? { profiles.first }
    private var meals: [SavedMeal] { allMeals.filter { $0.kind == .meal } }
    private var supplements: [SavedMeal] { allMeals.filter { $0.kind == .supplement } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Los alimentos, comidas y suplementos que quieres como mínimo en tu dieta. El Coach cocina con ellos y arma tu lista de la compra a partir de aquí.")
                    .font(.body(13))
                    .foregroundStyle(Color.mutedForeground)

                // Ingredientes base
                SectionHeader("Ingredientes")
                addField
                if items.isEmpty {
                    hint("Añade los ingredientes que quieres tener en tu dieta.")
                } else {
                    FlowLayout(spacing: 8) { ForEach(items) { chip($0) } }
                }

                // Comidas y suplementos guardados (marcables)
                if !meals.isEmpty {
                    SectionHeader("Comidas guardadas")
                    hint("Marca las que forman parte de tu dieta habitual. En la compra se descomponen en sus ingredientes.")
                    savedList(meals, perHundred: false)
                }
                if !supplements.isEmpty {
                    SectionHeader("Suplementos guardados")
                    hint("Marca los que tomas de forma habitual. Se compran en gramos/porciones.")
                    savedList(supplements, perHundred: true)
                }
                if meals.isEmpty && supplements.isEmpty {
                    hint("Cuando guardes comidas o suplementos podrás marcarlos aquí como parte de tu dieta base.")
                }

                Divider().overlay(Color.hairline).padding(.vertical, 4)

                // Alimentos a evitar
                SectionHeader("Alimentos a evitar")
                TextField("Ej: cerdo, fritos, bebidas azucaradas, ultraprocesados", text: $avoided, axis: .vertical)
                    .lineLimit(2...4)
                    .font(.body(14))
                    .padding(12)
                    .background(Color.card, in: .rect(cornerRadius: Radius.base))
                    .overlay(RoundedRectangle(cornerRadius: Radius.base).strokeBorder(Color.hairline))
                Text("El Coach nunca los incluirá en recetas ni en tu lista de la compra.")
                    .font(.body(12))
                    .foregroundStyle(Color.mutedForeground)
            }
            .frame(maxWidth: Metrics.contentMaxWidth)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Metrics.hPadding)
            .padding(.vertical, 20)
        }
        .background(Color.appBackground)
        .scrollDismissesKeyboard(.interactively)
        .keyboardDoneToolbar()
        .navigationTitle("Mi alimentación base")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: loadAndMigrate)
        .onChange(of: avoided) { saveAvoided() }
    }

    private var addField: some View {
        HStack(spacing: 8) {
            TextField("Añadir ingrediente (ej: pollo)", text: $newItem)
                .focused($fieldFocused)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .onSubmit(add)
            Button(action: add) {
                Image(systemName: "plus.circle.fill")
                    .font(.body(22))
                    .foregroundStyle(canAdd ? Color.brand : Color.mutedForeground)
            }
            .disabled(!canAdd)
        }
        .padding(12)
        .background(Color.card, in: .rect(cornerRadius: Radius.base))
        .overlay(RoundedRectangle(cornerRadius: Radius.base).strokeBorder(Color.hairline))
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(.body(11)).foregroundStyle(Color.mutedForeground)
    }

    @ViewBuilder
    private func savedList(_ list: [SavedMeal], perHundred: Bool) -> some View {
        Card(padding: 0) {
            VStack(spacing: 0) {
                ForEach(Array(list.enumerated()), id: \.element.id) { index, meal in
                    if index > 0 { Divider().overlay(Color.hairline).padding(.leading, 16) }
                    savedRow(meal, perHundred: perHundred)
                }
            }
        }
    }

    private func savedRow(_ meal: SavedMeal, perHundred: Bool) -> some View {
        Button {
            meal.isStaple.toggle()
            try? context.save()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: meal.isStaple ? "checkmark.circle.fill" : "circle")
                    .font(.body(20))
                    .foregroundStyle(meal.isStaple ? Color.brand : Color.mutedForeground)
                VStack(alignment: .leading, spacing: 3) {
                    Text(meal.name.capitalizedFirst)
                        .font(.body(14, weight: .medium))
                        .foregroundStyle(Color.appForeground)
                        .lineLimit(1)
                    Text("\(meal.kcal) kcal · P \(Fmt.decimal(meal.proteinG))g · C \(Fmt.decimal(meal.carbsG))g · G \(Fmt.decimal(meal.fatG))g" + (perHundred ? " / 100g" : ""))
                        .font(.body(12)).monospacedDigit()
                        .foregroundStyle(Color.mutedForeground)
                }
                Spacer(minLength: 8)
            }
            .padding(16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func loadAndMigrate() {
        guard !loaded else { return }
        loaded = true
        avoided = profile?.avoidedFoods ?? ""
        // Migración única: "alimentos preferidos" (texto antiguo) → ingredientes base.
        if let pref = profile?.preferredFoods, !pref.trimmingCharacters(in: .whitespaces).isEmpty {
            var seen = Set(items.map { $0.name.lowercased() })
            let names = pref.split(whereSeparator: { $0 == "," || $0 == "\n" })
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            for n in names where !seen.contains(n.lowercased()) {
                context.insert(PantryItem(name: n))
                seen.insert(n.lowercased())
            }
            profile?.preferredFoods = nil
            try? context.save()
        }
    }

    private func saveAvoided() {
        guard loaded else { return }
        let target = profile ?? {
            let p = UserProfile(); context.insert(p); return p
        }()
        target.avoidedFoods = avoided.isEmpty ? nil : avoided
        try? context.save()
    }

    private func chip(_ item: PantryItem) -> some View {
        HStack(spacing: 6) {
            Text(item.name)
                .font(.body(14, weight: .medium))
                .foregroundStyle(Color.appForeground)
            Button {
                context.delete(item)
                try? context.save()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.body(14))
                    .foregroundStyle(Color.mutedForeground)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.brand.opacity(0.12), in: .capsule)
    }

    private var canAdd: Bool {
        !newItem.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private func add() {
        let name = newItem.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        // Evitar duplicados (sin distinción de mayúsculas).
        guard !items.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) else {
            newItem = ""; return
        }
        context.insert(PantryItem(name: name))
        try? context.save()
        newItem = ""
        fieldFocused = true // seguir añadiendo
    }
}

/// Layout de flujo: coloca los chips en filas que se ajustan al ancho.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        for sv in subviews {
            // Ancho acotado: un chip más largo que la fila se parte en líneas en vez de desbordar.
            let size = sv.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
            if x + size.width > maxWidth, x > 0 {
                x = 0; y += rowHeight + spacing; rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: proposal.width ?? x, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for sv in subviews {
            let size = sv.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            if x + size.width > bounds.maxX, x > bounds.minX {
                x = bounds.minX; y += rowHeight + spacing; rowHeight = 0
            }
            sv.place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

#Preview {
    let container = try! ModelContainer(
        for: UserProfile.self, FoodLog.self, SavedMeal.self, PantryItem.self,
        configurations: ModelConfiguration(isStoredInMemoryOnly: true)
    )
    return NavigationStack { PantryView() }
        .modelContainer(container)
}
