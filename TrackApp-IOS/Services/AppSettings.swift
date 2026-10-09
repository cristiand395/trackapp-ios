//
//  AppSettings.swift
//  TrackApp-IOS
//
//  Preferencias ligeras: apariencia, sincronización y avatar (§12.7).
//

import SwiftUI

enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: "Sistema"
        case .light: "Claro"
        case .dark: "Oscuro"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

/// Cadencia de auto-sincronización con Salud mientras la app está en primer plano (§5.2).
enum SyncInterval: String, CaseIterable, Identifiable {
    case manual, s30, m1, m5
    var id: String { rawValue }

    var label: String {
        switch self {
        case .manual: "Manual"
        case .s30: "30 s"
        case .m1: "1 min"
        case .m5: "5 min"
        }
    }

    /// Segundos entre refrescos automáticos; nil = solo manual (al abrir + pull-to-refresh).
    var seconds: Int? {
        switch self {
        case .manual: nil
        case .s30: 30
        case .m1: 60
        case .m5: 300
        }
    }
}

/// Qué comidas guardadas alimentan las Quick Actions del icono.
enum QuickActionMode: String, CaseIterable, Identifiable {
    case mostUsed, pinned
    var id: String { rawValue }
    var label: String {
        switch self {
        case .mostUsed: "Más usadas"
        case .pinned: "Marcadas"
        }
    }
}

@Observable
final class AppSettings {
    var appearance: AppAppearance {
        didSet { UserDefaults.standard.set(appearance.rawValue, forKey: "appearance") }
    }
    var syncInterval: SyncInterval {
        didSet { UserDefaults.standard.set(syncInterval.rawValue, forKey: "syncInterval") }
    }
    var quickActionMode: QuickActionMode {
        didSet { UserDefaults.standard.set(quickActionMode.rawValue, forKey: "quickActionMode") }
    }
    // Recordatorios locales.
    var mealReminderEnabled: Bool {
        didSet { UserDefaults.standard.set(mealReminderEnabled, forKey: "mealReminderEnabled") }
    }
    var mealReminderTime: Date {
        didSet { UserDefaults.standard.set(mealReminderTime, forKey: "mealReminderTime") }
    }
    var mondayReminderEnabled: Bool {
        didSet { UserDefaults.standard.set(mondayReminderEnabled, forKey: "mondayReminderEnabled") }
    }
    var mondayReminderTime: Date {
        didSet { UserDefaults.standard.set(mondayReminderTime, forKey: "mondayReminderTime") }
    }
    /// Pesaje diario al despertar: el motor de objetivo necesita pesajes densos
    /// (un pesaje semanal no llega nunca a activar el mantenimiento adaptativo).
    var weighInReminderEnabled: Bool {
        didSet { UserDefaults.standard.set(weighInReminderEnabled, forKey: "weighInReminderEnabled") }
    }
    var weighInReminderTime: Date {
        didSet { UserDefaults.standard.set(weighInReminderTime, forKey: "weighInReminderTime") }
    }
    /// Día del recálculo automático del objetivo (numeración Calendar: 1=domingo…7=sábado).
    /// El recordatorio de pesaje/cintura sigue este mismo día.
    var goalUpdateWeekday: Int {
        didSet { UserDefaults.standard.set(goalUpdateWeekday, forKey: "goalUpdateWeekday") }
    }

    static let weekdayNames: [Int: String] = [
        1: "Domingo", 2: "Lunes", 3: "Martes", 4: "Miércoles",
        5: "Jueves", 6: "Viernes", 7: "Sábado"
    ]
    var goalUpdateDayName: String { AppSettings.weekdayNames[goalUpdateWeekday] ?? "Lunes" }

    static func defaultTime(hour: Int) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Date()) ?? Date()
    }
    /// Foto de avatar del usuario (JPEG pequeño) persistida localmente.
    var avatarData: Data? {
        didSet { UserDefaults.standard.set(avatarData, forKey: "avatarData") }
    }

    /// Ajustes del entrenamiento (JSON en UserDefaults).
    var training: TrainingPreferences {
        didSet {
            if let data = try? JSONEncoder().encode(training) {
                UserDefaults.standard.set(data, forKey: "trainingPreferences")
            }
        }
    }

    /// Aviso efímero tras una actualización automática de objetivo (no se persiste).
    var goalFlash: String?

    init() {
        let raw = UserDefaults.standard.string(forKey: "appearance") ?? AppAppearance.system.rawValue
        appearance = AppAppearance(rawValue: raw) ?? .system
        let syncRaw = UserDefaults.standard.string(forKey: "syncInterval") ?? SyncInterval.manual.rawValue
        syncInterval = SyncInterval(rawValue: syncRaw) ?? .manual
        let qaRaw = UserDefaults.standard.string(forKey: "quickActionMode") ?? QuickActionMode.mostUsed.rawValue
        quickActionMode = QuickActionMode(rawValue: qaRaw) ?? .mostUsed
        mealReminderEnabled = UserDefaults.standard.bool(forKey: "mealReminderEnabled")
        mealReminderTime = (UserDefaults.standard.object(forKey: "mealReminderTime") as? Date) ?? AppSettings.defaultTime(hour: 21)
        mondayReminderEnabled = UserDefaults.standard.bool(forKey: "mondayReminderEnabled")
        mondayReminderTime = (UserDefaults.standard.object(forKey: "mondayReminderTime") as? Date) ?? AppSettings.defaultTime(hour: 8)
        weighInReminderEnabled = (UserDefaults.standard.object(forKey: "weighInReminderEnabled") as? Bool) ?? true
        weighInReminderTime = (UserDefaults.standard.object(forKey: "weighInReminderTime") as? Date) ?? AppSettings.defaultTime(hour: 7)
        let storedWeekday = UserDefaults.standard.integer(forKey: "goalUpdateWeekday")
        goalUpdateWeekday = (1...7).contains(storedWeekday) ? storedWeekday : 2  // lunes por defecto
        avatarData = UserDefaults.standard.data(forKey: "avatarData")
        training = UserDefaults.standard.data(forKey: "trainingPreferences")
            .flatMap { try? JSONDecoder().decode(TrainingPreferences.self, from: $0) } ?? TrainingPreferences()
    }

    /// Aproxima si la UI está en oscuro (para el icono del botón sol/luna).
    var isDark: Bool {
        switch appearance {
        case .dark: true
        case .light: false
        case .system: UITraitCollection.current.userInterfaceStyle == .dark
        }
    }

    /// El botón sol/luna alterna claro/oscuro (paridad web §12.7).
    func toggleLightDark() {
        appearance = isDark ? .light : .dark
    }
}
