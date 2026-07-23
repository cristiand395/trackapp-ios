import SwiftUI

struct RootTabView: View {
    @Environment(AppRouter.self) private var router
    /// Cambia al pasar de día; fuerza recrear Hoy para recomputar los rangos de @Query.
    @State private var dayID = RootTabView.currentDayKey()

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
            dayID = RootTabView.currentDayKey()
        }
    }

    static func currentDayKey() -> String {
        var cal = Calendar.current
        cal.timeZone = .current
        let c = cal.dateComponents([.year, .month, .day], from: Date())
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}

#Preview {
    RootTabView()
        .environment(AppRouter())
        .environment(AppSettings())
        .environment(HealthMetricsStore())
}
