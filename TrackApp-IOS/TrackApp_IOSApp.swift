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
    @State private var foodTotals: FoodTotalsStore

    let container: ModelContainer = {
        let types: [any PersistentModel.Type] = [
            UserProfile.self, FoodLog.self, SavedMeal.self, PantryItem.self,
            GymExercise.self, Workout.self, WorkoutSetEntry.self,
            SkinRoutineStep.self, SkinDayLog.self, SkinTip.self, SkinProduct.self, WeekPlan.self,
            ShoppingPlan.self, Supplement.self, SupplementIntake.self, LabPanel.self,
            FoodDayFlag.self
        ]
        let schema = Schema(types)
        do {
            return try ModelContainer(for: schema)
        } catch {
            // Migración imposible (p. ej. un atributo nuevo sin valor por defecto):
            // NO matamos la app. Se aparta el almacén (no se borra: comidas, entrenos,
            // suplementos y analíticas solo viven aquí) y se crea uno vacío para que
            // siga abriendo. tools/pull-data.sh se trae StoreBackups/ al Mac para
            // poder recuperarlo.
            print("ModelContainer: migración fallida (\(error)). Apartando almacén.")
            let dir = URL.applicationSupportDirectory
            let backup = dir.appending(path: "StoreBackups/\(Int(Date.now.timeIntervalSince1970))",
                                       directoryHint: .isDirectory)
            try? FileManager.default.createDirectory(at: backup, withIntermediateDirectories: true)
            for suffix in ["", "-shm", "-wal"] {
                let name = "default.store" + suffix
                try? FileManager.default.moveItem(at: dir.appending(path: name),
                                                  to: backup.appending(path: name))
            }
            do {
                let fresh = try ModelContainer(for: schema)
                StoreRecovery.warning = "No se pudo abrir la base de datos y se apartó (StoreBackups). Ahora está vacía: no se exporta ni se sube a Supabase. Conecta el iPhone al Mac y ejecuta tools/pull-data.sh antes de apuntar nada."
                return fresh
            } catch {
                // Último recurso: almacén en memoria (la app abre, sin persistencia).
                print("ModelContainer: fallback en memoria (\(error)).")
                StoreRecovery.warning = "No se pudo abrir la base de datos: lo que apuntes ahora se perderá al cerrar la app. Conecta el iPhone al Mac y ejecuta tools/pull-data.sh."
                return try! ModelContainer(for: schema,
                    configurations: ModelConfiguration(isStoredInMemoryOnly: true))
            }
        }
    }()

    // Un solo store desde el arranque: antes se creaba uno desechable en cada render hasta que corría .task.
    init() { _foodTotals = State(initialValue: FoodTotalsStore(context: container.mainContext)) }

    var body: some Scene {
        WindowGroup {
            AppRoot()
                .environment(settings)
                .environment(health)
                .environment(router)
                .environment(coachHub)
                .environment(foodTotals)
                .tint(Color.brand)
                .preferredColorScheme(settings.appearance.colorScheme)
        }
        .modelContainer(container)
        // Copia en Supabase cuando iOS lo decida (BGAppRefreshTask).
        .backgroundTask(.appRefresh(CloudSync.refreshTaskID)) { [container] in
            await CloudSync.shared.backgroundRefresh(container: container)
        }
    }
}

/// Aviso cuando el almacén no se pudo abrir en este arranque. Mientras haya
/// aviso, la base es nueva (vacía o recién sembrada): no se exporta ni se sube,
/// para no pisar las copias buenas de iCloud y Supabase.
enum StoreRecovery {
    static var warning: String?
}

struct AppRoot: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(FoodTotalsStore.self) private var foodTotals
    @State private var qaRouter = QuickActionRouter.shared
    @Environment(\.scenePhase) private var scenePhase
    @Environment(HealthMetricsStore.self) private var health
    @Environment(AppSettings.self) private var settings
    @Environment(AppRouter.self) private var tabRouter

    var body: some View {
        RootTabView()
            .task {
                ExerciseSeeder.runIfNeeded(context: modelContext) // banco de ejercicios precargado
                LabSeeder.runIfNeeded(context: modelContext)      // analíticas de LabSeed.json (local)
                FoodSeeder.runIfNeeded(context: modelContext)     // productos de Consum y recetas
                Supplement.applyDoseFixes(context: modelContext)  // cápsulas en la dosis
                await foodTotals.refreshToday()
                await foodTotals.refreshRecent(daysBack: 90)
                await health.requestAuthorization()
                await health.refresh() // pesajes cargados ANTES de decidir el objetivo semanal
                await WatchWorkoutImporter.sync(context: modelContext) // sesiones del Apple Watch
                WatchLink.shared.start(context: modelContext, settings: settings) // rutinas y series de la app del reloj
                tryWeeklyGoalUpdate()  // actualización semanal (lunes / nueva semana)
                QuickActionsUpdater.refresh(context: modelContext, mode: settings.quickActionMode)
                await NotificationManager.reschedule(settings, lastWeighIn: health.latestWeighIn?.date) // recordatorios locales
                handlePendingQuickAction() // arranque en frío desde el icono
                exportData(.launch) // copia legible del histórico (Documents/Export)
                await CloudSync.shared.sync(context: modelContext) // copia en Supabase
                await foodTotals.refreshToday() // por si trajo comidas escritas por Claude
            }
            .onChange(of: qaRouter.pendingMealID) { _, _ in handlePendingQuickAction() }
            // Auto-sync con Salud según el intervalo elegido (§5.2), solo en primer plano.
            .task(id: settings.syncInterval) {
                guard let secs = settings.syncInterval.seconds else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(secs))
                    // Pantalla de rutina con cronómetro (la mantiene encendida): sin trabajo pesado que lo pare.
                    guard scenePhase == .active, !UIApplication.shared.isIdleTimerDisabled else { continue }
                    await CloudSync.shared.pullFromClaude(context: modelContext)
                    await health.refresh()
                    await foodTotals.refreshToday()
                }
            }
            .onChange(of: scenePhase) { _, newValue in
                if newValue == .active {
                    Task {
                        await CloudSync.shared.pullFromClaude(context: modelContext)
                        await health.refresh()
                        await foodTotals.refreshToday()
                        await WatchWorkoutImporter.sync(context: modelContext)
                        tryWeeklyGoalUpdate() // por si tocaba y no se aplicó en frío
                        // Si el pesaje de hoy ya llegó a Salud, quitar el aviso de hoy.
                        await NotificationManager.reschedule(settings, lastWeighIn: health.latestWeighIn?.date)
                        await CloudSync.shared.sync(context: modelContext)
                        await foodTotals.refreshToday()
                    }
                } else if newValue == .background {
                    // Al ir a segundo plano, dejar los shortcuts del icono al día.
                    QuickActionsUpdater.refresh(context: modelContext, mode: settings.quickActionMode)
                    exportData(.background)
                    syncOnBackground()
                }
            }
            // Cualquier guardado en SwiftData deja pendiente la próxima exportación.
            .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)) { _ in
                DataExporter.hasUnexportedChanges = true
            }
            // Al cambiar de día (app abierta pasada la medianoche): recalcular hoy.
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
                Task {
                    await health.refresh()
                    await foodTotals.refreshToday()
                    await foodTotals.refreshRecent(daysBack: 90)
                }
            }
    }

    /// Aplica la actualización semanal del objetivo si corresponde (idempotente:
    /// solo actúa una vez por semana ISO y si hay mantenimiento real).
    private func tryWeeklyGoalUpdate() {
        if let t = WeeklyGoalUpdater.runIfDue(context: modelContext, health: health,
                                              foodTotals: foodTotals, weekday: settings.goalUpdateWeekday) {
            settings.goalFlash = "Objetivo de la semana actualizado: \(Fmt.int(t.kcal)) kcal · \(t.proteinG) g proteína."
        }
    }

    private func exportData(_ trigger: DataExporter.Trigger) {
        DataExporter.exportIfDue(trigger, context: modelContext, health: health, foodTotals: foodTotals)
    }

    /// Sube a Supabase lo registrado antes de cerrar, con tiempo extra pedido a
    /// iOS, y deja pedida la próxima sincronización en segundo plano.
    private func syncOnBackground() {
        CloudSync.shared.scheduleBackgroundRefresh()
        var taskID = UIBackgroundTaskIdentifier.invalid
        taskID = UIApplication.shared.beginBackgroundTask(withName: "CloudSync") {
            UIApplication.shared.endBackgroundTask(taskID)
            taskID = .invalid
        }
        Task {
            await CloudSync.shared.sync(context: modelContext)
            if taskID != .invalid { UIApplication.shared.endBackgroundTask(taskID) }
        }
    }

    /// Registra la comida elegida desde una Quick Action del icono.
    private func handlePendingQuickAction() {
        guard let id = qaRouter.pendingMealID else { return }
        QuickMealLogger.log(mealID: id, context: modelContext, foodTotals: foodTotals, tabRouter: tabRouter)
        qaRouter.pendingMealID = nil
    }
}
