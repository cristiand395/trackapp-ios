//
//  WeightCompositionTile.swift
//  TrackApp-IOS
//
//  Tarjeta "Peso y composición" de Ajustes › Objetivo y nutrición: cambios de
//  peso/grasa/masa magra y veredicto de tendencia. Estados vacíos incluidos.
//

import SwiftUI

struct WeightCompositionTile: View {
    let trend: CompositionTrend
    var waist: WaistTrend = WaistTrend()
    /// Acción "Ajustar" → editor de objetivo (solo en estados de aviso).
    var onAdjust: () -> Void = {}
    /// Acción para registrar cintura.
    var onLogWaist: () -> Void = {}

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                header
                if hasEnoughData {
                    metricsRow
                    verdictLine
                } else {
                    Text(emptyMessage)
                        .font(.body(12))
                        .foregroundStyle(Color.mutedForeground)
                }
                waistLine
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "waveform.path.ecg")
                .font(.body(15, weight: .medium))
                .foregroundStyle(Color.brand)
            Text("Peso y composición")
                .font(.body(14, weight: .semibold))
                .foregroundStyle(Color.appForeground)
            Spacer(minLength: 8)
            Text(metaText)
                .font(.body(11))
                .monospacedDigit()
                .foregroundStyle(Color.mutedForeground)
            Button(action: onLogWaist) {
                Image(systemName: "plus.circle")
                    .font(.body(16))
                    .foregroundStyle(Color.brand)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Registrar cintura")
        }
    }

    // MARK: - Cintura

    @ViewBuilder
    private var waistLine: some View {
        if let cm = waist.currentCm {
            HStack(spacing: 6) {
                Image(systemName: "figure.arms.open").foregroundStyle(Color.mutedForeground)
                Text("Cintura \(Fmt.decimal(cm)) cm")
                    .foregroundStyle(Color.appForeground)
                if let change = waist.changeCm {
                    Text("· \(Fmt.signed(change)) cm en \(waist.spanDays)d")
                        .foregroundStyle(change <= 0 ? Color.brandText : Color.destructive)
                }
                Spacer(minLength: 0)
            }
            .font(.body(12))
            .monospacedDigit()
        } else {
            Button(action: onLogWaist) {
                Text("Añade tu cintura para un seguimiento de grasa más fiable")
                    .font(.body(12))
                    .foregroundStyle(Color.brandText)
            }
            .buttonStyle(.plain)
        }
    }

    private var metaText: String {
        guard trend.points > 0 else { return "28 días" }
        let pesajes = "\(trend.points) pesaje\(trend.points == 1 ? "" : "s")"
        let days = hasEnoughData ? "\(trend.spanDays)d" : "28 días"
        return "\(pesajes) · \(days)"
    }

    // MARK: - Métricas

    private var metricsRow: some View {
        HStack(alignment: .top, spacing: 12) {
            metric("PESO", value: trend.weightChangeKg, color: .appForeground)
            metric("GRASA EST.", value: trend.fatMassChangeKg, color: fatColor)
            metric("MAGRA EST.", value: trend.leanMassChangeKg, color: muscleColor)
        }
    }

    private func metric(_ label: String, value: Double?, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.body(11, weight: .medium))
                .tracking(0.5)
                .foregroundStyle(Color.mutedForeground)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value.map { Fmt.signed($0, places: 1) } ?? Fmt.dash)
                    .font(.display(18))
                    .monospacedDigit()
                    .foregroundStyle(color)
                if value != nil {
                    Text("kg")
                        .font(.body(11))
                        .foregroundStyle(Color.mutedForeground)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var fatColor: Color {
        guard let f = trend.fatMassChangeKg else { return .appForeground }
        return f > 0 ? .destructive : .brandText
    }

    private var muscleColor: Color {
        guard let m = trend.leanMassChangeKg else { return .appForeground }
        return m < 0 ? .destructive : .brandText
    }

    // MARK: - Veredicto

    @ViewBuilder
    private var verdictLine: some View {
        let v = verdict
        HStack(spacing: 8) {
            Text(v.text)
                .font(.body(12, weight: .medium))
                .foregroundStyle(v.warning ? Color.destructive : Color.appForeground)
            Spacer(minLength: 4)
            if v.warning {
                Button("Ajustar", action: onAdjust)
                    .font(.body(12, weight: .semibold))
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.brandText)
            }
        }
    }

    /// Veredicto: peso + cintura son más fiables que la BIA para juzgar si lo
    /// que se mueve es grasa, y mandan. Pero cuando la báscula señala pérdida de
    /// masa magra o ganancia de grasa, eso NO se puede tapar con "peso y cintura
    /// bajan": es justo el caso en que adelgazar es mala noticia, y el aviso
    /// contradiría los kilos que la propia tarjeta muestra encima.
    private var verdict: (text: String, warning: Bool) {
        if trend.status == .muscleLoss, let lean = trend.leanMassChangeKg {
            let context = (trend.weightChangeKg ?? 0) < -0.3 && (waist.changeCm ?? 0) < -0.3
                ? "Bajas peso y cintura, pero la báscula" : "La báscula"
            return ("\(context) apunta a pérdida de masa magra (\(Fmt.signed(lean)) kg): revisa energía, proteína y fuerza.", true)
        }
        if trend.status == .fatGain, let fat = trend.fatMassChangeKg {
            if let waistChange = waist.changeCm, waistChange < -0.3 {
                return ("Señales cruzadas: la BIA estima grasa \(Fmt.signed(fat)) kg, pero la cintura baja \(Fmt.signed(waistChange)) cm. Mantén mediciones comparables antes de ajustar calorías.", false)
            }
            return ("La báscula apunta a ganancia de grasa (\(Fmt.signed(fat)) kg). Revisa tu balance calórico.", true)
        }
        if let w = trend.weightChangeKg, let c = waist.changeCm {
            let wUp = w > 0.3, wDown = w < -0.3
            let cUp = c > 0.3, cDown = c < -0.3
            if wUp && !cUp { return ("Ganas peso sin subir cintura: probable masa magra 💪", false) }
            if wUp && cUp { return ("Ganas peso y cintura: entra algo de grasa, vigila el superávit.", false) }
            if wDown && cDown { return ("Perdiendo grasa (peso y cintura ↓).", false) }
            if !wUp && !wDown && cDown { return ("Recomposición: peso estable y cintura ↓.", false) }
            if cUp && !wUp { return ("Cintura ↑ sin ganar peso: posible grasa. Revisa tu balance.", true) }
            return ("Sin cambios claros aún.", false)
        }
        return (biaVerdictText, false)
    }

    private var biaVerdictText: String {
        switch trend.status {
        case .recomp: "Recomposición en marcha: grasa ↓ y masa magra ↑"
        case .fatLoss: "Perdiendo grasa, masa magra estable"
        case .leanGain: "Ganando masa magra, grasa estable"
        case .muscleLoss: "Posible pérdida de masa magra: asegúrate de comer suficiente, proteína alta y entrenar fuerza."
        case .fatGain: "La grasa parece subir. Revisa tu balance calórico."
        case .stalled: "Sin cambios apreciables todavía"
        case .noFat: "Registra tu % de grasa para juzgar la recomposición"
        case .insufficient: ""
        }
    }

    // MARK: - Estados vacíos

    private var hasEnoughData: Bool {
        trend.status != .insufficient
    }

    private var emptyMessage: String {
        if trend.points < 2 {
            return "Registra tu peso para ver la tendencia."
        }
        return "Necesito ~3 semanas de pesajes para ver la tendencia (llevas \(trend.points))."
    }
}

#Preview {
    var t = CompositionTrend()
    t.status = .recomp
    t.points = 12
    t.spanDays = 28
    t.weightChangeKg = -0.3
    t.fatMassChangeKg = -1.2
    t.leanMassChangeKg = 0.9

    return WeightCompositionTile(trend: t)
        .padding()
        .background(Color.appBackground)
}
