import SwiftUI

struct RootTabView: View {
    @Environment(AppRouter.self) private var router
    /// Cambia al pasar de día; fuerza recrear Alimentación y Piel para recomputar los registros del día.
    @State private var dayID = FoodTotalsStore.dayKey(.now)

    var body: some View {
        @Bindable var router = router

        TabView(selection: $router.selectedTab) {
            // Tab 1: Alimentación — resumen del día, comidas y sus ajustes + coach de nutrición.
            Tab("Alimentación", systemImage: "fork.knife", value: AppTab.food) {
                NavigationStack {
                    TodayView()
                        .toolbar(.hidden, for: .navigationBar)
                        .coachButton(.nutrition)
                }
                .id(dayID)
            }

            // Tab 2: Entreno — fuerza/calistenia/movilidad/pasos + coach de entreno.
            Tab("Entreno", systemImage: "dumbbell.fill", value: AppTab.training) {
                NavigationStack {
                    TrainingView()
                        .toolbar(.hidden, for: .navigationBar)
                        .coachButton(.training)
                }
            }

            // Tab 3: Piel — rutina y registro + coach de piel.
            Tab("Piel", systemImage: "face.smiling", value: AppTab.skin) {
                NavigationStack {
                    SkinView()
                        .toolbar(.hidden, for: .navigationBar)
                        .coachButton(.skin)
                }
                // Si no, los toques tras medianoche irían al registro de ayer.
                .id(dayID)
            }

            // Tab 4: Suplementos — los que tomo, los que quiero empezar y los dejados.
            Tab("Suplementos", systemImage: "pills.fill", value: AppTab.supplements) {
                NavigationStack {
                    SupplementsView()
                }
                .id(dayID)
            }

            // Tab 5: Ajustes.
            Tab("Ajustes", systemImage: "gearshape.fill", value: AppTab.settings) {
                NavigationStack {
                    SettingsView()
                        .toolbar(.hidden, for: .navigationBar)
                        // El coach general vivía en Hoy; ahora queda aquí.
                        .coachButton(.general)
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
