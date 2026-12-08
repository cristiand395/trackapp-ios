// Ejecuta: ./verify-recipes.sh
// Franjas de las recetas (cuál va primero según la hora) y lectura de los pasos.

@main
struct RecipePlanRegression {
    static func main() {
        var failed = 0
        func check(_ ok: Bool, _ message: String) {
            if !ok { failed += 1; print("FALLA: \(message)") }
        }

        // Franja de cada hora.
        let at: [(Int, MealSlot)] = [
            (7 * 60 + 32, .desayuno), (9 * 60 + 14, .desayuno), (9 * 60 + 15, .mediaManana),
            (11 * 60, .mediaManana), (14 * 60, .comida), (16 * 60 + 30, .merienda),
            (19 * 60 + 30, .cena), (23 * 60 + 50, .cena), (1 * 60, .cena), (5 * 60, .desayuno),
        ]
        for (m, s) in at { check(MealSlot.at(minute: m) == s, "minuto \(m) debería ser \(s)") }

        check(MealSlot.ordered(fromMinute: 16 * 60 + 30) == [.merienda, .cena, .desayuno, .mediaManana, .comida],
              "orden a las 16:30")
        check(MealSlot.minutes("07:30") == 450 && MealSlot.minutes("24:00") == nil && MealSlot.minutes("") == nil,
              "lectura de HH:mm")

        // Grupos: la franja actual primero, «Sin horario» al final, sin grupos vacíos.
        let recipes = [("Avena", "media_manana"), ("Tortilla", "desayuno"), ("Francesa", ""),
                       ("Chapo", "desayuno"), ("Rara", "brunch")]
        let groups = RecipePlan.sections(recipes, slot: { $0.1 }, nowMinute: 7 * 60 + 32)
        check(groups.map(\.slot) == [.desayuno, .mediaManana, nil], "grupos a las 7:32: \(groups.map(\.slot))")
        check(groups.first?.items.map(\.0) == ["Tortilla", "Chapo"], "desayuno conserva el orden")
        check(groups.last?.items.map(\.0) == ["Francesa", "Rara"], "sin horario incluye franjas desconocidas")
        let late = RecipePlan.sections(recipes, slot: { $0.1 }, nowMinute: 11 * 60)
        check(late.map(\.slot) == [.mediaManana, .desayuno, nil], "a las 11 va primero media mañana")

        // Pasos: numerados, subtítulos y líneas vacías.
        let text = "La noche antes (2 min):\n1. Echa la avena.\n2) Añade la soja.\n\nA la hora de tomarla:\n  4. Micro 2 min.\n2026 fue buen año"
        let lines = RecipeSteps.parse(text)
        check(lines == [
            .heading("La noche antes (2 min):"), .step(number: 1, text: "Echa la avena."),
            .step(number: 2, text: "Añade la soja."), .heading("A la hora de tomarla:"),
            .step(number: 4, text: "Micro 2 min."), .heading("2026 fue buen año"),
        ], "pasos: \(lines)")

        if failed > 0 { fatalError("\(failed) casos fallidos") }
        print("Recetas: OK")
    }
}
