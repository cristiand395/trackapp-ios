import SwiftUI

struct RootTabView: View {
    @Environment(AppRouter.self) private var router
    /// Cambia al pasar de día; fuerza recrear Hoy y Piel para recomputar los registros del día.
    @State private var dayID = FoodTotalsStore.dayKey(.now)

    var body: some View {
        @Bindable var router = router

        TabView(selection: $router.selectedTab) {
            // Tab 1: Hoy — dashboard + coach general.
            Tab("Hoy", systemImage: "house.fill", value: AppTab.today) {
                NavigationStack {
                    TodayView()
                        .toolbar(.hidden, for: .navigationBar)
                        .coachButton(.general)
                }
                .id(dayID)
            }

            // Tab 2: Comidas — registro + coach de nutrición.
            Tab("Comidas", systemImage: "fork.knife", value: AppTab.food) {
                NavigationStack {
                    FoodView()
                        .toolbar(.hidden, for: .navigationBar)
                        .coachButton(.nutrition)
                }
            }

            // Tab 3: Entreno — fuerza/calistenia/movilidad/pasos + coach de entreno.
            Tab("Entreno", systemImage: "dumbbell.fill", value: AppTab.training) {
                NavigationStack {
                    TrainingView()
                        .toolbar(.hidden, for: .navigationBar)
                        .coachButton(.training)
                }
            }

            // Tab 4: Piel — rutina y registro + coach de piel.
            Tab("Piel", systemImage: "face.smiling", value: AppTab.skin) {
                NavigationStack {
                    SkinView()
                        .toolbar(.hidden, for: .navigationBar)
                        .coachButton(.skin)
                }
                // Si no, los toques tras medianoche irían al registro de ayer.
                .id(dayID)
            }

            // Tab 5: Ajustes.
            Tab("Ajustes", systemImage: "gearshape.fill", value: AppTab.settings) {
                NavigationStack {
                    SettingsView()
                        .toolbar(.hidden, for: .navigationBar)
                }
            }
        }
        .tint(Color.brand)
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            dayID = FoodTotalsStore.dayKey(.now)
        }
    }
}

#Preview {
    RootTabView()
        .environment(AppRouter())
        .environment(AppSettings())
        .environment(HealthMetricsStore())
}
