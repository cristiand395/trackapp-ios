//
//  RecipesList.swift
//  TrackApp-IOS
//
//  Pestaña «Recetas» de Registrar comida: recetas agrupadas por franja con su
//  hora sugerida, la franja de ahora primero. Cada fila abre la ficha.
//

import SwiftUI
import SwiftData

struct RecipesList: View {
    /// Al registrar desde la ficha (vuelve a Alimentación).
    var onLogged: () -> Void

    @Query(sort: [
        SortDescriptor(\SavedMeal.timesUsed, order: .reverse),
        SortDescriptor(\SavedMeal.name)
    ]) private var allMeals: [SavedMeal]

    private var recipes: [SavedMeal] { allMeals.filter { $0.kind == .meal && !$0.steps.isEmpty } }

    var body: some View {
        let now = Self.minuteOfDay(.now)
        let current = MealSlot.at(minute: now)
        VStack(alignment: .leading, spacing: 20) {
            if recipes.isEmpty {
                Text("Aún no tienes recetas. Crea un guardado con pasos de preparación (Gestionar) o pídesela a Claude.")
                    .font(.body(13))
                    .foregroundStyle(Color.mutedForeground)
            } else {
                Label("El horario es una sugerencia: puedes tomarlas cuando quieras.", systemImage: "info.circle")
                    .font(.body(12))
                    .foregroundStyle(Color.mutedForeground)
                ForEach(RecipePlan.sections(recipes, slot: \.slot, nowMinute: now), id: \.slot) { section in
                    VStack(alignment: .leading, spacing: 10) {
                        SectionHeader(title(section.slot, section.items)) {
                            if section.slot == current { Pill(text: "Ahora") }
                        }
                        ForEach(section.items) { meal in
                            NavigationLink {
                                RecipeDetailView(meal: meal, onLogged: onLogged)
                            } label: { row(meal) }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    /// "Desayuno · 7:30": la hora de la primera receta del grupo o la habitual.
    private func title(_ slot: MealSlot?, _ items: [SavedMeal]) -> String {
        guard let slot else { return "Sin horario" }
        let time = items.first { MealSlot.minutes($0.suggestedTime) != nil }?.suggestedTime ?? slot.defaultTime
        return "\(slot.label) · \(Self.shortTime(time))"
    }

    private func row(_ meal: SavedMeal) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(meal.name.capitalizedFirst)
                    .font(.body(15, weight: .semibold))
                    .foregroundStyle(Color.appForeground)
                    .multilineTextAlignment(.leading)
                HStack(spacing: 10) {
                    Text("\(meal.kcal) kcal").foregroundStyle(Color.mutedForeground)
                    Text("\(Fmt.int(Int(meal.proteinG.rounded()))) g prot.")
                        .fontWeight(.semibold).foregroundStyle(Color.protein)
                    if meal.prepNight {
                        Label("La noche antes", systemImage: "moon.fill").foregroundStyle(Color.sleepDeep)
                    }
                }
                .font(.body(12))
                .monospacedDigit()
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(.body(13, weight: .semibold))
                .foregroundStyle(Color.mutedForeground)
        }
        .padding(12)
        .background(Color.card, in: .rect(cornerRadius: Radius.base))
        .overlay(RoundedRectangle(cornerRadius: Radius.base).strokeBorder(Color.hairline))
        .contentShape(Rectangle())
    }

    static func minuteOfDay(_ date: Date) -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    /// "07:30" → "7:30".
    static func shortTime(_ hhmm: String) -> String {
        hhmm.hasPrefix("0") ? String(hhmm.dropFirst()) : hhmm
    }
}
