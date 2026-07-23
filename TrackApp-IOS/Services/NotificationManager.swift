//
//  NotificationManager.swift
//  TrackApp-IOS
//
//  Recordatorios locales (sin servidor): registrar comidas al final del día y
//  pesarse + medir cintura los lunes. Reprograma según las preferencias.
//

import Foundation
import UserNotifications

enum NotificationManager {
    private static let mealID = "reminder.meal"
    private static let mondayID = "reminder.monday"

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
    @MainActor
    static func reschedule(_ settings: AppSettings) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [mealID, mondayID])

        guard settings.mealReminderEnabled || settings.mondayReminderEnabled else { return }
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
                body: "Pésate y mide tu cintura: hoy se recalcula tu objetivo de la semana.",
                trigger: UNCalendarNotificationTrigger(dateMatching: dc, repeats: true),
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
}
