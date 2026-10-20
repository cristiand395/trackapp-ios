//
//  LabsView.swift
//  TrackApp-IOS
//
//  Ajustes › Analíticas: la última analítica con sus índices, qué pedir en la
//  próxima y la evolución de los índices junto a la cintura.
//

import SwiftUI
import SwiftData

struct LabsView: View {
    @Environment(HealthMetricsStore.self) private var health
    @Query(sort: [SortDescriptor(\LabPanel.date, order: .reverse)]) private var panels: [LabPanel]
    @Query private var profiles: [UserProfile]
    @State private var creating = false

    private var profileHeightCm: Double? { profiles.first?.heightCm }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Metrics.sectionSpacing) {
                Text("Los valores de tus informes y los índices que más dicen de tu perfil: insulina, grasa visceral e hígado. Orienta; el diagnóstico es de tu médico.")
                    .font(.body(13))
                    .foregroundStyle(Color.mutedForeground)
                if let latest = panels.first {
                    latestSection(latest)
                    planSection
                    evolutionSection
                    if panels.count > 1 { historySection }
                } else {
                    DashedEmptyBox(action: { creating = true }) {
                        VStack(spacing: 6) {
                            Image(systemName: "testtube.2").font(.body(22)).foregroundStyle(Color.brand)
                            Text("Añadir tu primera analítica").font(.body(14, weight: .medium))
                                .foregroundStyle(Color.appForeground)
                        }
                    }
                }
            }
            .frame(maxWidth: Metrics.contentMaxWidth)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Metrics.hPadding)
            .padding(.vertical, 16)
        }
        .screenBackground()
        .navigationTitle("Analíticas")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { creating = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Añadir analítica")
            }
        }
        .sheet(isPresented: $creating) {
            NavigationStack { LabPanelEditor(panel: nil) }
        }
    }

    private func bodyContext(of panel: LabPanel) -> LabBody {
        panel.body(profileHeightCm: profileHeightCm, waistSamples: health.waistSamples, weighIns: health.weighInHistory)
    }

    // MARK: - Última analítica

    private func latestSection(_ panel: LabPanel) -> some View {
        let context = bodyContext(of: panel)
        let indices = panel.indices(context)
        let missing = LabIndices.missingInputs(results: panel.results, waistCm: context.waistCm, bmi: context.bmi)
        let flagged = panel.flagged
        return VStack(alignment: .leading, spacing: 8) {
            SectionHeader("Última analítica")
            NavigationLink { LabPanelDetailView(panel: panel) } label: {
                Card {
                    VStack(alignment: .leading, spacing: 12) {
                        LabPanelHeader(panel: panel)
                        if flagged.isEmpty {
                            Text("Todos los valores en rango.")
                                .font(.body(13, weight: .medium)).foregroundStyle(Color.protein)
                        } else {
                            VStack(alignment: .leading, spacing: 8) {
                                ForEach(flagged, id: \.marker.id) { item in
                                    HStack(spacing: 8) {
                                        Text(item.marker.shortName).font(.body(14)).foregroundStyle(Color.appForeground)
                                        Spacer()
                                        Text("\(item.marker.valueText(item.result.value)) \(item.marker.unit)")
                                            .font(.body(14, weight: .medium)).monospacedDigit()
                                            .foregroundStyle(Color.appForeground)
                                        LabFlagPill(flag: item.flag)
                                    }
                                }
                            }
                        }
                        if !indices.isEmpty {
                            Divider().overlay(Color.hairline)
                            ForEach(indices) { LabIndexRow(index: $0) }
                        }
                        ForEach(missing, id: \.self) { line in
                            Text(line).font(.body(11)).foregroundStyle(Color.mutedForeground)
                        }
                        HStack {
                            Text("Ver los \(panel.results.count) valores")
                                .font(.body(13, weight: .semibold)).foregroundStyle(Color.brandText)
                            Spacer()
                            Image(systemName: "chevron.right").font(.body(12, weight: .semibold))
                                .foregroundStyle(Color.mutedForeground)
                        }
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Próxima analítica

    private var planSection: some View {
        let plan = panels.nextDrawPlan()
        let groups: [(title: String, items: [LabPlanItem])] = [
            (LabOrderer.gp.label, plan.filter { $0.orderer == .gp && $0.kind != .optional }),
            (LabOrderer.endocrinologist.label, plan.filter { $0.orderer == .endocrinologist && $0.kind != .optional }),
            ("Opcional", plan.filter { $0.kind == .optional }),
        ].filter { !$0.items.isEmpty }
        let tips = LabPlan.prepTips(for: plan)
        return VStack(alignment: .leading, spacing: 8) {
            SectionHeader("Para la próxima analítica")
            Card {
                VStack(alignment: .leading, spacing: 16) {
                    if groups.isEmpty {
                        Text("Nada pendiente: lo recomendable está medido y en rango.")
                            .font(.body(13)).foregroundStyle(Color.mutedForeground)
                    }
                    ForEach(groups, id: \.title) { group in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(group.title.uppercased())
                                .font(.body(11, weight: .semibold)).tracking(1)
                                .foregroundStyle(Color.mutedForeground)
                            ForEach(group.items) { item in planRow(item) }
                        }
                    }
                    if !tips.isEmpty {
                        Divider().overlay(Color.hairline)
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(tips, id: \.self) { tip in
                                Label(tip, systemImage: "info.circle")
                                    .font(.body(12)).foregroundStyle(Color.mutedForeground)
                            }
                        }
                    }
                }
            }
        }
    }

    private func planRow(_ item: LabPlanItem) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(item.marker.name).font(.body(14, weight: .semibold)).foregroundStyle(Color.appForeground)
                if item.kind == .repeatFlagged {
                    Pill(text: "repetir", color: .carbs, font: .body(10, weight: .semibold))
                }
            }
            Text(item.reason).font(.body(12)).foregroundStyle(Color.mutedForeground)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Evolución

    private var evolutionSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader("Evolución")
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 10) {
                        GridRow {
                            ForEach(["Fecha", "TyG", "TG/HDL", "VAI", "Cintura"], id: \.self) { title in
                                Text(title).font(.body(11, weight: .semibold)).foregroundStyle(Color.mutedForeground)
                            }
                        }
                        Divider().overlay(Color.hairline).gridCellUnsizedAxes(.horizontal)
                        ForEach(panels) { panel in evolutionRow(panel) }
                    }
                    Text(panels.count == 1
                         ? "Con la próxima analítica verás si estos índices bajan junto a tu cintura."
                         : "La cintura es la del informe o la medición de Salud más cercana (±21 días).")
                        .font(.body(11)).foregroundStyle(Color.mutedForeground)
                }
            }
        }
    }

    private func evolutionRow(_ panel: LabPanel) -> some View {
        let context = bodyContext(of: panel)
        let indices = Dictionary(uniqueKeysWithValues: panel.indices(context).map { ($0.kind, $0) })
        return GridRow {
            Text(LabPanelHeader.shortDate(panel.date)).font(.body(13)).foregroundStyle(Color.appForeground)
            ForEach([LabIndexKind.tyg, .tgHdl, .vai], id: \.self) { kind in
                Text(indices[kind]?.valueText ?? Fmt.dash)
                    .font(.body(13, weight: .medium)).monospacedDigit()
                    .foregroundStyle(indices[kind]?.zone.color ?? Color.mutedForeground)
            }
            Text(context.waistCm.map { "\(Fmt.decimal($0, places: 1)) cm" } ?? Fmt.dash)
                .font(.body(13)).monospacedDigit().foregroundStyle(Color.appForeground)
        }
    }

    // MARK: - Historial

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader("Historial")
            Card(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(Array(panels.enumerated()), id: \.element.id) { index, panel in
                        if index > 0 { Divider().overlay(Color.hairline).padding(.leading, 16) }
                        NavigationLink { LabPanelDetailView(panel: panel) } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(LabPanelHeader.longDate(panel.date)).font(.body(14))
                                        .foregroundStyle(Color.appForeground)
                                    Text(panel.source.isEmpty ? "Sin origen" : panel.source)
                                        .font(.body(11)).foregroundStyle(Color.mutedForeground)
                                }
                                Spacer()
                                let count = panel.flagged.count
                                Text(count == 0 ? "en rango" : "\(count) a vigilar")
                                    .font(.body(12)).foregroundStyle(count == 0 ? Color.protein : Color.carbs)
                                Image(systemName: "chevron.right").font(.body(12, weight: .semibold))
                                    .foregroundStyle(Color.mutedForeground)
                            }
                            .padding(16)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

// MARK: - Piezas compartidas

/// Fecha, origen y condiciones de la extracción.
struct LabPanelHeader: View {
    let panel: LabPanel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(Self.longDate(panel.date)).font(.body(16, weight: .semibold)).foregroundStyle(Color.appForeground)
            if !panel.source.isEmpty {
                Text(panel.source).font(.body(12)).foregroundStyle(Color.mutedForeground)
            }
            HStack(spacing: 6) {
                Pill(text: panel.fasting ? "en ayunas" : "sin ayuno",
                     color: panel.fasting ? .protein : .carbs, font: .body(11, weight: .semibold))
                if panel.trainedWithin72h {
                    Pill(text: "entrenó en las 72 h previas", color: .carbs, font: .body(11, weight: .semibold))
                }
            }
        }
    }

    static func longDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Fmt.locale
        f.dateFormat = "d 'de' MMMM 'de' yyyy"
        return f.string(from: date)
    }

    static func shortDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Fmt.locale
        f.dateFormat = "d MMM yy"
        return f.string(from: date)
    }
}

struct LabIndexRow: View {
    let index: LabIndexValue

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(index.kind.name).font(.body(14)).foregroundStyle(Color.appForeground)
                Spacer()
                Text(index.valueText).font(.body(15, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(index.zone.color)
            }
            Text(caption).font(.body(11)).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var caption: AttributedString {
        var reading = AttributedString(index.reading.capitalizedFirst + ". ")
        reading.foregroundColor = index.zone.color
        var rest = AttributedString(index.kind.explanation)
        rest.foregroundColor = Color.mutedForeground
        return reading + rest
    }
}

struct LabFlagPill: View {
    let flag: LabFlag

    var body: some View {
        Pill(text: flag.label, color: flag.color, font: .body(11, weight: .semibold))
    }
}

extension LabZone {
    var color: Color {
        switch self {
        case .healthy: .protein
        case .caution: .carbs
        case .high: .destructive
        }
    }
}

extension LabFlag {
    var color: Color {
        switch self {
        case .normal: .protein
        case .aboveTarget: .carbs
        case .low, .high: .destructive
        }
    }
}
