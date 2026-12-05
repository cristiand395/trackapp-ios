//
//  SkinView.swift
//  TrackApp-IOS
//
//  Pestaña "Piel": resumen del día de la rutina facial, como el de Alimentación.
//  Tira de los últimos 7 días (para marcar lo que se olvidó) y dos bloques,
//  mañana y noche, con un botón grande por producto. Lo que toca cada día sale
//  de lo ya marcado (SkinSchedule). Acompaña el tratamiento médico; no lo
//  sustituye.
//

import SwiftUI
import SwiftData

struct SkinView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \SkinDayLog.date, order: .reverse) private var logs: [SkinDayLog]
    @Query(sort: \SkinRoutineStep.order) private var steps: [SkinRoutineStep]
    @Query(sort: \SkinTip.order) private var tips: [SkinTip]
    @Query private var products: [SkinProduct]

    /// Inicio (00:00) del día que se está marcando.
    @State private var day = Calendar.current.startOfDay(for: .now)
    @State private var showEditor = false
    @State private var showExtras = false
    @State private var showPhotos = false
    @State private var capturePhotos = false
    /// Días desde la última sesión de fotos; nil = ninguna.
    @State private var photoAge: Int?

    private let cal = Calendar.current
    /// Días hacia atrás que miran el calendario de cada producto y la tira.
    private static let historyDays = 30

    private var amSteps: [SkinRoutineStep] {
        steps.filter { $0.zone == .face && $0.time == .am && $0.enabled }
    }
    /// El exfoliante semanal se marca por la noche, al final.
    private var pmSteps: [SkinRoutineStep] {
        steps.filter { $0.zone == .face && $0.time != .am && $0.enabled }
            .sorted { ($0.time == .weekly ? 1 : 0, $0.order) < ($1.time == .weekly ? 1 : 0, $1.order) }
    }

    var body: some View {
        // Una pasada por render: registros por día y plan del día elegido.
        let byDay = Dictionary(logs.map { ($0.day, $0.applied) }, uniquingKeysWith: { a, _ in a })
        let am = amSteps, pm = pmSteps
        let plan = plan(for: day, am: am, pm: pm, byDay: byDay)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                dayStrip(byDay: byDay)
                block(.am, steps: am, plan: plan)
                block(.pm, steps: pm, plan: plan)
                photoCard
            }
            .frame(maxWidth: Metrics.contentMaxWidth)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, Metrics.hPadding)
            .padding(.top, 20)
            .padding(.bottom, 84)   // el último producto queda por encima del botón del coach
        }
        .screenBackground()
        .navigationDestination(isPresented: $showEditor) { SkinRoutineEditor() }
        .navigationDestination(isPresented: $showExtras) { SkinExtrasView() }
        .navigationDestination(isPresented: $showPhotos) { SkinPhotosView() }
        .fullScreenCover(isPresented: $capturePhotos, onDismiss: refreshPhotoAge) {
            SkinPhotoCaptureView(day: DayKey.string(.now))
        }
        .onAppear(perform: setup)
        .onAppear(perform: refreshPhotoAge)
        .onChange(of: showPhotos) { _, open in if !open { refreshPhotoAge() } }
    }

    // MARK: - Cabecera

    private var dayTitle: String {
        if cal.isDateInToday(day) { return "Hoy" }
        if cal.isDateInYesterday(day) { return "Ayer" }
        return Fmt.longDate(day).capitalized
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("PIEL · RUTINA").font(.body(12, weight: .medium)).tracking(1.2)
                    .foregroundStyle(Color.mutedForeground)
                Text(dayTitle).font(.display(30)).foregroundStyle(Color.appForeground)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            Spacer(minLength: 8)
            Menu {
                Button { showEditor = true } label: {
                    Label("Editar rutina", systemImage: "list.bullet.rectangle")
                }
                Button { showExtras = true } label: {
                    Label("Historial y mejoras", systemImage: "clock.arrow.circlepath")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.body(17, weight: .semibold))
                    .foregroundStyle(Color.appForeground)
                    .frame(width: 44, height: 44)
                    .background(Color.card, in: .circle)
                    .overlay(Circle().strokeBorder(Color.hairline))
            }
            .accessibilityLabel("Más opciones")
        }
    }

    // MARK: - Tira de días

    /// Últimos 7 días, hoy a la derecha: basta para marcar lo que se olvidó.
    private func dayStrip(byDay: [String: [SkinApplication]]) -> some View {
        let today = cal.startOfDay(for: .now)
        let days = (0..<7).reversed().compactMap { cal.date(byAdding: .day, value: -$0, to: today) }
        return HStack(spacing: 4) {
            ForEach(days, id: \.self) { d in
                let selected = cal.isDate(d, inSameDayAs: day)
                let count = byDay[DayKey.string(d)]?.count ?? 0
                Button { withAnimation(.snappy(duration: 0.2)) { day = d } } label: {
                    VStack(spacing: 3) {
                        Text(d.formatted(.dateTime.weekday(.abbreviated).locale(Locale(identifier: "es_ES")))
                            .prefix(2).capitalized)
                            .font(.body(11, weight: .medium))
                        Text("\(cal.component(.day, from: d))")
                            .font(.body(16, weight: .semibold)).monospacedDigit()
                        Image(systemName: count > 0 ? "checkmark" : "circle.fill")
                            .font(.body(count > 0 ? 9 : 4, weight: .bold))
                            .frame(height: 10)
                            .opacity(count > 0 ? 0.9 : 0.4)
                    }
                    .foregroundStyle(selected ? Color.primaryForeground
                                     : cal.isDateInToday(d) ? Color.brandText : Color.appForeground)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(selected ? Color.brand : Color.card, in: .rect(cornerRadius: Radius.base))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Fmt.longDate(d) + (count > 0 ? ", \(count) productos" : ", sin marcar"))
            }
        }
    }

    // MARK: - Plan del día

    /// Clave por momento + paso: el exfoliante semanal se guarda como "pm".
    private func key(_ time: RoutineTime, _ step: SkinRoutineStep) -> String { "\(time.rawValue)|\(step.stepName)" }

    private func plan(for day: Date, am: [SkinRoutineStep], pm: [SkinRoutineStep],
                      byDay: [String: [SkinApplication]]) -> [String: SkinSchedule.Status] {
        var daysAgo: [String: [Int]] = [:]
        for n in 0...Self.historyDays {
            guard let d = cal.date(byAdding: .day, value: -n, to: day) else { continue }
            for entry in byDay[DayKey.string(d)] ?? [] {
                daysAgo["\(entry.time)|\(entry.step)", default: []].append(n)
            }
        }
        let items = am.map { SkinSchedule.Item(key: key(.am, $0), cadence: $0.cadence.schedule, isMorning: true) }
            + pm.map { SkinSchedule.Item(key: key(.pm, $0), cadence: $0.cadence.schedule, isMorning: false) }
        return SkinSchedule.plan(items: items, daysAgo: daysAgo)
    }

    // MARK: - Bloques mañana / noche

    private func block(_ time: RoutineTime, steps: [SkinRoutineStep],
                       plan: [String: SkinSchedule.Status]) -> some View {
        let statuses = steps.map { plan[key(time, $0)] ?? .due }
        let done = statuses.filter { $0 == .done }.count
        // Lo que descansa o es opcional no cuenta: "Noche 2 de 4" es lo que toca hoy.
        let total = statuses.filter { $0 == .done || $0 == .due }.count
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: time.icon).foregroundStyle(Color.brand)
                Text(time.label).font(.body(17, weight: .semibold)).foregroundStyle(Color.appForeground)
                Spacer()
                Text("\(done) de \(total)")
                    .font(.body(15, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(total > 0 && done >= total ? Color.protein : Color.mutedForeground)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.muted)
                    Capsule().fill(done >= total ? Color.protein : Color.brand)
                        .frame(width: total == 0 ? 0 : geo.size.width * min(1, CGFloat(done) / CGFloat(total)))
                }
            }
            .frame(height: 6)
            .animation(.snappy(duration: 0.25), value: done)

            if steps.isEmpty {
                Text("Sin productos. Añádelos en Editar rutina.")
                    .font(.body(13)).foregroundStyle(Color.mutedForeground)
            }
            ForEach(Array(zip(steps, statuses)), id: \.0.id) { step, status in
                productButton(step, time: time, status: status)
            }
        }
    }

    private func productButton(_ step: SkinRoutineStep, time: RoutineTime, status: SkinSchedule.Status) -> some View {
        CheckTile(icon: Self.icon(for: step), title: step.product,
                  subtitle: "\(step.stepName) · \(statusText(step, status: status))",
                  done: status == .done, dimmed: status != .done && status != .due) {
            toggle(SkinApplication(time: time.rawValue, step: step.stepName, product: step.product))
        }
    }

    private func statusText(_ step: SkinRoutineStep, status: SkinSchedule.Status) -> String {
        switch status {
        case .done: return "Hecho"
        case .optional: return "\(step.cadence.label) · opcional"
        case .due: return "Toca hoy"
        case .rest: return "Descansa hoy"
        }
    }

    private static func icon(for step: SkinRoutineStep) -> String {
        let name = step.stepName.lowercased()
        if name.contains("limpi") { return "bubbles.and.sparkles.fill" }
        if name.contains("protector") { return "sun.max.fill" }
        if name.contains("tratamiento") || step.spotOnly { return "cross.case.fill" }
        if name.contains("exfolia") || name.contains("tónico") { return "sparkles" }
        if name.contains("sérum") { return "eyedropper.halffull" }
        return "drop.fill"
    }

    // MARK: - Fotos

    private func refreshPhotoAge() { photoAge = SkinPhotoStore.daysSinceLast() }

    /// Sesión de fotos cada 2 semanas: mismo encuadre gracias a la silueta.
    private var photoCard: some View {
        let due = photoAge.map { $0 >= SkinPhotoStore.intervalDays } ?? true
        let subtitle: String = switch photoAge {
        case nil: "Primera sesión: cinco ángulos con silueta guía"
        case 0: "Hechas hoy"
        case let n? where n >= SkinPhotoStore.intervalDays: "Toca hoy · última hace \(n) días"
        case let n?: "Próxima en \(SkinPhotoStore.intervalDays - n) días · última hace \(n)"
        }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "camera.fill").foregroundStyle(Color.brand)
                Text("Fotos").font(.body(17, weight: .semibold)).foregroundStyle(Color.appForeground)
                Spacer()
                Button("Ver y comparar") { showPhotos = true }
                    .font(.body(14, weight: .semibold)).foregroundStyle(Color.brandText)
            }
            CheckTile(icon: "person.crop.square.badge.camera", title: "Hacer fotos", subtitle: subtitle,
                      done: photoAge == 0, dimmed: !due) {
                capturePhotos = true
            }
        }
    }

    // MARK: - Marcar

    private func toggle(_ entry: SkinApplication) {
        let key = DayKey.string(day)
        let log: SkinDayLog
        if let existing = logs.first(where: { $0.day == key }) {
            log = existing
        } else {
            // Solo se crea al marcar: mirar un día no deja registros vacíos.
            log = SkinDayLog(day: key, date: day)
            context.insert(log)
        }
        var list = log.applied
        if let i = list.firstIndex(of: entry) { list.remove(at: i) } else { list.append(entry) }
        log.applied = list
        log.amDone = list.contains { $0.time == RoutineTime.am.rawValue }
        log.pmDone = list.contains { $0.time == RoutineTime.pm.rawValue }
        if entry.step.hasPrefix("Protector") {
            log.sunscreenApplied = list.contains { $0.step.hasPrefix("Protector") }
        }
        try? context.save()
    }

    // MARK: - Semilla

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
            for s in seeded { context.insert(s) }
            KnownIngredients.backfill(seeded, products: products, context: context)
            try? context.save()
        } else if KnownIngredients.backfill(steps, products: products, context: context) {
            try? context.save()
        }
        // Una sola vez (2026-11-28): el protector estaba apagado; vuelve como último paso de la mañana.
        let sunscreenKey = "skin.amSunscreenEnabled.2026-11-28"
        if !UserDefaults.standard.bool(forKey: sunscreenKey),
           let sun = steps.first(where: { $0.zone == .face && $0.time == .am && $0.stepName == "Protector solar" }) {
            sun.enabled = true
            sun.order = (amSteps.map(\.order).max() ?? 0) + 1
            try? context.save()
            UserDefaults.standard.set(true, forKey: sunscreenKey)
        }
        if tips.isEmpty {
            for t in SkinTip.seed() { context.insert(t) }
            try? context.save()
        }
    }
}

private extension RoutineCadence {
    var schedule: SkinSchedule.Cadence {
        switch self {
        case .daily: .daily
        case .alternate: .alternate
        case .twiceWeek: .twiceWeek
        case .weekly: .weekly
        case .pulse: .pulse
        }
    }
}
