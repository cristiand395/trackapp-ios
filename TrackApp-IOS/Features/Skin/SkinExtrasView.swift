//
//  SkinExtrasView.swift
//  TrackApp-IOS
//
//  Lo que no es marcar la rutina del día: historial de los últimos días y las
//  mejoras sugeridas. Se abre desde el menú de la pestaña Piel.
//

import SwiftUI
import SwiftData

struct SkinExtrasView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \SkinDayLog.date, order: .reverse) private var logs: [SkinDayLog]
    @Query(sort: \SkinTip.order) private var tips: [SkinTip]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Metrics.sectionSpacing) {
                if !logs.isEmpty {
                    SectionHeader("Historial")
                    historyCard
                }
                improvementsSection
            }
            .frame(maxWidth: Metrics.contentMaxWidth)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, Metrics.hPadding)
            .padding(.vertical, 20)
        }
        .screenBackground()
        .navigationTitle("Historial y mejoras")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Mejoras sugeridas (de la investigación)

    private var visibleTips: [SkinTip] {
        tips.filter { $0.status != .dismissed }
            .sorted { a, b in
                // Pendientes/en curso arriba; aplicadas al final.
                let ra = a.status == .done ? 1 : 0
                let rb = b.status == .done ? 1 : 0
                return ra == rb ? a.order < b.order : ra < rb
            }
    }

    @ViewBuilder
    private var improvementsSection: some View {
        if !visibleTips.isEmpty {
            SectionHeader("Mejoras sugeridas")
            Text("Añadidos con evidencia para recuperar tu tono base. SUMAN a la rutina de tu dermatólogo, no la sustituyen. Los marcados ⚕️ conviene confirmarlos con él antes.")
                .font(.body(12)).foregroundStyle(Color.mutedForeground)
            ForEach(visibleTips) { tip in
                tipCard(tip)
            }
        }
    }

    private func tipCard(_ tip: SkinTip) -> some View {
        let done = tip.status == .done
        return Card {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: tip.icon)
                        .font(.body(16)).foregroundStyle(done ? Color.protein : Color.brand)
                    Text(tip.title)
                        .font(.body(14, weight: .semibold))
                        .foregroundStyle(done ? Color.mutedForeground : Color.appForeground)
                        .strikethrough(done)
                    Spacer(minLength: 6)
                    Text(tip.impact.uppercased())
                        .font(.body(9, weight: .bold)).tracking(0.4)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color.brand.opacity(0.15), in: .capsule)
                        .foregroundStyle(Color.brandText)
                }
                if tip.needsDerma {
                    Label("Confírmalo con tu dermatólogo", systemImage: "cross.case.fill")
                        .font(.body(11, weight: .medium)).foregroundStyle(Color.carbs)
                }
                Text(tip.why).font(.body(12)).foregroundStyle(Color.mutedForeground)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("CÓMO APLICARLO").font(.body(10, weight: .semibold)).tracking(0.6).foregroundStyle(Color.mutedForeground)
                    Text(tip.howTo).font(.body(12)).foregroundStyle(Color.appForeground)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.muted.opacity(0.4), in: .rect(cornerRadius: 10))

                Menu {
                    ForEach(SkinTipStatus.allCases) { s in
                        Button(s.label) { tip.status = s; persist() }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: statusIcon(tip.status))
                        Text("Estado: \(tip.status.label)")
                        Image(systemName: "chevron.down").font(.body(10))
                    }
                    .font(.body(12, weight: .medium))
                    .foregroundStyle(statusColor(tip.status))
                }
            }
        }
    }

    private func statusIcon(_ s: SkinTipStatus) -> String {
        switch s {
        case .pending: "circle"
        case .doing: "arrow.triangle.2.circlepath"
        case .askDerma: "cross.case"
        case .done: "checkmark.circle.fill"
        case .dismissed: "xmark.circle"
        }
    }
    private func statusColor(_ s: SkinTipStatus) -> Color {
        switch s {
        case .done: .protein
        case .doing, .askDerma: .brandText
        default: .mutedForeground
        }
    }

    // MARK: - Historial

    private var historyCard: some View {
        Card(padding: 0) {
            VStack(spacing: 0) {
                ForEach(Array(logs.prefix(14).enumerated()), id: \.element.id) { index, log in
                    if index > 0 { Divider().overlay(Color.hairline).padding(.leading, 16) }
                    HStack(spacing: 10) {
                        Text(Fmt.shortDate(log.date)).font(.body(13)).foregroundStyle(Color.appForeground)
                            .frame(width: 76, alignment: .leading)
                        HStack(spacing: 6) {
                            if log.amDone { badge("AM") }
                            if log.pmDone { badge("PM") }
                            if log.sunscreenApplied { Image(systemName: "sun.max.fill").font(.body(11)).foregroundStyle(Color.carbs) }
                        }
                        Spacer()
                        if !log.applied.isEmpty {
                            Text("\(log.applied.count) productos").font(.body(12)).foregroundStyle(Color.mutedForeground)
                        }
                    }
                    .padding(14)
                }
            }
        }
    }

    private func badge(_ text: String) -> some View {
        Text(text).font(.body(9, weight: .bold))
            .padding(.horizontal, 5).padding(.vertical, 2)
            .background(Color.protein.opacity(0.2), in: .capsule)
            .foregroundStyle(Color.protein)
    }

    private func persist() { try? context.save() }
}
