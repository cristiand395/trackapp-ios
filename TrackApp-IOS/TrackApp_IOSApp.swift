//
//  TrackApp_IOSApp.swift
//  TrackApp-IOS
//
//  @main — ModelContainer + stores compartidos en el Environment (§3).
//

import SwiftUI
import SwiftData

@main
struct TrackApp_IOSApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var settings = AppSettings()
    @State private var health = HealthMetricsStore()
    @State private var router = AppRouter()
    @State private var coachHub = CoachHub()
    @Environment(\.scenePhase) private var scenePhase

    let container: ModelContainer = {
        let types: [any PersistentModel.Type] = [
            UserProfile.self, FoodLog.self, SavedMeal.self, PantryItem.self,
            GymExercise.self, Workout.self, WorkoutSetEntry.self,
            SkinRoutineStep.self, SkinDayLog.self, SkinTip.self, WeekPlan.self,
            ShoppingPlan.self, Supplement.self, SupplementIntake.self, LabPanel.self
        ]
        let schema = Schema(types)
        do {
            return try ModelContainer(for: schema)
        } catch {
            // Migración imposible (p. ej. un atributo nuevo sin valor por defecto):
            // NO matamos la app. Se recrea el almacén para que siga abriendo; los
            // datos históricos viven en Salud (peso, cintura, nutrición) y se releen.
            print("ModelContainer: migración fallida (\(error)). Recreando almacén.")
            let url = URL.applicationSupportDirectory.appending(path: "default.store")
            for suffix in ["", "-shm", "-wal"] {
                try? FileManager.default.removeItem(at: URL(filePath: url.path + suffix))
            }
            do {
                return try ModelContainer(for: schema)
            } catch {
                // Último recurso: almacén en memoria (la app abre, sin persistencia).
                print("ModelContainer: fallback en memoria (\(error)).")
                return try! ModelContainer(for: schema,
                    configurations: ModelConfiguration(isStoredInMemoryOnly: true))
            }
        }
    }()

    var body: some Scene {
        WindowGroup {
            AppRoot()
                .environment(settings)
                .environment(health)
                .environment(router)
                .environment(coachHub)
                .tint(Color.brand)
                .preferredColorScheme(settings.appearance.colorScheme)
                .task {
                    await health.requestAuthorization()
                    await health.refresh()
                }
                .onChange(of: scenePhase) { oldValue, newValue in
                    if newValue == .active {
                        Task { await health.refreshOnForeground() }
                    }
                }
        }
        .modelContainer(container)
    }
}

struct AppRoot: View {
    @Environment(\.modelContext) private var modelContext
    @State private var foodTotals: FoodTotalsStore? = nil
    @State private var qaRouter = QuickActionRouter.shared
    @Environment(\.scenePhase) private var scenePhase
    @Environment(HealthMetricsStore.self) private var health
    @Environment(AppSettings.self) private var settings
    @Environment(AppRouter.self) private var tabRouter

    var body: some View {
        RootTabView()
            .environment(foodTotals ?? FoodTotalsStore(context: modelContext))
            .task {
                if foodTotals == nil { foodTotals = FoodTotalsStore(context: modelContext) }
                ExerciseSeeder.runIfNeeded(context: modelContext) // banco de ejercicios precargado
                LabSeeder.runIfNeeded(context: modelContext)      // analíticas de LabSeed.json (local)
                await foodTotals?.refreshToday()
                await foodTotals?.refreshRecent(daysBack: 90)
                await health.refresh() // pesajes cargados ANTES de decidir el objetivo semanal
                tryWeeklyGoalUpdate()  // actualización semanal (lunes / nueva semana)
                QuickActionsUpdater.refresh(context: modelContext, mode: settings.quickActionMode)
                await NotificationManager.reschedule(settings) // recordatorios locales
                handlePendingQuickAction() // arranque en frío desde el icono
            }
            .onChange(of: qaRouter.pendingMealID) { _, _ in handlePendingQuickAction() }
            // Auto-sync con Salud según el intervalo elegido (§5.2), solo en primer plano.
            .task(id: settings.syncInterval) {
                guard let secs = settings.syncInterval.seconds else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(secs))
                    guard scenePhase == .active else { continue }
                    await health.refresh()
                    await foodTotals?.refreshToday()
                }
            }
            .onChange(of: scenePhase) { _, newValue in
                if newValue == .active {
                    Task {
                        await health.refreshOnForeground()
                        await foodTotals?.refreshToday()
                        tryWeeklyGoalUpdate() // por si tocaba y no se aplicó en frío
                    }
                } else if newValue == .background {
                    // Al ir a segundo plano, dejar los shortcuts del icono al día.
                    QuickActionsUpdater.refresh(context: modelContext, mode: settings.quickActionMode)
                }
            }
            // Al cambiar de día (app abierta pasada la medianoche): recalcular hoy.
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
                Task {
                    await health.refreshOnForeground()
                    await foodTotals?.refreshToday()
                    await foodTotals?.refreshRecent(daysBack: 90)
                }
            }
    }

    /// Aplica la actualización semanal del objetivo si corresponde (idempotente:
    /// solo actúa una vez por semana ISO y si hay mantenimiento real).
    private func tryWeeklyGoalUpdate() {
        guard let totals = foodTotals else { return }
        if let t = WeeklyGoalUpdater.runIfDue(context: modelContext, health: health,
                                              foodTotals: totals, weekday: settings.goalUpdateWeekday) {
            settings.goalFlash = "Objetivo de la semana actualizado: \(Fmt.int(t.kcal)) kcal · \(t.proteinG) g proteína."
        }
    }

    /// Registra la comida elegida desde una Quick Action del icono.
    private func handlePendingQuickAction() {
        guard let id = qaRouter.pendingMealID else { return }
        let totals = foodTotals ?? FoodTotalsStore(context: modelContext)
        if foodTotals == nil { foodTotals = totals }
        QuickMealLogger.log(mealID: id, context: modelContext, foodTotals: totals, tabRouter: tabRouter)
        qaRouter.pendingMealID = nil
    }
}
