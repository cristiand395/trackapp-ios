//
//  LabPanelDetailView.swift
//  TrackApp-IOS
//
//  Una analítica completa: datos del día, notas, índices y todos los valores
//  por categoría. Tocar un valor abre su evolución entre analíticas.
//

import SwiftUI
import SwiftData
import Charts

struct LabPanelDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(HealthMetricsStore.self) private var health
    @Query private var profiles: [UserProfile]
    @Query(sort: [SortDescriptor(\LabPanel.date)]) private var allPanels: [LabPanel]

    let panel: LabPanel

    @State private var editing = false
    @State private var confirmDelete = false
    @State private var deleting = false
    @State private var historyMarker: LabMarker?

    var body: some View {
        ScrollView {
            if !deleting { content }
        }
        .screenBackground()
        .navigationTitle("Analítica")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Editar") { editing = true }
            }
        }
        .sheet(isPresented: $editing) {
            NavigationStack { LabPanelEditor(panel: panel) }
        }
        .sheet(item: $historyMarker) { marker in
            NavigationStack { LabMarkerHistoryView(marker: marker, panels: allPanels) }
        }
        .confirmationDialog("¿Borrar esta analítica?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Borrar", role: .destructive) {
                // Se borra al salir de la pantalla: así no se pinta un modelo ya borrado.
                deleting = true
                dismiss()
            }
        } message: {
            Text("Se borran todos sus valores. No se puede deshacer.")
        }
        .onDisappear {
            guard deleting else { return }
            context.delete(panel)
            try? context.save()
        }
    }

    private var content: some View {
        let body = panel.body(profileHeightCm: profiles.first?.heightCm,
                              waistSamples: health.waistSamples, weighIns: health.weighInHistory)
        let indices = panel.indices(body)
        let missing = LabIndices.missingInputs(results: panel.results, waistCm: body.waistCm, bmi: body.bmi)
        return VStack(alignment: .leading, spacing: Metrics.sectionSpacing) {
            Card {
                VStack(alignment: .leading, spacing: 12) {
                    LabPanelHeader(panel: panel)
                    dayData(body)
                }
            }
            if let note = panel.note, !note.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader("Notas")
                    Card {
                        Text(note).font(.body(13)).foregroundStyle(Color.appForeground)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if !indices.isEmpty || !missing.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader("Índices")
                    Card {
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(indices) { LabIndexRow(index: $0) }
                            ForEach(missing, id: \.self) { line in
                                Text(line).font(.body(11)).foregroundStyle(Color.mutedForeground)
                            }
                        }
                    }
                }
            }
            ForEach(LabCategory.allCases) { category in
                let rows = panel.results
                    .compactMap { r in LabCatalog.marker(r.markerID).map { (marker: $0, result: r) } }
                    .filter { $0.marker.category == category }
                    .sorted { LabCatalog.position($0.marker.id) < LabCatalog.position($1.marker.id) }
                if !rows.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionHeader(category.label)
                        Card(padding: 0) {
                            VStack(spacing: 0) {
                                ForEach(Array(rows.enumerated()), id: \.element.marker.id) { index, row in
                                    if index > 0 { Divider().overlay(Color.hairline).padding(.leading, 16) }
                                    Button { historyMarker = row.marker } label: {
                                        LabValueRow(marker: row.marker, result: row.result)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }
            Button(role: .destructive) { confirmDelete = true } label: {
                Text("Borrar analítica").frame(maxWidth: .infinity)
            }
            .buttonStyle(SecondaryButtonStyle())
            .foregroundStyle(Color.destructive)
        }
        .frame(maxWidth: Metrics.contentMaxWidth)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, Metrics.hPadding)
        .padding(.vertical, 16)
    }

    /// Peso, talla, tensión, pulso y cintura de ese día, si los hay.
    @ViewBuilder
    private func dayData(_ body: LabBody) -> some View {
        let somatometry: [String] = [
            panel.weightKg.map { "Peso \(Fmt.decimal($0, places: $0.rounded() == $0 ? 0 : 1)) kg" },
            panel.heightCm.map { "Talla \(Fmt.decimal($0, places: 0)) cm" },
            body.bmi.map { "IMC \(Fmt.decimal($0, places: 1))" },
        ].compactMap { $0 }
        let vitals: [String] = [
            panel.systolic.flatMap { s in panel.diastolic.map { "Tensión \(s)/\($0)" } },
            panel.restingHR.map { "Pulso \($0) lpm" },
        ].compactMap { $0 }
        let waist: String = {
            guard let cm = body.waistCm else { return "Cintura: sin medida a ±21 días" }
            let source = body.waistDate.map { " (Salud, \(Fmt.shortDate($0)))" } ?? ""
            return "Cintura \(Fmt.decimal(cm, places: 1)) cm\(source)"
        }()
        VStack(alignment: .leading, spacing: 4) {
            if !somatometry.isEmpty { dataLine(somatometry.joined(separator: " · ")) }
            if !vitals.isEmpty { dataLine(vitals.joined(separator: " · ")) }
            dataLine(waist)
        }
    }

    private func dataLine(_ text: String) -> some View {
        Text(text).font(.body(13)).monospacedDigit().foregroundStyle(Color.appForeground)
    }
}

/// Fila de un valor: nombre, rango, valor y lectura.
struct LabValueRow: View {
    let marker: LabMarker
    let result: LabResult

    var body: some View {
        let flag = marker.flag(for: result)
        let range = marker.rangeText(for: result)
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(marker.name).font(.body(14)).foregroundStyle(Color.appForeground)
                if !range.isEmpty {
                    Text("Referencia \(range) \(marker.unit)").font(.body(11)).foregroundStyle(Color.mutedForeground)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                Text("\(marker.valueText(result.value)) \(marker.unit)")
                    .font(.body(14, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(flag == .normal ? Color.appForeground : flag.color)
                if flag != .normal { LabFlagPill(flag: flag) }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}

/// Un marcador a lo largo de las analíticas.
struct LabMarkerHistoryView: View {
    @Environment(\.dismiss) private var dismiss
    let marker: LabMarker
    /// Analíticas en orden ascendente.
    let panels: [LabPanel]

    private var points: [(date: Date, result: LabResult)] {
        panels.compactMap { p in p.result(marker.id).map { (date: p.date, result: $0) } }
    }

    /// Línea de referencia: el objetivo si hay; si no, el límite del rango más
    /// cercano al último valor (el mínimo solo si un valor bajo importa).
    private var limit: Double? {
        if let target = marker.targetHigh { return target }
        let last = points.last?.result
        let (low, high) = marker.range(for: last)
        guard marker.lowMatters, let low, low > 0, let value = last?.value else { return high }
        guard let high else { return low }
        return value - low < high - value ? low : high
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(marker.note).font(.body(13)).foregroundStyle(Color.appForeground)
                    if let target = marker.targetNote {
                        Text("Objetivo: \(target)").font(.body(12)).foregroundStyle(Color.mutedForeground)
                    }
                    let range = marker.rangeText(for: points.last?.result)
                    if !range.isEmpty {
                        Text("Referencia: \(range) \(marker.unit)").font(.body(12)).foregroundStyle(Color.mutedForeground)
                    }
                }
                if points.count >= 2 {
                    Card {
                        Chart {
                            ForEach(Array(points.enumerated()), id: \.offset) { _, point in
                                LineMark(x: .value("Fecha", point.date), y: .value(marker.shortName, point.result.value))
                                    .foregroundStyle(Color.brand)
                                PointMark(x: .value("Fecha", point.date), y: .value(marker.shortName, point.result.value))
                                    .foregroundStyle(marker.flag(for: point.result).color)
                            }
                            if let limit {
                                RuleMark(y: .value("Límite", limit))
                                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                                    .foregroundStyle(Color.mutedForeground)
                            }
                        }
                        .frame(height: 160)
                    }
                }
                Card(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(points.reversed().enumerated()), id: \.offset) { index, point in
                            if index > 0 { Divider().overlay(Color.hairline).padding(.leading, 16) }
                            HStack {
                                Text(LabPanelHeader.longDate(point.date)).font(.body(14)).foregroundStyle(Color.appForeground)
                                Spacer()
                                let flag = marker.flag(for: point.result)
                                Text("\(marker.valueText(point.result.value)) \(marker.unit)")
                                    .font(.body(14, weight: .semibold)).monospacedDigit()
                                    .foregroundStyle(flag == .normal ? Color.appForeground : flag.color)
                                if flag != .normal { LabFlagPill(flag: flag) }
                            }
                            .padding(16)
                        }
                    }
                }
                if points.count < 2 {
                    Text("Con otra analítica verás aquí cómo cambia.")
                        .font(.body(12)).foregroundStyle(Color.mutedForeground)
                }
            }
            .frame(maxWidth: Metrics.contentMaxWidth)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Metrics.hPadding)
            .padding(.vertical, 16)
        }
        .background(Color.appBackground)
        .navigationTitle(marker.shortName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Listo") { dismiss() }
            }
        }
    }
}
