//
//  DomainTypes.swift
//  TrackApp-IOS
//
//  Tipos de dominio ligeros que consume la UI (agregados de salud, estados de
//  balance y tendencia). La lógica pura (§6) que los rellena llegará en fases
//  posteriores; aquí definimos las formas y los enums de estado.
//

import Foundation

/// Claves de día local "YYYY-MM-DD". Ordenan igual como texto que como fecha,
/// así que las ventanas se comparan sin parsear: hacerlo con DateFormatter
/// costaba ~18 ms por proyección de objetivo y Hoy la calcula en cada render.
enum DayKey {
    nonisolated static func string(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        func pad(_ value: Int, _ width: Int) -> String {
            let text = String(value)
            return String(repeating: "0", count: max(0, width - text.count)) + text
        }
        return "\(pad(c.year ?? 0, 4))-\(pad(c.month ?? 0, 2))-\(pad(c.day ?? 0, 2))"
    }

    /// Inicio (00:00 local) del día de la clave; nil si no tiene la forma esperada.
    nonisolated static func date(_ key: String, calendar: Calendar = .current) -> Date? {
        let parts = key.split(separator: "-")
        guard parts.count == 3, let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2])
        else { return nil }
        return calendar.date(from: DateComponents(year: y, month: m, day: d))
    }
}

/// Espejo del agregado diario de HealthKit (§5.3).
struct DayMetrics: Identifiable, Hashable {
    var date: String            // YYYY-MM-DD local
    var steps: Int?
    var activeKcal: Int?
    var restingKcal: Int?
    var restingHR: Int?         // pulso en reposo (BPM)
    var hrvMs: Double?          // variabilidad de FC (SDNN, ms)
    var sleepMinutes: Int?
    var sleepSegments: Int?   // tramos en que se partió la noche

    var id: String { date }
}

// MARK: - Balance semanal (§6.3)

enum BalanceStatus: String {
    case insufficient, over, under, onTrack
}

struct DayBalance: Identifiable, Hashable {
    var weekdayIndex: Int       // 0 = domingo
    var net: Int?               // nil = día sin registrar
    var id: Int { weekdayIndex }
}

struct WeekBalance {
    var status: BalanceStatus = .insufficient
    var net: Int?
    var loggedDays: Int = 0
    var totalDays: Int = 7
    var days: [DayBalance] = []

    /// Iniciales de día en español (índice = weekday, 0 = domingo).
    static let weekdayInitials = ["D", "L", "M", "X", "J", "V", "S"]
}

// MARK: - Tendencia de peso/composición (§6.5)

enum TrendStatus: String {
    case insufficient, noFat, recomp, fatGain, muscleLoss, fatLoss, leanGain, stalled
}

struct CompositionTrend {
    var status: TrendStatus = .insufficient
    var points: Int = 0
    var spanDays: Int = 0
    var weightChangeKg: Double?
    var fatMassChangeKg: Double?
    var leanMassChangeKg: Double?
}

// MARK: - Macros del día (§9.5)

struct MacroProgress {
    var eaten: Int = 0
    var goal: Int?
}

struct TodayMacros {
    var protein = MacroProgress()
    var carbs = MacroProgress()
    var fat = MacroProgress()
    var fiber = MacroProgress()
}
