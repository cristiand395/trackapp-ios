import SwiftUI

struct RootTabView: View {
    @Environment(AppRouter.self) private var router
    /// Cambia al pasar de día; fuerza recrear Alimentación y Piel para recomputar los registros del día.
    @State private var dayID = DayKey.string(.now)

    var body: some View {
        @Bindable var router = router

        TabView(selection: $router.selectedTab) {
            // Tab 1: Alimentación — resumen del día, comidas, suplementos y sus ajustes + coach de nutrición.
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

            // Tab 3: Sueño — noches de Salud, puntuación, preparación y lo que influye + coach de sueño.
            Tab("Sueño", systemImage: "bed.double.fill", value: AppTab.sleep) {
                NavigationStack {
                    SleepView()
                        .toolbar(.hidden, for: .navigationBar)
                        .coachButton(.sleep)
                }
                // La semana y "Antes de dormir" se calculan para el día de hoy.
                .id(dayID)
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
                        // El coach general vivía en Hoy; ahora queda aquí.
                        .coachButton(.general)
                }
            }
        }
        .tint(Color.brand)
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            dayID = DayKey.string(.now)
        }
    }
}

#Preview {
    RootTabView()
        .environment(AppRouter())
        .environment(AppSettings())
        .environment(HealthMetricsStore())
}
