//
//  RecommendationDetail.swift
//  TrackApp-IOS
//
//  Modal explicativo de una fila de recomendaciones (§12.3): QUÉ ES / FÓRMULA /
//  CON TUS DATOS. La fila del TDEE incluye la gráfica de 30 días (Swift Charts).
//

import SwiftUI
import Charts

enum RecRow: String, Identifiable {
    case bmr, tdee, balance, kcal, protein, time
    var id: String { rawValue }
}

struct DayEnergy: Identifiable {
    let id = UUID()
    let date: Date
    let resting: Int
    let active: Int
    var total: Int { resting + active }
}

struct RecommendationDetail: View {
    let row: RecRow
    let goalTarget: GoalTarget
    let bmr: Int
    let leanMassKg: Double
    let weightKg: Double
    let maintenanceSource: MaintenanceSource?
    let dailyEnergy: [DayEnergy]

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    block("QUÉ ES", queEs)
                    block("FÓRMULA", formula)
                    block("CON TUS DATOS", conTusDatos)

                    if row == .tdee {
                        TDEEChart(data: dailyEnergy, mean: goalTarget.maintenanceKcal)
                            .frame(height: 220)
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color.appBackground)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { dismiss() }
                }
            }
        }
        .presentationDetents(row == .tdee ? [.large] : [.medium, .large])
    }

    private func block(_ label: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.body(11, weight: .semibold))
                .tracking(1.0)
                .foregroundStyle(Color.mutedForeground)
            Text(text)
                .font(.body(15))
                .foregroundStyle(Color.appForeground)
        }
    }

    private var title: String {
        switch row {
        case .bmr: "Metabolismo basal (BMR)"
        case .tdee: "Gasto total diario (TDEE)"
        case .balance: "Balance diario"
        case .kcal: "Calorías objetivo/día"
        case .protein: "Proteína objetivo/día"
        case .time: "Tiempo estimado"
        }
    }

    private var queEs: String {
        switch row {
        case .bmr: "Las calorías que tu cuerpo quema en reposo absoluto para mantenerte vivo."
        case .tdee: "Tu gasto energético total diario. La app elige una única estimación válida y descarta valores inferiores a tu BMR."
        case .balance: "El ajuste sobre tu TDEE para acercarte a tu objetivo de forma segura."
        case .kcal: "Tu objetivo diario de calorías: cuánto comer para progresar."
        case .protein: "Tu objetivo diario de proteína para preservar y ganar músculo."
        case .time: "Tiempo estimado para alcanzar tu peso objetivo al ritmo recomendado."
        }
    }

    private var formula: String {
        switch row {
        case .bmr: "Katch-McArdle: 370 + 21,6 × masa magra (kg)."
        case .tdee:
            switch maintenanceSource {
            case .adaptive: "Media de ingesta de días completos − cambio de peso diario × 7.700. Requiere ≥80% de cobertura y ~3 semanas de datos."
            case .healthKit: "Media de energía en reposo + activa de los últimos 28 días completos con datos de Salud."
            case nil: "Sin una estimación que supere los controles de calidad no se publica un TDEE."
            }
        case .balance:
            switch goalTarget.mode {
            case .bulk: "Ritmo objetivo × 7.700 ÷ 7, con tope del 15% del mantenimiento y guardarraíl de cintura."
            case .cut: "Ritmo objetivo × 7.700 ÷ 7, con un máximo de 0,70 kg/semana."
            case .recomp: "Mantenimiento: 0 kcal de ajuste, con proteína alta."
            }
        case .kcal: "max(1400, TDEE + balance diario)."
        case .protein: "2,0 g × kg de peso corporal (banda con evidencia: 1,6–2,2)."
        case .time: "|Δ peso| ÷ ritmo objetivo del motor (fecha agresiva acotada a la banda segura)."
        }
    }

    private var conTusDatos: String {
        switch row {
        case .bmr:
            "370 + 21,6 × \(Fmt.decimal(leanMassKg, places: 1)) = \(Fmt.int(bmr)) kcal."
        case .tdee:
            "\(Fmt.int(goalTarget.maintenanceKcal)) kcal/día mediante \(maintenanceSource?.label ?? "los datos disponibles")."
        case .balance:
            switch goalTarget.mode {
            case .bulk, .cut:
                "\(Fmt.signedInt(goalTarget.balanceKcal)) kcal sobre \(Fmt.int(goalTarget.maintenanceKcal)) → ritmo objetivo \(Fmt.signed(goalTarget.targetRateKgPerWeek)) kg/sem."
            case .recomp: "Mantenimiento + proteína alta."
            }
        case .kcal:
            "max(1400, \(Fmt.int(goalTarget.maintenanceKcal)) \(goalTarget.balanceKcal >= 0 ? "+" : "−") \(abs(goalTarget.balanceKcal))) = \(Fmt.int(goalTarget.kcal)) kcal."
        case .protein:
            "2,0 × \(Fmt.decimal(weightKg, places: 1)) = \(goalTarget.proteinG) g."
        case .time:
            if let weeks = goalTarget.weeksNeeded {
                "≈ \(Int(weeks.rounded())) semanas para el peso objetivo; no equivale al tiempo necesario para ganar esa cantidad de músculo."
            } else {
                "Ya estás en tu objetivo (recomposición): sin fecha que estimar."
            }
        }
    }
}

// MARK: - Gráfica TDEE (§12.3)

private struct TDEEChart: View {
    let data: [DayEnergy]
    let mean: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if data.isEmpty {
                Text("Aún sin registros del último mes.")
                    .font(.body(13))
                    .foregroundStyle(Color.mutedForeground)
            } else {
                Chart {
                    ForEach(data) { day in
                        BarMark(
                            x: .value("Día", day.date, unit: .day),
                            y: .value("Reposo", day.resting)
                        )
                        .foregroundStyle(Color.muted.opacity(0.55))

                        BarMark(
                            x: .value("Día", day.date, unit: .day),
                            y: .value("Activa", day.active)
                        )
                        .foregroundStyle(Color.kcal)
                    }
                    RuleMark(y: .value("Media", mean))
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                        .foregroundStyle(Color.brand)
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day, count: 6)) { value in
                        AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading)
                }

                HStack(spacing: 14) {
                    legend(Color.muted.opacity(0.55), "Reposo")
                    legend(Color.kcal, "Activa")
                    legend(Color.brand, "Media")
                }
                .font(.body(11))
                .foregroundStyle(Color.mutedForeground)
            }
        }
    }

    private func legend(_ color: Color, _ label: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 10, height: 10)
            Text(label)
        }
    }
}
