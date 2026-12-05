//
//  DayActions.swift
//  TrackApp-IOS
//
//  Botones grandes de Alimentación bajo la tarjeta del día: "Comida" abre
//  Registrar comida con el día elegido y "Suplementos" despliega las tomas del
//  día, una fila por suplemento que se marca con un toque (como en Piel).
//

import SwiftUI
import SwiftData

struct DayActions: View {
    @Environment(\.modelContext) private var context
    @Environment(AppRouter.self) private var router
    @Query(sort: [SortDescriptor(\Supplement.order)]) private var supplements: [Supplement]
    @Query private var intakes: [SupplementIntake]

    /// Inicio (00:00) del día elegido.
    let day: Date
    @State private var showSupplements = false
    @State private var showManage = false
    /// Detalle abierto con pulsación larga (dosis, cápsulas, para qué).
    @State private var detail: Supplement?

    private let dayKey: String
    private var isFuture: Bool { day > Calendar.current.startOfDay(for: .now) }

    init(day: Date) {
        self.day = day
        let key = DayKey.string(day)
        dayKey = key
        _intakes = Query(filter: #Predicate<SupplementIntake> { $0.dayKey == key })
    }

    var body: some View {
        let active = supplements.filter(\.active)
        let taken = Set(intakes.map(\.supplementID))
        // Solo los diarios cuentan en "2 de 4", como en la pantalla de gestión.
        let daily = active.filter(\.dueEveryDay)
        let done = daily.filter { taken.contains($0.id) }.count
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                bigButton(icon: "fork.knife", title: "Comida", detail: "Añadir",
                          highlighted: false) { router.logFood(on: day) }
                    .disabled(isFuture)
                    .opacity(isFuture ? 0.4 : 1)
                bigButton(icon: "pills.fill", title: "Suplementos",
                          detail: daily.isEmpty ? (showSupplements ? "Ocultar" : "Ver") : "\(done) de \(daily.count)",
                          highlighted: !daily.isEmpty && done >= daily.count,
                          chevron: showSupplements ? "chevron.up" : "chevron.down") {
                    withAnimation(.snappy(duration: 0.25)) { showSupplements.toggle() }
                }
            }
            if showSupplements {
                supplementList(active, taken: taken)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .navigationDestination(isPresented: $showManage) { SupplementsView() }
        .sheet(item: $detail) { supp in
            SupplementEditor(supplement: supp, day: day) { detail = nil }
        }
    }

    // MARK: - Botón grande

    private func bigButton(icon: String, title: String, detail: String, highlighted: Bool,
                           chevron: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.body(18))
                    .foregroundStyle(highlighted ? Color.protein : Color.brand)
                    .frame(width: 40, height: 40)
                    .background((highlighted ? Color.protein : Color.brand).opacity(0.12), in: .rect(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.body(15, weight: .semibold))
                        .foregroundStyle(Color.appForeground)
                        .lineLimit(1).minimumScaleFactor(0.65)
                    Text(detail)
                        .font(.body(12)).monospacedDigit()
                        .foregroundStyle(highlighted ? Color.protein : Color.brandText)
                }
                Spacer(minLength: 0)
                if let chevron {
                    Image(systemName: chevron)
                        .font(.body(12, weight: .semibold))
                        .foregroundStyle(Color.mutedForeground)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            .background(Color.card, in: .rect(cornerRadius: Radius.card))
            .overlay(RoundedRectangle(cornerRadius: Radius.card).strokeBorder(Color.hairline))
            .contentShape(.rect(cornerRadius: Radius.card))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Suplementos del día

    @ViewBuilder
    private func supplementList(_ active: [Supplement], taken: Set<UUID>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if active.isEmpty {
                Text("No tomas ningún suplemento ahora mismo.")
                    .font(.body(13)).foregroundStyle(Color.mutedForeground)
            }
            ForEach(SupplementTime.allCases) { time in
                let group = active.filter { $0.time == time }
                if !group.isEmpty {
                    HStack(spacing: 6) {
                        Image(systemName: time.icon).font(.body(12, weight: .semibold))
                            .foregroundStyle(Color.brand)
                        Text(time.label.uppercased()).font(.body(11, weight: .semibold)).tracking(0.8)
                            .foregroundStyle(Color.mutedForeground)
                    }
                    .padding(.top, 4)
                    ForEach(group) { supp in
                        let isTaken = taken.contains(supp.id)
                        CheckTile(icon: "pills.fill", title: supp.name,
                                  subtitle: subtitle(supp, intake: intakes.first { $0.supplementID == supp.id }),
                                  done: isTaken, dimmed: !isTaken && !supp.dueEveryDay,
                                  imageURL: supp.imageURL,
                                  onLongPress: { detail = supp }) {
                            toggle(supp)
                        }
                        .disabled(isFuture)
                    }
                }
            }
            Text("Mantén pulsado un suplemento para ver su ficha o apuntar que tomaste menos.")
                .font(.body(11)).foregroundStyle(Color.mutedForeground)
            Button { showManage = true } label: {
                HStack(spacing: 6) {
                    Image(systemName: "slider.horizontal.3")
                    Text("Gestionar suplementos")
                }
                .font(.body(13, weight: .medium))
                .foregroundStyle(Color.brandText)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
            .buttonStyle(.plain)
        }
    }

    private func subtitle(_ supp: Supplement, intake: SupplementIntake?) -> String {
        if let units = intake?.units, let planned = supp.plannedUnits {
            return "Tomado: \(units) de \(planned.count) \(planned.unit)"
        }
        let state = intake != nil ? "Tomado" : (supp.dueEveryDay ? "Toca hoy" : supp.cadence.label)
        return supp.dose.isEmpty ? state : "\(supp.dose) · \(state)"
    }

    private func toggle(_ supp: Supplement) {
        if let existing = intakes.first(where: { $0.supplementID == supp.id }) {
            context.delete(existing)
        } else {
            // Un día pasado se apunta a mediodía de ese día, no a la hora actual.
            let cal = Calendar.current
            let at = cal.isDateInToday(day) ? Date.now : (cal.date(byAdding: .hour, value: 12, to: day) ?? day)
            context.insert(SupplementIntake(supplementID: supp.id, dayKey: dayKey, takenAt: at))
        }
        try? context.save()
    }
}
