import Foundation

@main
struct SkinScheduleRegression {
    static func main() {
        var checks = 0
        func require(_ condition: @autoclosure () -> Bool, _ message: String) {
            checks += 1
            guard condition() else {
                fputs("FAIL: \(message)\n", stderr)
                exit(1)
            }
        }
        typealias S = SkinSchedule
        let cleanser = S.Item(key: "pm|Limpiador", cadence: .daily, isMorning: false)
        let toner = S.Item(key: "pm|Tónico", cadence: .alternate, isMorning: false)
        let retinoid = S.Item(key: "pm|Retinoide", cadence: .pulse, isMorning: false)
        let exfoliant = S.Item(key: "pm|Exfoliante", cadence: .weekly, isMorning: false)
        let night = [cleanser, toner, retinoid]

        // Sin historial: toca el primero de la rutina, el otro descansa.
        var plan = S.plan(items: night, daysAgo: [:])
        require(plan[cleanser.key] == .due, "el limpiador diario toca siempre")
        require(plan[toner.key] == .due, "sin historial toca el primer activo")
        require(plan[retinoid.key] == .rest(because: nil), "solo un activo por noche")

        // Tónico ayer: hoy toca Retinoide.
        plan = S.plan(items: night, daysAgo: [toner.key: [1]])
        require(plan[retinoid.key] == .due, "se turnan: tras el tónico toca Retinoide")
        require(plan[toner.key] == .rest(because: nil), "el tónico descansa el día siguiente")

        // Retinoide ayer y tónico anteayer: vuelve el tónico.
        plan = S.plan(items: night, daysAgo: [toner.key: [2], retinoid.key: [1]])
        require(plan[toner.key] == .due, "el turno vuelve al tónico")

        // Si ya marcaste uno esta noche, el otro descansa por su culpa.
        plan = S.plan(items: night, daysAgo: [retinoid.key: [0]])
        require(plan[retinoid.key] == .done, "marcado hoy cuenta como hecho")
        require(plan[toner.key] == .rest(because: retinoid.key), "no se apilan activos")

        // Un único alterno no toca dos noches seguidas.
        plan = S.plan(items: [cleanser, toner], daysAgo: [toner.key: [1]])
        require(plan[toner.key] == .rest(because: nil), "alterno solo descansa tras usarse")

        // Un semanal nunca usado es opcional y no desplaza el turno.
        plan = S.plan(items: night + [exfoliant], daysAgo: [retinoid.key: [1]])
        require(plan[exfoliant.key] == .optional, "semanal sin estrenar es opcional")
        require(plan[toner.key] == .due, "y el turno de los alternos sigue")

        // El semanal pendiente gana a los alternos; hecho hace 3 días, no.
        plan = S.plan(items: night + [exfoliant], daysAgo: [toner.key: [2], retinoid.key: [1], exfoliant.key: [9]])
        require(plan[exfoliant.key] == .due, "el semanal pendiente tiene prioridad")
        require(plan[toner.key] == .rest(because: nil), "ese día el tónico descansa")
        plan = S.plan(items: night + [exfoliant], daysAgo: [exfoliant.key: [3], retinoid.key: [1]])
        require(plan[exfoliant.key] == .rest(because: nil), "semanal hecho hace 3 días descansa")
        require(plan[toner.key] == .due, "y vuelve el turno de los alternos")
        plan = S.plan(items: night + [exfoliant], daysAgo: [exfoliant.key: [7]])
        require(plan[exfoliant.key] == .due, "a los 7 días el semanal vuelve a tocar")

        // Por la mañana cada producto va por su cuenta, aunque no sea diario.
        let amSerum = S.Item(key: "am|Sérum", cadence: .alternate, isMorning: true)
        let amCream = S.Item(key: "am|Crema", cadence: .daily, isMorning: true)
        plan = S.plan(items: [amSerum, amCream], daysAgo: [amSerum.key: [1]])
        require(plan[amSerum.key] == .rest(because: nil), "alterno de mañana descansa tras usarse")
        require(plan[amCream.key] == .due, "diario de mañana toca")

        print("SkinSchedule: \(checks) comprobaciones OK")
    }
}
