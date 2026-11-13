import Foundation
import SwiftData
import Observation

@Observable
final class FoodTotalsStore {
    private let context: ModelContext

    var eatenKcalToday: Int = 0
    var eatenProteinToday: Int = 0
    var eatenCarbsToday: Int = 0
    var eatenFatToday: Int = 0
    var eatenFiberToday: Int = 0
    var kcalByDay: [String: Int] = [:] // key YYYY-MM-DD -> total kcal (días con comidas, sin los marcados como incompletos)

    init(context: ModelContext) {
        self.context = context
    }

    @MainActor
    func refreshToday() async {
        let (start, end) = Self.bounds(for: Date())
        let descriptor = FetchDescriptor<FoodLog>(predicate: #Predicate { $0.loggedAt >= start && $0.loggedAt < end })
        do {
            let items = try context.fetch(descriptor)
            set(\.eatenKcalToday, items.reduce(0) { $0 + $1.kcal })
            set(\.eatenProteinToday, Int(items.reduce(0.0) { $0 + $1.proteinG }.rounded()))
            set(\.eatenCarbsToday, Int(items.reduce(0.0) { $0 + $1.carbsG }.rounded()))
            set(\.eatenFatToday, Int(items.reduce(0.0) { $0 + $1.fatG }.rounded()))
            set(\.eatenFiberToday, Int(items.reduce(0.0) { $0 + $1.fiberG }.rounded()))
        } catch {
            print("Food fetch error: \(error)")
            self.eatenKcalToday = 0
            self.eatenProteinToday = 0
            self.eatenCarbsToday = 0
            self.eatenFatToday = 0
            self.eatenFiberToday = 0
        }
    }

    @MainActor
    func refreshRecent(daysBack: Int) async {
        // Trae los FoodLog del rango [start ... end) y agrupa por día local
        let now = Date()
        let cal = Calendar.current
        // Mañana (exclusivo) vía calendario: el día de cambio horario dura 23/25 h
        // y "startOfDay + 86400s" dejaría fuera las cenas de ese día.
        let end = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now)) ?? now
        guard let start = cal.date(byAdding: .day, value: -max(1, daysBack) + 1, to: cal.startOfDay(for: now)) else { return }
        let descriptor = FetchDescriptor<FoodLog>(predicate: #Predicate { $0.loggedAt >= start && $0.loggedAt < end })
        do {
            let items = try context.fetch(descriptor)
            // Días marcados como incompletos: sin dato (no cuentan como comer poco).
            let incomplete = Set(try context.fetch(FetchDescriptor<FoodDayFlag>(
                predicate: #Predicate { $0.incomplete })).map(\.day))
            var map: [String: Int] = [:]
            for log in items {
                let key = Self.dayKey(log.loggedAt)
                guard !incomplete.contains(key) else { continue }
                map[key, default: 0] += log.kcal
            }
            if map != kcalByDay { kcalByDay = map }   // sin cambios no se repinta nada
        } catch {
            print("Food fetch error: \(error)")
            self.kcalByDay = [:]
        }
    }

    /// Asigna solo si cambia: así un refresco sin novedades no repinta nada.
    private func set(_ keyPath: ReferenceWritableKeyPath<FoodTotalsStore, Int>, _ value: Int) {
        if self[keyPath: keyPath] != value { self[keyPath: keyPath] = value }
    }

    nonisolated static func bounds(for date: Date) -> (Date, Date) {
        let cal = Calendar.current
        let start = cal.startOfDay(for: date)
        let end = cal.date(byAdding: .day, value: 1, to: start) ?? date
        return (start, end)
    }

    nonisolated static func dayKey(_ date: Date) -> String {
        DayKey.string(date)
    }
}
