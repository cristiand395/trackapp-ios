//
//  NotificationManager.swift
//  TrackApp-IOS
//
//  Recordatorios locales (sin servidor): registrar comidas al final del día,
//  pesarse cada mañana y medir la cintura el día de recálculo. Reprograma según
//  las preferencias.
//
//  El pesaje diario se programa como avisos sueltos para los próximos 7 días
//  (no uno repetido): así se puede quitar el de hoy en cuanto el pesaje llega a
//  Salud, y no avisa a quien ya se ha pesado.
//

import Foundation
import UserNotifications

enum NotificationManager {
    private static let mealID = "reminder.meal"
    private static let mondayID = "reminder.monday"
    private static let weighPrefix = "reminder.weigh."
    private static let weighDaysAhead = 7

    /// Pide permiso si aún no se ha decidido; devuelve si está autorizado.
    static func ensureAuthorized() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        switch status {
        case .authorized, .provisional, .ephemeral:
            return true
        case .notDetermined:
            return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        default:
            return false
        }
    }

    /// Reprograma los recordatorios según las preferencias actuales.
    /// - lastWeighIn: último pesaje conocido; si es de hoy, no se avisa hoy.
    @MainActor
    static func reschedule(_ settings: AppSettings, lastWeighIn: Date? = nil) async {
        let center = UNUserNotificationCenter.current()
        let pendingWeigh = await center.pendingNotificationRequests()
            .map(\.identifier).filter { $0.hasPrefix(weighPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: [mealID, mondayID] + pendingWeigh)

        guard settings.mealReminderEnabled || settings.mondayReminderEnabled
                || settings.weighInReminderEnabled else { return }
        guard await ensureAuthorized() else { return }

        if settings.mealReminderEnabled {
            let (h, m) = hourMinute(settings.mealReminderTime)
            var dc = DateComponents(); dc.hour = h; dc.minute = m
            add(id: mealID,
                title: "¿Registraste tu día?",
                body: "Revisa que no falte ninguna comida para cerrar tu objetivo de hoy.",
                trigger: UNCalendarNotificationTrigger(dateMatching: dc, repeats: true),
                center: center)
        }
        if settings.mondayReminderEnabled {
            let (h, m) = hourMinute(settings.mondayReminderTime)
            var dc = DateComponents()
            dc.weekday = settings.goalUpdateWeekday   // sigue al día de recálculo configurado
            dc.hour = h; dc.minute = m
            add(id: mondayID,
                title: "Día de control 💪",
                body: settings.weighInReminderEnabled
                    ? "Mide tu cintura: hoy se recalcula tu objetivo de la semana."
                    : "Pésate y mide tu cintura: hoy se recalcula tu objetivo de la semana.",
                trigger: UNCalendarNotificationTrigger(dateMatching: dc, repeats: true),
                center: center)
        }
        if settings.weighInReminderEnabled {
            scheduleWeighIns(at: settings.weighInReminderTime, lastWeighIn: lastWeighIn, center: center)
        }
    }

    private static func scheduleWeighIns(at time: Date, lastWeighIn: Date?,
                                         center: UNUserNotificationCenter) {
        var cal = Calendar.current; cal.timeZone = .current
        let now = Date()
        let today = cal.startOfDay(for: now)
        let weighedToday = lastWeighIn.map { cal.isDate($0, inSameDayAs: now) } ?? false
        let (h, m) = hourMinute(time)
        for offset in 0..<weighDaysAhead {
            guard let day = cal.date(byAdding: .day, value: offset, to: today),
                  let fire = cal.date(bySettingHour: h, minute: m, second: 0, of: day),
                  fire > now else { continue }
            if offset == 0 && weighedToday { continue }
            let dc = cal.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            add(id: weighPrefix + dayKey(day, calendar: cal),
                title: "Pésate al despertar",
                body: "Después del baño y antes de comer o beber. La app usa la media de la semana, no el número de hoy.",
                trigger: UNCalendarNotificationTrigger(dateMatching: dc, repeats: false),
                center: center)
        }
    }

    private static func add(id: String, title: String, body: String,
                            trigger: UNNotificationTrigger, center: UNUserNotificationCenter) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    private static func hourMinute(_ date: Date) -> (Int, Int) {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 21, c.minute ?? 0)
    }

    private static func dayKey(_ date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}
