//
//  LabPanelEditor.swift
//  TrackApp-IOS
//
//  Alta y edición de una analítica: fecha, condiciones de la extracción, datos
//  del mismo día y los valores del informe por categoría (vacío = no medido).
//

import SwiftUI
import SwiftData

struct LabPanelEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    /// nil = analítica nueva.
    let panel: LabPanel?

    @State private var date = Date()
    @State private var source = ""
    @State private var fasting = true
    @State private var trained = false
    @State private var weight = ""
    @State private var height = ""
    @State private var waist = ""
    @State private var systolic = ""
    @State private var diastolic = ""
    @State private var pulse = ""
    @State private var note = ""
    @State private var values: [String: String] = [:]
    @State private var loaded = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Card {
                    VStack(alignment: .leading, spacing: 12) {
                        DatePicker("Fecha", selection: $date, in: ...Date(), displayedComponents: .date)
                            .font(.body(15))
                        Divider().overlay(Color.hairline)
                        TextField("Origen (médico de cabecera, endocrino…)", text: $source)
                            .font(.body(15))
                        Divider().overlay(Color.hairline)
                        Toggle("En ayunas", isOn: $fasting).font(.body(15))
                        Divider().overlay(Color.hairline)
                        Toggle("Entrené en las 72 h previas", isOn: $trained).font(.body(15))
                        Text("Fuerza o HIIT los días antes suben GOT, GPT y CK. Queda anotado para leerlas bien.")
                            .font(.body(11)).foregroundStyle(Color.mutedForeground)
                    }
                }

                SectionHeader("Del mismo día (opcional)")
                Card {
                    VStack(alignment: .leading, spacing: 12) {
                        field("Peso", text: $weight, unit: "kg")
                        Divider().overlay(Color.hairline)
                        field("Talla", text: $height, unit: "cm")
                        Divider().overlay(Color.hairline)
                        field("Cintura", text: $waist, unit: "cm")
                        Divider().overlay(Color.hairline)
                        field("Tensión sistólica", text: $systolic, unit: "mmHg", integer: true)
                        Divider().overlay(Color.hairline)
                        field("Tensión diastólica", text: $diastolic, unit: "mmHg", integer: true)
                        Divider().overlay(Color.hairline)
                        field("Pulso", text: $pulse, unit: "lpm", integer: true)
                        Text("Sin cintura aquí, se usa tu medición de Salud más cercana (±21 días).")
                            .font(.body(11)).foregroundStyle(Color.mutedForeground)
                    }
                }

                ForEach(LabCategory.allCases) { category in
                    let markers = LabCatalog.all.filter { $0.category == category }
                    SectionHeader(category.label)
                    Card {
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(Array(markers.enumerated()), id: \.element.id) { index, marker in
                                if index > 0 { Divider().overlay(Color.hairline) }
                                valueField(marker)
                            }
                        }
                    }
                }

                SectionHeader("Notas")
                Card {
                    TextField("Contexto: qué pidió el médico, síntomas, cambios recientes…", text: $note, axis: .vertical)
                        .lineLimit(3...10)
                        .font(.body(14))
                }
            }
            .frame(maxWidth: Metrics.contentMaxWidth)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Metrics.hPadding)
            .padding(.vertical, 16)
        }
        .background(Color.appBackground)
        .scrollDismissesKeyboard(.interactively)
        .keyboardDoneToolbar()
        .navigationTitle(panel == nil ? "Nueva analítica" : "Editar analítica")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancelar") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Guardar", action: save)
                    .fontWeight(.semibold)
                    .disabled(parsedResults().isEmpty)
            }
        }
        .onAppear(perform: load)
    }

    // MARK: - Campos

    private func field(_ label: String, text: Binding<String>, unit: String, integer: Bool = false) -> some View {
        HStack {
            Text(label).font(.body(14)).foregroundStyle(Color.appForeground)
            Spacer()
            TextField(Fmt.dash, text: text)
                .keyboardType(integer ? .numberPad : .decimalPad)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(width: 80)
                .padding(.horizontal, 8).padding(.vertical, 6)
                .background(Color.muted, in: .rect(cornerRadius: 10))
            Text(unit).font(.body(12)).foregroundStyle(Color.mutedForeground)
                .frame(width: 44, alignment: .leading)
        }
    }

    private func valueField(_ marker: LabMarker) -> some View {
        let binding = Binding(get: { values[marker.id] ?? "" }, set: { values[marker.id] = $0 })
        let range = marker.rangeText(for: panel?.result(marker.id))
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(marker.name).font(.body(14)).foregroundStyle(Color.appForeground)
                    .fixedSize(horizontal: false, vertical: true)
                if !range.isEmpty {
                    Text(range).font(.body(11)).foregroundStyle(Color.mutedForeground)
                }
            }
            Spacer(minLength: 8)
            TextField(Fmt.dash, text: binding)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(width: 80)
                .padding(.horizontal, 8).padding(.vertical, 6)
                .background(Color.muted, in: .rect(cornerRadius: 10))
            Text(marker.unit).font(.body(11)).foregroundStyle(Color.mutedForeground)
                .frame(width: 44, alignment: .leading)
                .minimumScaleFactor(0.8)
        }
    }

    // MARK: - Carga y guardado

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let panel else { return }
        date = panel.date
        source = panel.source
        fasting = panel.fasting
        trained = panel.trainedWithin72h
        weight = panel.weightKg.map { Self.text($0) } ?? ""
        height = panel.heightCm.map { Self.text($0) } ?? ""
        waist = panel.waistCm.map { Self.text($0) } ?? ""
        systolic = panel.systolic.map(String.init) ?? ""
        diastolic = panel.diastolic.map(String.init) ?? ""
        pulse = panel.restingHR.map(String.init) ?? ""
        note = panel.note ?? ""
        for result in panel.results {
            values[result.markerID] = Self.text(result.value)
        }
    }

    /// Valores escritos, en orden de catálogo. Conserva el rango del informe de
    /// los que ya existían y los marcadores que ya no están en el catálogo.
    private func parsedResults() -> [LabResult] {
        let previous = Dictionary((panel?.results ?? []).map { ($0.markerID, $0) },
                                  uniquingKeysWith: { first, _ in first })
        var results: [LabResult] = LabCatalog.all.compactMap { marker in
            guard let value = Self.number(values[marker.id]) else { return nil }
            var result = previous[marker.id] ?? LabResult(markerID: marker.id, value: value)
            result.value = value
            return result
        }
        results += (panel?.results ?? []).filter { LabCatalog.marker($0.markerID) == nil }
        return results
    }

    private func save() {
        let results = parsedResults()
        guard !results.isEmpty else { return }
        let target = panel ?? LabPanel()
        if panel == nil { context.insert(target) }
        target.date = date
        target.source = source.trimmingCharacters(in: .whitespacesAndNewlines)
        target.fasting = fasting
        target.trainedWithin72h = trained
        target.weightKg = Self.number(weight)
        target.heightCm = Self.number(height)
        target.waistCm = Self.number(waist)
        target.systolic = Self.number(systolic).map { Int($0.rounded()) }
        target.diastolic = Self.number(diastolic).map { Int($0.rounded()) }
        target.restingHR = Self.number(pulse).map { Int($0.rounded()) }
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        target.note = trimmedNote.isEmpty ? nil : trimmedNote
        target.results = results
        try? context.save()
        dismiss()
    }

    private static func number(_ text: String?) -> Double? {
        guard let text else { return nil }
        let clean = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard !clean.isEmpty, let value = Double(clean), value.isFinite, value >= 0 else { return nil }
        return value
    }

    private static func text(_ value: Double) -> String {
        LabFormat.number(value, places: 3)
    }
}
