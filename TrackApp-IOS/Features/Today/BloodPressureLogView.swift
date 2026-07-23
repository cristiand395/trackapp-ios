//
//  BloodPressureLogView.swift
//  TrackApp-IOS
//
//  Registro de tensión arterial (mmHg), sincronizado con Apple Salud.
//

import SwiftUI

struct BloodPressureLogView: View {
    @Environment(HealthMetricsStore.self) private var health

    @State private var systolic = 120
    @State private var diastolic = 80
    @State private var date = Date()
    @State private var saving = false

    private var entries: [BloodPressureReading] {
        health.bloodPressureSamples.sorted { $0.date > $1.date }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Sentado, 5 min de reposo, pies en el suelo y brazo a la altura del corazón. Sin café ni ejercicio 30 min antes. Toma 2 medidas con 1 min de diferencia y apunta la media. Se guarda en Apple Salud.")
                    .font(.body(13))
                    .foregroundStyle(Color.mutedForeground)

                Card {
                    VStack(alignment: .leading, spacing: 12) {
                        field("Sistólica (alta)", value: $systolic, unit: "mmHg")
                        Divider().overlay(Color.hairline)
                        field("Diastólica (baja)", value: $diastolic, unit: "mmHg")
                        Divider().overlay(Color.hairline)
                        DatePicker("Fecha", selection: $date, in: ...Date(), displayedComponents: [.date, .hourAndMinute])
                        categoryPreview
                        Button(saving ? "Guardando…" : "Añadir medición", action: add)
                            .buttonStyle(PrimaryButtonStyle())
                            .disabled(!valid || saving)
                    }
                }

                Text("No es diagnóstico: una lectura alta aislada no es hipertensión. Si tu media se mantiene alta varios días, consulta a tu médico.")
                    .font(.body(11))
                    .foregroundStyle(Color.mutedForeground)

                if !entries.isEmpty {
                    Text("HISTORIAL")
                        .font(.body(12, weight: .semibold)).tracking(1.2)
                        .foregroundStyle(Color.mutedForeground)
                    Card(padding: 0) {
                        VStack(spacing: 0) {
                            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                                if index > 0 { Divider().overlay(Color.hairline).padding(.leading, 16) }
                                row(entry)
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
        .navigationTitle("Tensión arterial")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if let last = entries.first { systolic = last.systolic; diastolic = last.diastolic }
        }
    }

    private var valid: Bool {
        (70...260).contains(systolic) && (40...160).contains(diastolic) && systolic > diastolic
    }

    private func field(_ label: String, value: Binding<Int>, unit: String) -> some View {
        HStack {
            Text(label).font(.body(15))
            Spacer()
            TextField("0", value: value, format: .number)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(width: 70)
                .padding(.horizontal, 8).padding(.vertical, 6)
                .background(Color.muted, in: .rect(cornerRadius: 10))
            Text(unit).font(.body(13)).foregroundStyle(Color.mutedForeground)
        }
    }

    private var categoryPreview: some View {
        let cat = BloodPressure.category(systolic: systolic, diastolic: diastolic)
        return HStack {
            Text("\(systolic)/\(diastolic)").font(.body(15, weight: .semibold)).monospacedDigit()
                .foregroundStyle(Color.appForeground)
            Spacer()
            Text(BloodPressure.label(cat).capitalizedFirst)
                .font(.body(13, weight: .medium))
                .foregroundStyle(Self.color(cat))
        }
    }

    private func row(_ entry: BloodPressureReading) -> some View {
        let cat = BloodPressure.category(systolic: entry.systolic, diastolic: entry.diastolic)
        return HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(Fmt.shortDate(entry.date)).font(.body(14)).foregroundStyle(Color.appForeground)
                Text(BloodPressure.label(cat).capitalizedFirst).font(.body(11)).foregroundStyle(Self.color(cat))
            }
            Spacer()
            Text("\(entry.systolic)/\(entry.diastolic)").font(.body(15, weight: .medium))
                .monospacedDigit().foregroundStyle(Color.appForeground)
            Button {
                Task { await HealthKitService.shared.deleteBloodPressure(id: entry.id); await health.refresh() }
            } label: {
                Image(systemName: "trash").foregroundStyle(Color.destructive)
            }
            .buttonStyle(.plain).padding(.leading, 12)
        }
        .padding(16)
    }

    static func color(_ c: BloodPressure.Category) -> Color {
        switch c {
        case .optimal, .normal: .protein
        case .highNormal: .carbs
        case .hypertension: .destructive
        }
    }

    private func add() {
        guard valid else { return }
        let s = systolic, d = diastolic, when = date
        saving = true
        Task {
            try? await HealthKitService.shared.saveBloodPressure(systolic: s, diastolic: d, date: when)
            await health.refresh()
            saving = false
        }
    }
}
