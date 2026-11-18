//
//  SkinView.swift
//  TrackApp-IOS
//
//  Pestaña "Piel" (fase 1): registro diario del estado + adherencia a la rutina +
//  protector solar, y la rutina del dermatólogo como checklist AM/PM. Acompaña el
//  tratamiento médico; no lo sustituye.
//

import SwiftUI
import SwiftData

struct SkinView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \SkinDayLog.date, order: .reverse) private var logs: [SkinDayLog]
    @Query(sort: \SkinRoutineStep.order) private var steps: [SkinRoutineStep]
    @Query(sort: \SkinTip.order) private var tips: [SkinTip]

    @State private var today: SkinDayLog?

    // El protector tiene su tarjeta propia; el exfoliante semanal se marca por la noche.
    private var amSteps: [SkinRoutineStep] {
        steps.filter { $0.zone == .face && $0.time == .am && $0.enabled && !$0.stepName.hasPrefix("Protector") }
    }
    private var pmSteps: [SkinRoutineStep] {
        steps.filter { $0.zone == .face && $0.time != .am && $0.enabled }
            .sorted { ($0.time == .weekly ? 1 : 0, $0.order) < ($1.time == .weekly ? 1 : 0, $1.order) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Metrics.sectionSpacing) {
                header
                expectationBanner

                SectionHeader("Estado (1-2×/semana)") {
                    if hasStateToday {
                        Button { clearState() } label: {
                            Label("Reiniciar", systemImage: "arrow.uturn.backward")
                                .font(.body(13, weight: .medium)).foregroundStyle(Color.brandText)
                        }
                        .buttonStyle(.plain)
                    }
                }
                if let log = today {
                    dailyCard(log)
                }

                SectionHeader("Rutina de hoy")
                if let log = today {
                    routineCard(log)
                    sunscreenCard(log)
                }

                improvementsSection

                if logs.count > 1 {
                    SectionHeader("Historial")
                    historyCard
                }

                NavigationLink { SkinRoutineEditor() } label: {
                    Card {
                        HStack(spacing: 12) {
                            Image(systemName: "list.bullet.rectangle")
                                .font(.body(18)).foregroundStyle(Color.brand)
                                .frame(width: 40, height: 40)
                                .background(Color.brand.opacity(0.12), in: .rect(cornerRadius: 12))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Mi rutina").font(.body(15, weight: .semibold)).foregroundStyle(Color.appForeground)
                                Text("Editar pasos AM/PM y productos").font(.body(12)).foregroundStyle(Color.mutedForeground)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(Color.mutedForeground)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: Metrics.contentMaxWidth)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, Metrics.hPadding)
            .padding(.vertical, 20)
        }
        .screenBackground()
        .scrollDismissesKeyboard(.interactively)
        .onAppear(perform: setup)
    }

    // MARK: - Header + banner

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("PIEL").font(.body(12, weight: .medium)).tracking(1.2).foregroundStyle(Color.mutedForeground)
            Text("Recuperar tu tono").font(.display(30)).foregroundStyle(Color.appForeground)
        }
    }

    private var expectationBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "clock.badge.checkmark").foregroundStyle(Color.brandText)
            Text("Esto se mide en meses, no en semanas. Constancia + protección solar = progreso real.")
                .font(.body(12)).foregroundStyle(Color.mutedForeground)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.brand.opacity(0.08), in: .rect(cornerRadius: 14))
    }

    // MARK: - Registro diario

    private func dailyCard(_ log: SkinDayLog) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                ratingRow("Tono", value: intBinding(\.tone), lowLabel: "claro", highLabel: "oscuro")
                Divider().overlay(Color.hairline)
                ratingRow("Sebo / brillo", value: intBinding(\.oiliness), lowLabel: "equilibrada", highLabel: "muy grasa")
                Divider().overlay(Color.hairline)
                ratingRow("Irritación", value: intBinding(\.irritation), lowLabel: "nada", highLabel: "alta", warnHigh: true)
                Divider().overlay(Color.hairline)
                HStack {
                    Text("Acné activo hoy").font(.body(14)).foregroundStyle(Color.appForeground)
                    Spacer()
                    Stepper(value: intStepperBinding(\.activeLesions), in: 0...50) {
                        Text("\(log.activeLesions ?? 0)").font(.body(15, weight: .medium)).monospacedDigit()
                            .foregroundStyle(Color.appForeground)
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                if (log.irritation ?? 0) >= 4 {
                    Text("⚠️ Irritación alta: la irritación genera más manchas. Baja el exfoliante y no encadenes activos.")
                        .font(.body(11)).foregroundStyle(Color.destructive)
                }
            }
        }
    }

    private func ratingRow(_ label: String, value: Binding<Int>, lowLabel: String, highLabel: String, warnHigh: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.body(14)).foregroundStyle(Color.appForeground)
            HStack(spacing: 8) {
                Text(lowLabel).font(.body(10)).foregroundStyle(Color.mutedForeground)
                ForEach(1...5, id: \.self) { i in
                    // Tocar el punto ya seleccionado lo deselecciona (0 = sin marcar).
                    Button { value.wrappedValue = (value.wrappedValue == i) ? 0 : i } label: {
                        Circle()
                            .fill(dotColor(i, selected: value.wrappedValue, warnHigh: warnHigh))
                            .frame(width: 22, height: 22)
                            .overlay(Circle().strokeBorder(Color.hairline))
                    }
                    .buttonStyle(.plain)
                }
                Text(highLabel).font(.body(10)).foregroundStyle(Color.mutedForeground)
            }
        }
    }

    private func dotColor(_ i: Int, selected: Int, warnHigh: Bool) -> Color {
        guard i <= selected, selected > 0 else { return Color.muted }
        if warnHigh { return selected >= 4 ? Color.destructive : Color.carbs }
        return Color.brand
    }

    // MARK: - Rutina (checklist)

    private func routineCard(_ log: SkinDayLog) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                routineChecklist(time: .am, steps: amSteps, log: log)
                Divider().overlay(Color.hairline)
                routineChecklist(time: .pm, steps: pmSteps, log: log)
            }
        }
    }

    /// Un toque por producto: guarda qué marca exacta se puso y si fue mañana o noche.
    private func routineChecklist(time: RoutineTime, steps: [SkinRoutineStep], log: SkinDayLog) -> some View {
        let applied = log.applied
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: time.icon).foregroundStyle(Color.brand)
                Text("Rutina \(time.label.lowercased())").font(.body(14, weight: .medium)).foregroundStyle(Color.appForeground)
            }
            ForEach(steps) { step in
                let entry = SkinApplication(time: time.rawValue, step: step.stepName, product: step.product)
                let done = applied.contains(entry)
                Button { toggle(entry) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: done ? "checkmark.circle.fill" : "circle")
                            .font(.body(18)).foregroundStyle(done ? Color.protein : Color.mutedForeground)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(step.stepName).font(.body(13, weight: .medium)).foregroundStyle(Color.appForeground)
                            Text(step.product).font(.body(11)).foregroundStyle(Color.mutedForeground)
                        }
                        Spacer(minLength: 6)
                        if step.cadence != .daily {
                            Text(step.cadence.label).font(.body(10))
                                .padding(.horizontal, 5).padding(.vertical, 1)
                                .background(Color.muted, in: .capsule)
                                .foregroundStyle(Color.mutedForeground)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(done ? .isSelected : [])
            }
        }
    }

    private func toggle(_ entry: SkinApplication) {
        guard let log = today else { return }
        var list = log.applied
        if let i = list.firstIndex(of: entry) { list.remove(at: i) } else { list.append(entry) }
        log.applied = list
        log.amDone = list.contains { $0.time == RoutineTime.am.rawValue }
        log.pmDone = list.contains { $0.time == RoutineTime.pm.rawValue }
        persist()
    }

    // MARK: - Protector solar

    private func sunscreenCard(_ log: SkinDayLog) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                Toggle(isOn: binding(\.sunscreenApplied, false)) {
                    HStack(spacing: 6) {
                        Image(systemName: "sun.max.trianglebadge.exclamationmark.fill").foregroundStyle(Color.carbs)
                        Text("Protector solar puesto").font(.body(14, weight: .medium)).foregroundStyle(Color.appForeground)
                    }
                }
                .tint(Color.brand)
                if log.sunscreenApplied {
                    HStack {
                        Text("Reaplicaciones").font(.body(13)).foregroundStyle(Color.mutedForeground)
                        Spacer()
                        Stepper(value: binding(\.sunscreenReapplied, 0), in: 0...10) {
                            Text("\(log.sunscreenReapplied)").font(.body(15, weight: .medium)).monospacedDigit()
                                .foregroundStyle(Color.appForeground)
                        }
                        .labelsHidden().fixedSize()
                    }
                }
                Text("Tu palanca nº1. Con tus retinoides es obligatorio, incluso nublado. Mejor tintado (óxido de hierro).")
                    .font(.body(11)).foregroundStyle(Color.mutedForeground)
            }
        }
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
                        if let t = log.tone { Text("tono \(t)/5").font(.body(12)).foregroundStyle(Color.mutedForeground) }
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

    // MARK: - Estado + bindings

    private func setup() {
        // Los pasos sin `stepName` son del esquema antiguo (rutina genérica):
        // se reemplazan por la rutina real con productos y notas.
        let outdated = steps.filter { $0.stepName.isEmpty }
        if !outdated.isEmpty {
            for s in outdated { context.delete(s) }
            try? context.save()
        }
        if steps.allSatisfy({ $0.stepName.isEmpty }) {
            let seeded = SkinRoutineStep.seed()
            KnownIngredients.backfill(seeded)
            for s in seeded { context.insert(s) }
            try? context.save()
        } else if KnownIngredients.backfill(steps) {
            try? context.save()
        }
        if tips.isEmpty {
            for t in SkinTip.seed() { context.insert(t) }
            try? context.save()
        }
        let key = FoodTotalsStore.dayKey(Date())
        if let existing = logs.first(where: { $0.day == key }) {
            today = existing
        } else {
            let log = SkinDayLog(day: key)
            context.insert(log)
            try? context.save()
            today = log
        }
    }

    private func persist() { try? context.save() }

    /// 0 = sin marcar → se guarda como nil (así "reiniciar" y deseleccionar funcionan).
    private func intBinding(_ kp: ReferenceWritableKeyPath<SkinDayLog, Int?>) -> Binding<Int> {
        Binding(get: { today?[keyPath: kp] ?? 0 },
                set: { today?[keyPath: kp] = ($0 == 0 ? nil : $0); persist() })
    }

    private var hasStateToday: Bool {
        guard let log = today else { return false }
        return log.tone != nil || log.oiliness != nil || log.irritation != nil || log.activeLesions != nil
    }

    private func clearState() {
        guard let log = today else { return }
        log.tone = nil; log.oiliness = nil; log.irritation = nil; log.activeLesions = nil
        persist()
    }
    private func intStepperBinding(_ kp: ReferenceWritableKeyPath<SkinDayLog, Int?>) -> Binding<Int> {
        Binding(get: { today?[keyPath: kp] ?? 0 },
                set: { today?[keyPath: kp] = $0; persist() })
    }
    private func binding<T>(_ kp: ReferenceWritableKeyPath<SkinDayLog, T>, _ fallback: T) -> Binding<T> {
        Binding(get: { today?[keyPath: kp] ?? fallback },
                set: { today?[keyPath: kp] = $0; persist() })
    }
}
