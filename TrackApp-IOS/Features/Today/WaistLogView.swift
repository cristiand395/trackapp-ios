//
//  WaistLogView.swift
//  TrackApp-IOS
//
//  Registro de cintura (cm), sincronizado con Apple Salud (lectura/escritura).
//

import SwiftUI

struct WaistLogView: View {
    @Environment(HealthMetricsStore.self) private var health

    @State private var cm: Double = 80
    @State private var date = Date()
    @State private var saving = false

    private var entries: [WaistSample] {
        health.waistSamples.sorted { $0.date > $1.date }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Mide en el ombligo, relajado, por la mañana. Se guarda en Apple Salud. La tendencia es lo que importa.")
                    .font(.body(13))
                    .foregroundStyle(Color.mutedForeground)

                Card {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("Cintura").font(.body(15))
                            Spacer()
                            TextField("cm", value: $cm, format: .number.precision(.fractionLength(0...1)))
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .monospacedDigit()
                                .frame(width: 80)
                                .padding(.horizontal, 8).padding(.vertical, 6)
                                .background(Color.muted, in: .rect(cornerRadius: 10))
                            Text("cm").foregroundStyle(Color.mutedForeground)
                        }
                        DatePicker("Fecha", selection: $date, in: ...Date(), displayedComponents: .date)
                        Button(saving ? "Guardando…" : "Añadir medición", action: add)
                            .buttonStyle(PrimaryButtonStyle())
                            .disabled(cm <= 0 || saving)
                    }
                }

                if !entries.isEmpty {
                    Text("HISTORIAL")
                        .font(.body(12, weight: .semibold)).tracking(1.2)
                        .foregroundStyle(Color.mutedForeground)
                    Card(padding: 0) {
                        VStack(spacing: 0) {
                            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                                if index > 0 { Divider().overlay(Color.hairline).padding(.leading, 16) }
                                HStack {
                                    Text(Fmt.shortDate(entry.date)).font(.body(14))
                                        .foregroundStyle(Color.appForeground)
                                    Spacer()
                                    Text("\(Fmt.decimal(entry.cm)) cm").font(.body(14, weight: .medium))
                                        .monospacedDigit().foregroundStyle(Color.appForeground)
                                    Button {
                                        Task { await HealthKitService.shared.deleteWaist(id: entry.id); await health.refresh() }
                                    } label: {
                                        Image(systemName: "trash").foregroundStyle(Color.destructive)
                                    }
                                    .buttonStyle(.plain).padding(.leading, 12)
                                }
                                .padding(16)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: Metrics.contentMaxWidth)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Metrics.hPadding)
            .padding(.vertical, 20)
        }
        .background(Color.appBackground)
        .scrollDismissesKeyboard(.interactively)
        .keyboardDoneToolbar()
        .navigationTitle("Cintura")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if let last = entries.first { cm = last.cm } }
    }

    private func add() {
        guard cm > 0 else { return }
        let value = (cm * 10).rounded() / 10
        let when = date
        saving = true
        Task {
            try? await HealthKitService.shared.saveWaist(cm: value, date: when)
            await health.refresh()
            saving = false
        }
    }
}
