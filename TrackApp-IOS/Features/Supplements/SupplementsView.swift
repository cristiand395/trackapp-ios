//
//  SupplementsView.swift
//  TrackApp-IOS
//
//  Qué toca tomar hoy y qué se ha tomado ya, agrupado por momento del día.
//  Cada suplemento lleva escrito para qué sirve EN TU CASO, que es lo que se
//  olvida a los tres meses y lo que hace que se abandonen sin saber por qué.
//

import SwiftUI
import SwiftData

struct SupplementsView: View {
    @Environment(\.modelContext) private var context
    @Environment(HealthMetricsStore.self) private var health
    @Query(sort: [SortDescriptor(\Supplement.order)]) private var supplements: [Supplement]
    @Query private var intakes: [SupplementIntake]

    @State private var editing: Supplement?
    @State private var showInactive = true
    @State private var showStopped = false

    /// Nombre del alta en blanco: si se cierra sin rellenar, el editor la borra.
    static let blankName = "Nuevo suplemento"

    private var active: [Supplement] { supplements.filter(\.active) }
    /// Los que tocan cada día: solo estos cuentan para "Hoy x/y" y la racha.
    private var daily: [Supplement] { active.filter(\.dueEveryDay) }
    /// Por empezar: en cola primero (por turno), y detrás los de uso puntual.
    private var inactive: [Supplement] {
        let all = supplements.filter { $0.status == .planned }
        return all.filter { $0.introOrder > 0 }.sorted { $0.introOrder < $1.introOrder }
             + all.filter { $0.introOrder == 0 }
    }
    /// El siguiente que toca probar: el turno más bajo que quede sin activar.
    private var stopped: [Supplement] {
        supplements.filter { $0.status == .stopped }.sorted { ($0.stoppedAt ?? .distantPast) > ($1.stoppedAt ?? .distantPast) }
    }
    private var nextInQueue: Supplement? {
        inactive.filter { $0.introOrder > 0 }.min { $0.introOrder < $1.introOrder }
    }

    var body: some View {
        let today = FoodTotalsStore.dayKey(Date())
        let taken = Set(intakes.filter { $0.dayKey == today }.map(\.supplementID))
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if supplements.isEmpty {
                    Text("Sin suplementos todavía.")
                        .font(.body(13)).foregroundStyle(Color.mutedForeground)
                } else {
                    adherenceCard(taken)
                    sleepEffectCard
                    ForEach(SupplementTime.allCases) { time in
                        let group = active.filter { $0.time == time }
                        if !group.isEmpty { timeSection(time, group, taken) }
                    }
                    if !inactive.isEmpty { inactiveSection(taken) }
                    if !stopped.isEmpty { stoppedSection }
                }
            }
            .frame(maxWidth: Metrics.contentMaxWidth)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Metrics.hPadding)
            .padding(.vertical, 16)
        }
        .background(Color.appBackground)
        .navigationTitle("Suplementos")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { addBlank() } label: { Image(systemName: "plus") }
            }
        }
        .sheet(item: $editing) { supp in
            SupplementEditor(supplement: supp) { editing = nil }
        }
    }

    // MARK: - Adherencia

    /// Cuántos de los de hoy están marcados, y la racha de días completos.
    private func adherenceCard(_ taken: Set<UUID>) -> some View {
        let due = daily.count
        let done = daily.filter { taken.contains($0.id) }.count
        return Card {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Hoy").font(.body(13, weight: .medium))
                        .foregroundStyle(Color.mutedForeground)
                    Spacer()
                    Text("\(done)/\(due)")
                        .font(.display(20)).monospacedDigit()
                        .foregroundStyle(done == due && due > 0 ? Color.brandText : Color.appForeground)
                }
                if due > 0 {
                    ProgressView(value: Double(done), total: Double(due))
                        .tint(Color.brand)
                }
                let streak = completeStreak()
                if streak > 0 {
                    Text("\(streak) \(streak == 1 ? "día seguido" : "días seguidos") sin saltarte ninguno.")
                        .font(.body(11)).foregroundStyle(Color.mutedForeground)
                }
            }
        }
    }

    // MARK: - ¿Está funcionando?

    /// Las dos últimas semanas de sueño frente a las dos anteriores. Es la única
    /// forma de saber si lo que se está tomando sirve: sin este contraste, la
    /// decisión de seguir pagando un bote se toma por sensación.
    @ViewBuilder
    private var sleepEffectCard: some View {
        if let now = health.sleepAverage(windowDays: 14),
           let before = health.sleepAverage(windowDays: 14, endDaysAgo: 14) {
            let delta = now.minutes - before.minutes
            let meaningful = abs(delta) >= 15   // menos de 15 min es ruido de medición
            Card {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("SUEÑO: 14 DÍAS vs 14 ANTERIORES")
                            .font(.body(10, weight: .semibold)).tracking(0.6)
                            .foregroundStyle(Color.mutedForeground)
                        Spacer()
                        Text(delta == 0 ? "=" : "\(delta > 0 ? "+" : "−")\(abs(delta)) min")
                            .font(.body(15, weight: .bold)).monospacedDigit()
                            .foregroundStyle(!meaningful ? Color.mutedForeground
                                             : (delta > 0 ? Color.brandText : Color.carbs))
                    }
                    HStack(spacing: 16) {
                        sleepColumn("Antes", before)
                        Image(systemName: "arrow.right").font(.body(11))
                            .foregroundStyle(Color.mutedForeground)
                        sleepColumn("Ahora", now)
                    }
                    Text(meaningful
                         ? (delta > 0
                            ? "Algo de lo que has cambiado está funcionando. No añadas nada más hasta que se estanque."
                            : "El cambio ha ido a peor. Revisa antes de añadir nada nuevo.")
                         : "Sin diferencia real todavía (menos de 15 min entra dentro del ruido de medición).")
                        .font(.body(11)).foregroundStyle(Color.mutedForeground)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func sleepColumn(_ label: String, _ value: (minutes: Int, nights: Int)) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.body(10)).foregroundStyle(Color.mutedForeground)
            Text(Fmt.sleep(minutes: value.minutes))
                .font(.body(17, weight: .bold)).monospacedDigit()
                .foregroundStyle(Color.appForeground)
            Text("\(value.nights) noches").font(.body(10))
                .foregroundStyle(Color.mutedForeground)
        }
    }

    /// Días consecutivos (hoy hacia atrás) con todos los diarios marcados. Hoy
    /// solo cuenta si ya está completo, para no romper la racha a media mañana.
    private func completeStreak() -> Int {
        let ids = Set(daily.map(\.id))
        guard !ids.isEmpty else { return 0 }
        var byDay: [String: Set<UUID>] = [:]
        for intake in intakes where ids.contains(intake.supplementID) {
            byDay[intake.dayKey, default: []].insert(intake.supplementID)
        }
        var cal = Calendar.current
        cal.timeZone = .current
        var day = cal.startOfDay(for: Date())
        var streak = 0
        // Si hoy aún no está completo se empieza a contar desde ayer.
        if (byDay[FoodTotalsStore.dayKey(day)]?.count ?? 0) < ids.count {
            guard let yesterday = cal.date(byAdding: .day, value: -1, to: day) else { return 0 }
            day = yesterday
        }
        while (byDay[FoodTotalsStore.dayKey(day)]?.count ?? 0) >= ids.count {
            streak += 1
            guard let prev = cal.date(byAdding: .day, value: -1, to: day) else { break }
            day = prev
        }
        return streak
    }

    // MARK: - Secciones

    private func timeSection(_ time: SupplementTime, _ group: [Supplement], _ taken: Set<UUID>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: time.icon).font(.body(12, weight: .semibold))
                    .foregroundStyle(Color.brand)
                Text(time.label.uppercased()).font(.body(11, weight: .semibold)).tracking(0.8)
                    .foregroundStyle(Color.mutedForeground)
            }
            Card(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(Array(group.enumerated()), id: \.element.id) { index, supp in
                        if index > 0 { Divider().overlay(Color.hairline).padding(.leading, 16) }
                        supplementRow(supp, taken: taken.contains(supp.id))
                    }
                }
            }
        }
    }

    private func inactiveSection(_ taken: Set<UUID>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { withAnimation { showInactive.toggle() } } label: {
                HStack(spacing: 6) {
                    Text("POR EMPEZAR (\(inactive.count))")
                        .font(.body(11, weight: .semibold)).tracking(0.8)
                    Image(systemName: showInactive ? "chevron.up" : "chevron.down")
                        .font(.body(10, weight: .semibold))
                }
                .foregroundStyle(Color.mutedForeground)
            }
            .buttonStyle(.plain)
            if showInactive {
                Text("Los numerados se prueban DE UNO EN UNO: si arrancas dos a la vez y duermes mejor, no sabrás cuál lo hizo y acabarás pagando los dos por si acaso. Los que no llevan número se notan el mismo día y puedes probarlos cuando quieras.")
                    .font(.body(11)).foregroundStyle(Color.mutedForeground)
                    .fixedSize(horizontal: false, vertical: true)
                Card(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(inactive.enumerated()), id: \.element.id) { index, supp in
                            if index > 0 { Divider().overlay(Color.hairline).padding(.leading, 16) }
                            supplementRow(supp, taken: taken.contains(supp.id))
                        }
                    }
                }
            }
        }
    }

    private var stoppedSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { withAnimation { showStopped.toggle() } } label: {
                HStack(spacing: 6) {
                    Text("DEJADOS (\(stopped.count))")
                        .font(.body(11, weight: .semibold)).tracking(0.8)
                    Image(systemName: showStopped ? "chevron.up" : "chevron.down")
                        .font(.body(10, weight: .semibold))
                }
                .foregroundStyle(Color.mutedForeground)
            }
            .buttonStyle(.plain)
            if showStopped {
                Card(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(stopped.enumerated()), id: \.element.id) { index, supp in
                            if index > 0 { Divider().overlay(Color.hairline).padding(.leading, 16) }
                            supplementRow(supp, taken: false)
                        }
                    }
                }
            }
        }
    }

    private func supplementRow(_ supp: Supplement, taken: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 10) {
                if supp.active {
                    Button { toggle(supp) } label: {
                        Image(systemName: taken ? "checkmark.circle.fill" : "circle")
                            .font(.body(22))
                            .foregroundStyle(taken ? Color.brand : Color.mutedForeground)
                    }
                    .buttonStyle(.plain)
                } else {
                    Button { start(supp) } label: {
                        Image(systemName: "play.circle.fill")
                            .font(.body(22)).foregroundStyle(Color.brand.opacity(0.65))
                    }
                    .buttonStyle(.plain)
                }
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(supp.name).font(.body(14, weight: .medium))
                            .foregroundStyle(taken ? Color.mutedForeground : Color.appForeground)
                            .strikethrough(taken, color: Color.mutedForeground)
                        if supp.status == .planned, supp.introOrder > 0 {
                            let isNext = nextInQueue?.id == supp.id
                            Text(isNext ? "EMPIEZA POR ESTE" : "\(supp.introOrder)º EN PROBAR")
                                .font(.body(9, weight: .bold)).tracking(0.5)
                                .foregroundStyle(isNext ? Color.white : Color.brandText)
                                .padding(.horizontal, 5).padding(.vertical, 1)
                                .background(isNext ? Color.brand : Color.brand.opacity(0.14),
                                            in: .rect(cornerRadius: 4))
                        }
                        if supp.cadence != .daily {
                            Text(supp.cadence.label.uppercased())
                                .font(.body(9, weight: .bold)).tracking(0.5)
                                .foregroundStyle(Color.carbs)
                                .padding(.horizontal, 5).padding(.vertical, 1)
                                .background(Color.carbs.opacity(0.14), in: .rect(cornerRadius: 4))
                        }
                    }
                    Text(supp.dose).font(.body(12)).monospacedDigit()
                        .foregroundStyle(Color.brandText)
                    if supp.status == .stopped, let stoppedAt = supp.stoppedAt {
                        Text("Dejado \(Fmt.relative(stoppedAt))").font(.body(11))
                            .foregroundStyle(Color.mutedForeground)
                    }
                    if !supp.purpose.isEmpty {
                        Text(supp.purpose).font(.body(11))
                            .foregroundStyle(Color.mutedForeground)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let note = supp.note, !note.isEmpty {
                        HStack(alignment: .top, spacing: 5) {
                            Image(systemName: "info.circle.fill").font(.body(10))
                                .foregroundStyle(Color.carbs)
                            Text(note).font(.body(10))
                                .foregroundStyle(Color.mutedForeground)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.carbs.opacity(0.08), in: .rect(cornerRadius: 6))
                    }
                }
                Spacer(minLength: 0)
                VStack(spacing: 10) {
                    Button { editing = supp } label: {
                        Image(systemName: "pencil").font(.body(13))
                            .foregroundStyle(Color.mutedForeground)
                    }
                    .buttonStyle(.plain)
                    if !supp.active {
                        Button { start(supp) } label: {
                            Text(supp.status == .stopped ? "Volver" : "Empezar").font(.body(11, weight: .semibold))
                                .foregroundStyle(Color.brandText)
                        }
                        .buttonStyle(.plain)
                    } else {
                        Button { stop(supp) } label: {
                            Text("Dejar").font(.body(11, weight: .semibold))
                                .foregroundStyle(Color.mutedForeground)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(12)
        .contentShape(Rectangle())
    }

    // MARK: - Acciones

    private func toggle(_ supp: Supplement) {
        let key = FoodTotalsStore.dayKey(Date())
        if let existing = intakes.first(where: { $0.supplementID == supp.id && $0.dayKey == key }) {
            context.delete(existing)
        } else {
            context.insert(SupplementIntake(supplementID: supp.id, dayKey: key))
        }
        try? context.save()
    }

    /// Pasa uno del cajón a la pauta activa. Sin entrar al editor: si acabas de
    /// decidir empezarlo, no deberían hacer falta cuatro toques.
    private func start(_ supp: Supplement) {
        supp.status = .taking
        try? context.save()
    }

    private func stop(_ supp: Supplement) {
        supp.status = .stopped
        try? context.save()
    }

    private func addBlank() {
        let next = (supplements.map(\.order).max() ?? -1) + 1
        let supp = Supplement(name: Self.blankName, dose: "", time: .morning, order: next)
        context.insert(supp)
        try? context.save()
        editing = supp
    }
}
