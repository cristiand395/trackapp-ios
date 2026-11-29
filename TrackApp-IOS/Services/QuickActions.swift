//
//  QuickActions.swift
//  TrackApp-IOS
//
//  Acciones rápidas del icono (long-press): registran una comida guardada al instante.
//  - QuickActionRouter: transporta el id de la comida pulsada hasta la UI.
//  - QuickActionsUpdater: publica hasta 4 shortcuts (más usadas o marcadas).
//  - QuickMealLogger: registra la comida de un tirón.
//  - AppDelegate/SceneDelegate: capturan la pulsación (arranque frío y en caliente).
//

import SwiftUI
import SwiftData
import UIKit

enum QuickAction {
    static let type = "dev.cristiandavila.track.logMeal"
    static let mealIDKey = "mealID"
}

/// Puente entre el SceneDelegate (UIKit) y la UI (SwiftUI).
@Observable
final class QuickActionRouter {
    static let shared = QuickActionRouter()
    var pendingMealID: UUID?
    private init() {}
}

// MARK: - Publicar los shortcuts

enum QuickActionsUpdater {
    @MainActor
    static func refresh(context: ModelContext, mode: QuickActionMode) {
        var descriptor: FetchDescriptor<SavedMeal>
        switch mode {
        case .pinned:
            descriptor = FetchDescriptor<SavedMeal>(
                predicate: #Predicate { $0.isQuickAction },
                sortBy: [SortDescriptor(\.timesUsed, order: .reverse)])
        case .mostUsed:
            descriptor = FetchDescriptor<SavedMeal>(
                sortBy: [SortDescriptor(\.timesUsed, order: .reverse),
                         SortDescriptor(\.lastUsedAt, order: .reverse)])
        }
        descriptor.fetchLimit = 4
        let meals = (try? context.fetch(descriptor)) ?? []

        UIApplication.shared.shortcutItems = meals.map { meal in
            UIApplicationShortcutItem(
                type: QuickAction.type,
                localizedTitle: meal.name.capitalizedFirst,
                localizedSubtitle: "\(meal.kcal) kcal · P \(Int(meal.proteinG.rounded()))g",
                icon: UIApplicationShortcutIcon(systemImageName: meal.kind == .supplement ? "pills.fill" : "fork.knife"),
                userInfo: [QuickAction.mealIDKey: meal.id.uuidString as NSString]
            )
        }
    }
}

// MARK: - Registrar de un tirón

enum QuickMealLogger {
    @MainActor
    static func log(mealID: UUID, context: ModelContext, foodTotals: FoodTotalsStore, tabRouter: AppRouter) {
        let descriptor = FetchDescriptor<SavedMeal>(predicate: #Predicate { $0.id == mealID })
        guard let meal = try? context.fetch(descriptor).first else { return }

        let kcal = meal.kcal, p = meal.proteinG, c = meal.carbsG, f = meal.fatG, fib = meal.fiberG
        let log = FoodLog(loggedAt: .now, foodDescription: meal.name,
                          kcal: kcal, proteinG: p, carbsG: c, fatG: f, fiberG: fib,
                          source: .saved, breakdown: meal.breakdown)
        context.insert(log)
        meal.timesUsed += 1
        meal.lastUsedAt = .now
        try? context.save()

        let logID = log.id, at = log.loggedAt
        Task {
            await HealthKitService.shared.saveNutrition(foodLogID: logID, loggedAt: at, kcal: kcal,
                                                        proteinG: p, carbsG: c, fatG: f, fiberG: fib)
            await foodTotals.refreshToday()
            await foodTotals.refreshRecent(daysBack: 90)
        }
        tabRouter.go(to: .food)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}

// MARK: - Captura de la pulsación (UIKit)

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        WatchLink.shared.activate() // recoge las sesiones del reloj que esperaban en cola
        return true
    }

    func application(_ application: UIApplication,
                     configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        config.delegateClass = SceneDelegate.self
        return config
    }
}

final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        if let shortcut = connectionOptions.shortcutItem { handle(shortcut) }
    }

    func windowScene(_ windowScene: UIWindowScene,
                     performActionFor shortcutItem: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        completionHandler(handle(shortcutItem))
    }

    @discardableResult
    private func handle(_ shortcut: UIApplicationShortcutItem) -> Bool {
        guard shortcut.type == QuickAction.type,
              let idString = shortcut.userInfo?[QuickAction.mealIDKey] as? String,
              let id = UUID(uuidString: idString) else { return false }
        QuickActionRouter.shared.pendingMealID = id
        return true
    }
}
