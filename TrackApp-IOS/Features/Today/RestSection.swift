//
//  RestSection.swift
//  TrackApp-IOS
//
//  Tarjeta "Descanso": media de sueño de 7 noches, regularidad y su efecto en la
//  composición (el sueño corto sube la grasa abdominal y frena la recuperación).
//

import SwiftUI

struct RestSection: View {
    let insight: SleepInsight

    private var color: Color {
        switch insight.zone {
        case .good: .protein
        case .low: .carbs
        case .poor: .destructive
        case .unknown: .mutedForeground
        }
    }

    private var zoneLabel: String {
        switch insight.zone {
        case .good: "buen descanso"
        case .low: "algo corto"
        case .poor: "insuficiente"
        case .unknown: "sin datos"
        }
    }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "moon.zzz.fill")
                        .font(.body(14, weight: .semibold))
                        .foregroundStyle(color)
                    Text("Descanso")
                        .font(.body(15, weight: .semibold))
                        .foregroundStyle(Color.appForeground)
                    Spacer()
                    Text(zoneLabel)
                        .font(.body(12, weight: .medium))
                        .foregroundStyle(color)
                }

                if insight.zone == .unknown {
                    Text("Aún sin datos de sueño. Conecta tu Xiaomi Band 10 (Mi Fitness → Salud) y aquí verás tu media de las últimas noches y su efecto en tu grasa abdominal.")
                        .font(.body(12))
                        .foregroundStyle(Color.mutedForeground)
                } else {
                    HStack(alignment: .lastTextBaseline, spacing: 8) {
                        Text(Fmt.sleep(minutes: insight.avgMin))
                            .font(.display(28))
                            .monospacedDigit()
                            .foregroundStyle(color)
                        Text("media · \(insight.nightsTracked) noche\(insight.nightsTracked == 1 ? "" : "s")")
                            .font(.body(12))
                            .foregroundStyle(Color.mutedForeground)
                        Spacer()
                        if let last = insight.lastNightMin {
                            VStack(alignment: .trailing, spacing: 1) {
                                Text(Fmt.sleep(minutes: last)).font(.body(14, weight: .medium)).monospacedDigit()
                                    .foregroundStyle(Color.appForeground)
                                Text("anoche").font(.body(10)).foregroundStyle(Color.mutedForeground)
                            }
                        }
                    }

                    // Hechos: noches cortas + regularidad.
                    HStack(spacing: 14) {
                        Label("\(insight.shortNights) < 7 h", systemImage: "exclamationmark.circle")
                            .foregroundStyle(insight.shortNights > 0 ? Color.carbs : Color.mutedForeground)
                        if let v = insight.variabilityMin {
                            Label("±\(Fmt.sleep(minutes: v)) de regularidad", systemImage: "waveform.path.ecg")
                                .foregroundStyle(v > 60 ? Color.carbs : Color.mutedForeground)
                        }
                    }
                    .font(.body(12))

                    Text(verdict)
                        .font(.body(12))
                        .foregroundStyle(insight.zone == .good ? Color.mutedForeground : color)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var verdict: String {
        switch insight.zone {
        case .good:
            "Buen descanso: es tu aliado para ganar músculo y movilizar la grasa abdominal. Mantén la regularidad."
        case .low:
            "Duermes algo corto. Subir a 7-8 h mejora la recuperación y la sensibilidad a la insulina — clave para bajar la grasa de la cintura."
        case .poor:
            "Sueño insuficiente: en estudios sube la grasa visceral ~9-11 % y el apetito ~300 kcal/día, y desvía hacia perder músculo. Es probablemente tu palanca oculta más importante ahora mismo."
        case .unknown:
            ""
        }
    }
}

/// Hoja de detalle abierta desde la tarjeta Sueño de la sección Actividad.
struct SleepDetailSheet: View {
    let insight: SleepInsight

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                RestSection(insight: insight)
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color.appBackground)
            .navigationTitle("Sueño y descanso")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
