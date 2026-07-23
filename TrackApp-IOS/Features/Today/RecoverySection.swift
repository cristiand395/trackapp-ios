//
//  RecoverySection.swift
//  TrackApp-IOS
//
//  Tarjeta "Recuperación": pulso en reposo (RHR) y HRV frente a tu línea base.
//  RHR al alza o HRV a la baja avisa de fatiga/estrés — guardarraíl al construir
//  músculo con sueño corto.
//

import SwiftUI

struct RecoverySection: View {
    let insight: RecoveryInsight

    private var color: Color {
        switch insight.status {
        case .good: .protein
        case .caution: .carbs
        case .strain: .destructive
        case .unknown: .mutedForeground
        }
    }
    private var statusLabel: String {
        switch insight.status {
        case .good: "buena recuperación"
        case .caution: "vigilar"
        case .strain: "fatiga / poca recuperación"
        case .unknown: "sin datos"
        }
    }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "heart.text.square.fill")
                        .font(.body(14, weight: .semibold))
                        .foregroundStyle(color)
                    Text("Recuperación")
                        .font(.body(15, weight: .semibold))
                        .foregroundStyle(Color.appForeground)
                    Spacer()
                    Text(statusLabel).font(.body(12, weight: .medium)).foregroundStyle(color)
                }

                if insight.status == .unknown {
                    Text("Aún sin pulso en reposo ni HRV. Duerme con la Band 10 (Mi Fitness → Salud) unos días y aquí verás tu recuperación frente a tu línea base.")
                        .font(.body(12)).foregroundStyle(Color.mutedForeground)
                } else {
                    HStack(spacing: 12) {
                        // Pulso en reposo: más bajo = mejor (subir = malo).
                        metricTile(
                            "Pulso reposo", icon: "heart.fill",
                            value: insight.restingHR.latest.map { "\(Int($0.rounded())) bpm" },
                            baseline: insight.restingHR.baseline.map { "base \(Int($0.rounded()))" },
                            deltaPct: insight.restingHR.deltaPct, higherIsBetter: false)
                        // HRV: más alto = mejor (bajar = malo).
                        metricTile(
                            "HRV", icon: "waveform.path.ecg",
                            value: insight.hrv.latest.map { "\(Int($0.rounded())) ms" },
                            baseline: insight.hrv.baseline.map { "base \(Int($0.rounded()))" },
                            deltaPct: insight.hrv.deltaPct, higherIsBetter: true)
                    }
                    Text(verdict).font(.body(12))
                        .foregroundStyle(insight.status == .good ? Color.mutedForeground : color)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func metricTile(_ label: String, icon: String, value: String?, baseline: String?,
                            deltaPct: Double?, higherIsBetter: Bool) -> some View {
        // Bueno = flecha en la dirección deseada.
        let arrow: (String, Color)? = {
            guard let d = deltaPct, abs(d) >= 2 else { return nil }
            let rising = d > 0
            let good = rising == higherIsBetter
            return (rising ? "arrow.up" : "arrow.down", good ? Color.protein : Color.destructive)
        }()
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.body(11, weight: .semibold)).foregroundStyle(color)
                Text(label.uppercased()).font(.body(10, weight: .medium)).tracking(0.5)
                    .foregroundStyle(Color.mutedForeground)
            }
            HStack(spacing: 5) {
                Text(value ?? Fmt.dash).font(.display(19)).monospacedDigit()
                    .foregroundStyle(Color.appForeground)
                if let arrow { Image(systemName: arrow.0).font(.body(11, weight: .bold)).foregroundStyle(arrow.1) }
            }
            Text(baseline ?? " ").font(.body(10)).foregroundStyle(Color.mutedForeground)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color.muted.opacity(0.4), in: .rect(cornerRadius: Radius.base))
    }

    private var verdict: String {
        switch insight.status {
        case .good:
            "Recuperación en línea con tu base: buen momento para entrenar fuerte y construir músculo."
        case .caution:
            "Una señal fuera de tu base (pulso algo alto o HRV algo baja). Prioriza dormir y no encadenes días muy exigentes."
        case .strain:
            "Pulso en reposo alto y HRV baja a la vez: tu cuerpo pide recuperación. Baja la intensidad, duerme 7-8 h y asegúrate de comer suficiente — no es momento de forzar."
        case .unknown:
            ""
        }
    }
}
