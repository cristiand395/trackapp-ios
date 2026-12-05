//
//  SettingsView.swift
//  TrackApp-IOS
//
//  Pantalla "Ajustes" (§12): composición, objetivo, recomendaciones (con modales y
//  gráfica TDEE), preferencias, contexto, API keys y apariencia/seguridad.
//
//  NOTA: la composición (peso/grasa y pesaje anterior) sale de HealthKit, que aún no
//  rellena esos agregados; los datos ausentes se presentan como estados vacíos en la
//  pantalla. Las recomendaciones se calculan de verdad (§6.4) sobre esos datos.
//

import SwiftUI
import SwiftData

struct SettingsView: View {
    /// Ajustes generales (pestaña Ajustes) o los de comida (engranaje de Alimentación).
    enum Scope { case general, food }
    var scope: Scope = .general

    @Environment(\.modelContext) private var context
    @Environment(AppSettings.self) private var settings
    @Environment(HealthMetricsStore.self) private var health
    @Environment(FoodTotalsStore.self) private var foodTotals
    @Query private var profiles: [UserProfile]
    @Query(sort: [SortDescriptor(\LabPanel.date, order: .reverse)]) private var labPanels: [LabPanel]

    // Formulario editable
    @State private var goalWeightKg: Double = 67.5
    @State private var goalFatPct: Int = 17
    @State private var goalDate: Date = SettingsView.defaultGoalDate
    @State private var useOptimalDate = false
    @State private var anthropicKey = ""
    @State private var geminiKey = ""
    @State private var usdaKey = ""
    @State private var heightText = ""
    @State private var neckText = ""
    @State private var hipText = ""

    @State private var showGoalSheet = false
    @State private var showWaistLog = false
    @State private var showBPLog = false
    @State private var selectedRow: RecRow?
    @State private var saveMessage: String?
    @State private var loaded = false
    @State private var activeGroup: SettingsGroup?

    /// Grupos que se abren como modal desde la lista principal.
    private enum SettingsGroup: String, Identifiable {
        case goal, reminders, app, keys
        var id: String { rawValue }
        var title: String {
            switch self {
            case .goal: "Objetivo y nutrición"
            case .reminders: "Recordatorios"
            case .app: "Preferencias de la app"
            case .keys: "API keys"
            }
        }
    }

    private var profile: UserProfile? { profiles.first }

    // Composición real (HealthKit), sin fallbacks: nil → "—" / estados vacíos.
    private var currentWeightKg: Double? { health.latestWeighIn?.weightKg }
    private var currentFatPct: Double? { health.latestWeighIn?.bodyFatPct }   // BIA báscula
    private var previousWeighInWeight: Double? { health.previousWeighIn?.weightKg }
    private var previousWeighInFat: Double? { health.previousWeighIn?.bodyFatPct }

    // Antropometría (formulario) → %grasa Navy como 2ª opinión de la BIA.
    private var heightCmValue: Double? { Double(heightText.replacingOccurrences(of: ",", with: ".")) }
    private var neckCmValue: Double? { Double(neckText.replacingOccurrences(of: ",", with: ".")) }
    private var hipCmValue: Double? { Double(hipText.replacingOccurrences(of: ",", with: ".")) }
    private var latestWaistCm: Double? { health.waistSamples.max(by: { $0.date < $1.date })?.cm }
    private var latestBP: BloodPressureReading? { health.bloodPressureSamples.max(by: { $0.date < $1.date }) }
    private var navyFatPct: Double? {
        BodyFat.navyMale(waistCm: latestWaistCm, neckCm: neckCmValue, heightCm: heightCmValue)
    }
    /// %grasa de trabajo para los cálculos: media de BIA y Navy si existen ambos.
    private var workingFatPct: Double? { BodyFat.blended(bia: currentFatPct, navy: navyFatPct) }


    private var rawAdaptive: AdaptiveMaintenance.Result? {
        AdaptiveMaintenance.best(kcalByDay: foodTotals.kcalByDay, weighIns: health.weighIns)
    }

    /// El mismo cálculo que aplica la app, con lo que hay ahora en el formulario
    /// (cuello, altura, peso y fecha objetivo) aunque aún no se haya guardado.
    private var engine: (maintenance: MaintenanceResolution, target: GoalTarget)? {
        AdaptiveGoal.current(
            weighIns: health.weighIns, waistSamples: health.waistSamples,
            kcalByDay: foodTotals.kcalByDay, healthTDEE: health.averageTDEE(),
            stepsByDay: health.stepsByDay, neckCm: neckCmValue, heightCm: heightCmValue,
            goalWeightKg: goalWeightKg, goalDate: useOptimalDate ? nil : goalDate)
    }
    /// Fuente única de mantenimiento. Descarta automáticamente cualquier TDEE que
    /// quede por debajo del BMR calculado con la misma composición corporal.
    private var maintenance: MaintenanceResolution? { engine?.maintenance }
    /// Objetivo por ritmo + guardarraíl de cintura.
    private var goalTarget: GoalTarget? { engine?.target }
    private var appliedKcal: Int? { goalTarget?.kcal }
    private var appliedProtein: Int? { goalTarget?.proteinG }

    /// La fecha "óptima" tiene que salir del ritmo que el motor va a APLICAR de
    /// verdad. Si la deriva de un ritmo distinto (0,5 %/sem frente al 0,3 %/sem
    /// del motor), enseña una fecha meses antes de la que implican las kcal que
    /// calcula: dos números incompatibles en la misma pantalla.
    private var effectiveGoalDate: Date {
        guard useOptimalDate else { return goalDate }
        if let weeks = goalTarget?.weeksNeeded, weeks > 0 {
            return Date().addingTimeInterval(weeks * AdaptiveGoal.secondsPerWeek)
        }
        return AdaptiveGoal.optimalGoalDate(
            weightKg: currentWeightKg ?? goalWeightKg, targetWeightKg: goalWeightKg, now: Date())
    }

    // Piezas independientes del TDEE (para composición y tarjeta de objetivo).
    private func round1(_ x: Double) -> Double { (x * 10).rounded() / 10 }
    private var fatToLoseKg: Double? {
        guard let w = currentWeightKg, let f = workingFatPct else { return nil }
        return max(0, round1(w * f / 100 - goalWeightKg * Double(goalFatPct) / 100))
    }
    private var leanToGainKg: Double? {
        guard let w = currentWeightKg, let f = workingFatPct else { return nil }
        return max(0, round1(goalWeightKg * (1 - Double(goalFatPct) / 100) - w * (1 - f / 100)))
    }
    private var goalMode: RecompMode? {
        guard let w = currentWeightKg else { return nil }
        let d = goalWeightKg - w
        return d > 0.5 ? .bulk : (d < -0.5 ? .cut : .recomp)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Metrics.sectionSpacing) {
                header
                switch scope {
                case .food:
                    compositionSummary
                    VStack(spacing: 10) {
                        groupRow("target", "Objetivo y nutrición", goalRowSubtitle) { activeGroup = .goal }
                        navRow("leaf.fill", "Mi alimentación base", "Ingredientes, comidas y suplementos que quieres en tu dieta") { PantryView() }
                        navRow("pills.fill", "Suplementos", "Tu pauta diaria y las tomas") { SupplementsView() }
                        navRow("bookmark.fill", "Comidas guardadas", "Edita, ordena y borra tus comidas guardadas") { SavedMealsManagerView() }
                        navRow("calendar.badge.clock", "Plan semanal", "Qué comer cada día de la semana") { WeekPlanView() }
                        navRow("cart.fill", "Plan de compra", "La lista de la compra para tus objetivos") { ShoppingPlanView() }
                    }
                case .general:
                    VStack(spacing: 10) {
                        navRow("testtube.2", "Analíticas", labsRowSubtitle) { LabsView() }
                        navRow("text.book.closed", "Contexto del Coach", "Tu perfil, hábitos y base científica") { ContextView() }
                        navRow("dumbbell.fill", "Ajustes del entrenamiento", "Rutina, series, músculos, lesiones y herramientas") { TrainingSettingsView() }
                        groupRow("bell.badge.fill", "Recordatorios", reminderRowSubtitle) { activeGroup = .reminders }
                        groupRow("slider.horizontal.3", "Preferencias de la app", "Apariencia, acciones rápidas y sincronización") { activeGroup = .app }
                        navRow("icloud.and.arrow.up.fill", "Copia de datos", dataExportRowSubtitle) { DataExportView() }
                        navRow("cylinder.split.1x2.fill", "Supabase", cloudSyncRowSubtitle) { CloudSyncView() }
                        groupRow("key.fill", "API keys", "Claude, Gemini y USDA (análisis de comida y macros)") { activeGroup = .keys }
                    }
                }
            }
            .frame(maxWidth: Metrics.contentMaxWidth)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Metrics.hPadding)
            .padding(.top, 20)
            .padding(.bottom, 84)   // la última fila queda por encima del botón del coach
        }
        .screenBackground()
        // Al cerrar (también deslizando) se recarga: lo no guardado no se queda en pantalla.
        .sheet(item: $activeGroup, onDismiss: { loaded = false; loadForm() }) { groupSheet($0) }
        .onAppear(perform: loadForm)
    }

    // MARK: - Filas de la lista principal

    private func groupRow(_ icon: String, _ title: String, _ subtitle: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { rowCard(icon, title, subtitle) }.buttonStyle(.plain)
    }
    private func navRow<D: View>(_ icon: String, _ title: String, _ subtitle: String, @ViewBuilder destination: @escaping () -> D) -> some View {
        NavigationLink { destination() } label: { rowCard(icon, title, subtitle) }.buttonStyle(.plain)
    }
    private func rowCard(_ icon: String, _ title: String, _ subtitle: String) -> some View {
        Card {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.body(18))
                    .foregroundStyle(Color.brand)
                    .frame(width: 40, height: 40)
                    .background(Color.brand.opacity(0.12), in: .rect(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body(15, weight: .semibold)).foregroundStyle(Color.appForeground)
                    Text(subtitle).font(.body(12)).foregroundStyle(Color.mutedForeground).lineLimit(2)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").foregroundStyle(Color.mutedForeground)
            }
        }
    }

    private var goalRowSubtitle: String {
        if profile?.goalKcal != nil, profile?.goalProteinG != nil {
            let current = GoalProjection.current(
                weighIns: health.weighIns, waistSamples: health.waistSamples,
                kcalByDay: foodTotals.kcalByDay, healthTDEE: health.averageTDEE(),
                stepsByDay: health.stepsByDay,
                profile: profile)
            return "\(Fmt.int(current.kcal)) kcal · \(current.proteinG) g proteína al día"
        }
        return "Configura peso y grasa objetivo, medidas y recomendaciones"
    }
    private var labsRowSubtitle: String {
        guard let latest = labPanels.first else {
            return "Tus análisis de sangre: insulina, grasa visceral e hígado"
        }
        let flagged = latest.flagged.count
        return "Última: \(LabPanelHeader.shortDate(latest.date)) · "
            + (flagged == 0 ? "todo en rango" : "\(flagged) a vigilar")
    }
    private var dataExportRowSubtitle: String {
        guard let last = DataExporter.lastExportAt else { return "Exporta tu histórico para consultarlo y guardarlo" }
        return Date().timeIntervalSince(last) < 60 ? "Última copia: hace un momento" : "Última copia: \(Fmt.relative(last))"
    }
    private var cloudSyncRowSubtitle: String {
        let sync = CloudSync.shared
        guard sync.isSignedIn else { return "Copia de tus datos para consultarlos desde cualquier chat" }
        guard let last = sync.lastSyncAt else { return "Sin sincronizar todavía" }
        return Date().timeIntervalSince(last) < 60 ? "Sincronizado hace un momento" : "Sincronizado \(Fmt.relative(last))"
    }
    private var reminderRowSubtitle: String {
        let on = (settings.mondayReminderEnabled ? 1 : 0) + (settings.weighInReminderEnabled ? 1 : 0)
        return on == 0 ? "Desactivados" : "\(on) activo\(on == 1 ? "" : "s")"
    }

    // MARK: - Modales por grupo

    @ViewBuilder
    private func groupSheet(_ group: SettingsGroup) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Metrics.sectionSpacing) {
                    switch group {
                    case .goal:
                        WeightCompositionTile(
                            trend: health.compositionTrend(),
                            waist: WaistTrendMath.compute(samples: health.waistSamples),
                            onAdjust: { showGoalSheet = true },
                            onLogWaist: { showWaistLog = true })
                        CompositionHistoryCard(periods: health.compositionHistory)
                        goalDerivedGrid
                        goalSection
                        measurementsSection
                        recommendationsSection
                    case .reminders:
                        remindersSection
                    case .app:
                        goalCycleSection
                        appearanceSection
                        quickActionsSection
                        syncSection
                    case .keys:
                        apiKeysSection
                    }
                }
                .frame(maxWidth: Metrics.contentMaxWidth)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, Metrics.hPadding)
                .padding(.vertical, 20)
            }
            .screenBackground()
            .scrollDismissesKeyboard(.interactively)
            .keyboardDoneToolbar()
            .navigationTitle(group.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(group == .goal ? "Guardar" : "Listo") {
                        if group == .goal, !save() { return }
                        activeGroup = nil
                    }
                    .fontWeight(.semibold)
                }
            }
            .sheet(isPresented: $showGoalSheet) {
                GoalSheet(currentWeightKg: currentWeightKg, currentFatPct: currentFatPct,
                          workingFatPct: workingFatPct,
                          goalWeightKg: $goalWeightKg, goalFatPct: $goalFatPct,
                          goalDate: $goalDate, useOptimalDate: $useOptimalDate)
            }
            .sheet(item: $selectedRow) { row in
                if let g = goalTarget, let m = maintenance,
                   let w = currentWeightKg, let f = workingFatPct {
                    RecommendationDetail(row: row, goalTarget: g, bmr: m.bmr,
                                         leanMassKg: RecommendationsMath.leanMass(weightKg: w, fatPct: f),
                                         weightKg: w,
                                         maintenanceSource: m.source,
                                         dailyEnergy: dailyEnergy)
                }
            }
            .sheet(isPresented: $showWaistLog) {
                NavigationStack {
                    WaistLogView()
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Listo") { showWaistLog = false }
                            }
                        }
                }
            }
            .sheet(isPresented: $showBPLog) {
                NavigationStack {
                    BloodPressureLogView()
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Listo") { showBPLog = false }
                            }
                        }
                }
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack {
            Text(scope == .food ? "Ajustes de comida" : "Ajustes")
                .font(.display(34))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(Color.appForeground)
            Spacer()
            AppearanceButton()
        }
    }

    // MARK: - §12.1 Composición

    private var compositionSummary: some View {
        HStack(spacing: 12) {
            InfoCard(label: "Peso actual",
                     value: currentWeightKg.map { "\(Fmt.decimal($0, places: 2)) kg" } ?? Fmt.dash,
                     delta: weightDelta)
            InfoCard(label: "Grasa actual",
                     value: currentFatPct.map { "\(Fmt.decimal($0, places: 1))%" } ?? Fmt.dash,
                     valueColor: .fat, delta: fatDelta)
        }
    }

    /// Diferencia hasta el objetivo (dentro del modal de Objetivo).
    private var goalDerivedGrid: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                InfoCard(label: "Grasa a perder", value: fatToLoseKg.map { "\(Fmt.decimal($0, places: 1)) kg" } ?? Fmt.dash)
                InfoCard(label: "Masa magra a ganar", value: leanToGainKg.map { "\(Fmt.decimal($0, places: 1)) kg" } ?? Fmt.dash)
            }
            if let note = coherenceNote { warningNote(note) }
            if let note = leanRealismNote { warningNote(note) }
        }
    }

    /// Peso y grasa objetivo que no encajan entre sí (el modo solo mira el peso).
    private var coherenceNote: String? {
        guard let w = currentWeightKg, let f = workingFatPct,
              let issue = GoalCoherence.check(weightKg: w, fatPct: f, goalWeightKg: goalWeightKg,
                                              goalFatPct: Double(goalFatPct)) else { return nil }
        return GoalCoherence.message(issue, goalFatPct: goalFatPct)
    }

    /// La fecha se calcula con un ritmo de PESO seguro, pero la masa magra no se
    /// gana a ese ritmo: sin esto, la pantalla promete kilos de músculo en un
    /// plazo en el que no existen y hace parecer un fracaso lo que va bien.
    private var leanRealismNote: String? {
        guard let lean = leanToGainKg, lean >= 1 else { return nil }
        // ~0,25-0,5 kg de magro al mes en alguien ya entrenado; el extremo
        // optimista es el de principiante.
        let fastMonths = lean / 0.5
        let slowMonths = lean / 0.25
        var text = "Ganar \(Fmt.decimal(lean, places: 1)) kg de masa magra lleva del orden de \(Int(fastMonths.rounded()))-\(Int(slowMonths.rounded())) meses de entrenamiento constante, no lo que marque la fecha."
        if useOptimalDate {
            text += " La fecha «óptima» es el ritmo máximo de PESO sin engordar; el músculo no se gana tan rápido."
        }
        return text
    }

    private func warningNote(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.body(12)).foregroundStyle(Color.carbs)
            Text(text).font(.body(11)).foregroundStyle(Color.mutedForeground)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.carbs.opacity(0.10), in: .rect(cornerRadius: Radius.base))
    }

    private var weightDelta: InfoCard.Delta? {
        guard let w = currentWeightKg, let prev = previousWeighInWeight else { return nil }
        let diff = w - prev
        let approaches = abs(w - goalWeightKg) < abs(prev - goalWeightKg)
        return .init(text: "\(Fmt.signed(diff, places: 1)) kg", value: diff, approaches: approaches)
    }

    private var fatDelta: InfoCard.Delta? {
        guard let f = currentFatPct, let prev = previousWeighInFat else { return nil }
        let diff = f - prev
        let approaches = abs(f - Double(goalFatPct)) < abs(prev - Double(goalFatPct))
        return .init(text: "\(Fmt.signed(diff, places: 1)) %", value: diff, approaches: approaches)
    }

    // MARK: - §12.2 Objetivo

    private var goalSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader("Objetivo") {
                Button { showGoalSheet = true } label: {
                    Label("Editar", systemImage: "pencil")
                        .font(.body(13, weight: .medium))
                        .foregroundStyle(Color.brandText)
                }
                .buttonStyle(.plain)
            }
            Button { showGoalSheet = true } label: {
                Card {
                    HStack(alignment: .top, spacing: 8) {
                        goalCol("Peso obj.", "\(Fmt.decimal(goalWeightKg, places: 1)) kg",
                                sub: currentWeightKg.map { "actual \(Fmt.decimal($0, places: 2))" } ?? "")
                        goalCol("Grasa obj.", "\(goalFatPct)%",
                                sub: workingFatPct.map { "actual \(Fmt.decimal($0, places: 1))%" } ?? "")
                        goalCol("Fecha", fechaValue, sub: fechaSub)
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }

    private var fechaValue: String {
        goalMode == .recomp ? Fmt.dash : Fmt.shortDate(effectiveGoalDate)
    }
    private var fechaSub: String {
        if goalMode == .recomp { return "recomp" }
        return useOptimalDate ? "óptima" : "fijada"
    }

    private func goalCol(_ label: String, _ value: String, sub: String) -> some View {
        VStack(spacing: 4) {
            Text(label.uppercased())
                .font(.body(10, weight: .medium))
                .foregroundStyle(Color.mutedForeground)
            Text(value)
                .font(.display(18))
                .monospacedDigit()
                .foregroundStyle(Color.appForeground)
            Text(sub)
                .font(.body(10))
                .foregroundStyle(Color.mutedForeground)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - §12.3 Recomendaciones

    // MARK: - Medidas corporales (%grasa Navy, 2ª opinión de la BIA)

    private var measurementsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader("Medidas corporales")
            Card {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Segunda estimación de %grasa (Navy) e índices de riesgo. Mide el cuello bajo la nuez, la cintura en el ombligo y la cadera por su parte más ancha.")
                        .font(.body(12)).foregroundStyle(Color.mutedForeground)
                    measureField("Altura", text: $heightText, placeholder: "175")
                    Divider().overlay(Color.hairline)
                    measureField("Cuello", text: $neckText, placeholder: "38")
                    Divider().overlay(Color.hairline)
                    measureField("Cadera", text: $hipText, placeholder: "95")
                    Divider().overlay(Color.hairline)
                    // Cintura: se registra en Salud (mismo historial que la tarjeta de tendencia).
                    Button { showWaistLog = true } label: {
                        HStack(spacing: 8) {
                            Text("Cintura").font(.body(14)).foregroundStyle(Color.appForeground)
                            Spacer()
                            Text(latestWaistCm.map { "\(Fmt.decimal($0, places: 1)) cm" } ?? "sin registro")
                                .font(.body(15)).monospacedDigit()
                                .foregroundStyle(latestWaistCm == nil ? Color.mutedForeground : Color.appForeground)
                            Image(systemName: "plus.circle.fill")
                                .font(.body(20))
                                .foregroundStyle(Color.brand)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if let whtr = WaistToHeight.ratio(waistCm: latestWaistCm, heightCm: heightCmValue) {
                        Divider().overlay(Color.hairline)
                        whtrRow(whtr)
                    }
                    if let whr = WaistToHip.ratio(waistCm: latestWaistCm, hipCm: hipCmValue) {
                        Divider().overlay(Color.hairline)
                        whrRow(whr)
                    }
                    Divider().overlay(Color.hairline)
                    // Tensión arterial: se registra en Salud (tensiómetro).
                    Button { showBPLog = true } label: {
                        HStack(spacing: 8) {
                            Text("Tensión arterial").font(.body(14)).foregroundStyle(Color.appForeground)
                            Spacer()
                            if let bp = latestBP {
                                let cat = BloodPressure.category(systolic: bp.systolic, diastolic: bp.diastolic)
                                Text("\(bp.systolic)/\(bp.diastolic)").font(.body(15, weight: .medium)).monospacedDigit()
                                    .foregroundStyle(BloodPressureLogView.color(cat))
                            } else {
                                Text("sin registro").font(.body(15)).foregroundStyle(Color.mutedForeground)
                            }
                            Image(systemName: "plus.circle.fill").font(.body(20)).foregroundStyle(Color.brand)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Divider().overlay(Color.hairline)
                    if let navy = navyFatPct {
                        HStack {
                            Text("%Grasa Navy").font(.body(14)).foregroundStyle(Color.appForeground)
                            Spacer()
                            Text("\(Fmt.decimal(navy, places: 1)) %")
                                .font(.body(15, weight: .semibold)).monospacedDigit()
                                .foregroundStyle(Color.brandText)
                        }
                        if let bia = currentFatPct, let work = workingFatPct {
                            Text("Báscula (BIA): \(Fmt.decimal(bia, places: 1)) %. Para los cálculos uso la media de ambas: **\(Fmt.decimal(work, places: 1)) %**.")
                                .font(.body(11)).foregroundStyle(Color.mutedForeground)
                        }
                    } else {
                        Text("Añade altura, cuello y al menos un registro de cintura (botón +) para calcularlo.")
                            .font(.body(11)).foregroundStyle(Color.mutedForeground)
                    }
                }
            }
        }
    }

    /// Fila del ratio cintura/altura con color e interpretación (proxy de grasa
    /// visceral; la métrica más relevante para un perfil skinny-fat).
    @ViewBuilder
    private func whtrRow(_ whtr: Double) -> some View {
        let zone = WaistToHeight.zone(whtr)
        let color: Color = switch zone {
            case .healthy: .protein   // verde-azulado de la app
            case .caution: .carbs     // ámbar
            case .high: .destructive
        }
        let label: String = switch zone {
            case .healthy: "buena zona"
            case .caution: "vigilar"
            case .high: "riesgo alto"
        }
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text("Cintura / altura").font(.body(14)).foregroundStyle(Color.appForeground)
                Spacer()
                Text(Fmt.decimal(whtr, places: 2))
                    .font(.body(15, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(color)
                Text("· \(label)").font(.body(12)).foregroundStyle(color)
            }
            if let h = heightCmValue {
                Text("Meta 0,45 (cintura ≈ \(Fmt.decimal(WaistToHeight.targetWaistCm(heightCm: h), places: 0)) cm) · alerta 0,50. Proxy de grasa abdominal.")
                    .font(.body(11)).foregroundStyle(Color.mutedForeground)
            }
        }
    }

    /// Fila del índice cintura/cadera (patrón androide de grasa).
    @ViewBuilder
    private func whrRow(_ whr: Double) -> some View {
        let zone = WaistToHip.zone(whr)
        let color: Color = switch zone {
            case .healthy: .protein
            case .caution: .carbs
            case .high: .destructive
        }
        let label: String = switch zone {
            case .healthy: "buena zona"
            case .caution: "riesgo aumentado"
            case .high: "riesgo alto"
        }
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text("Cintura / cadera").font(.body(14)).foregroundStyle(Color.appForeground)
                Spacer()
                Text(Fmt.decimal(whr, places: 2))
                    .font(.body(15, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(color)
                Text("· \(label)").font(.body(12)).foregroundStyle(color)
            }
            Text("Alerta en hombres ≥ 0,90. Refleja el patrón androide (grasa en la cintura).")
                .font(.body(11)).foregroundStyle(Color.mutedForeground)
        }
    }

    private func measureField(_ label: String, text: Binding<String>, placeholder: String) -> some View {
        HStack {
            Text(label).font(.body(14)).foregroundStyle(Color.appForeground)
            Spacer()
            TextField(placeholder, text: text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .frame(width: 70)
                .font(.body(15)).monospacedDigit()
                .foregroundStyle(Color.appForeground)
            Text("cm").font(.body(13)).foregroundStyle(Color.mutedForeground)
        }
    }

    /// Explica la corrección por cambio de pasos: el mantenimiento es una media de
    /// 4 semanas y sin ella un salto de pasos se vuelve un déficit involuntario.
    @ViewBuilder
    private func stepShiftNote(_ m: MaintenanceResolution) -> some View {
        if let shift = m.stepShift {
            Text(shift.kcal > 0
                 ? "Andas más que antes: \(Fmt.int(shift.recentAvgSteps)) pasos/día esta semana frente a \(Fmt.int(shift.baselineAvgSteps)) de media en la ventana. El mantenimiento suma \(Fmt.signedInt(shift.kcal)) kcal desde ya, sin esperar 4 semanas: así el paseo extra no se convierte en un déficit que se coma músculo."
                 : "Andas menos que antes: \(Fmt.int(shift.recentAvgSteps)) pasos/día esta semana frente a \(Fmt.int(shift.baselineAvgSteps)) de media en la ventana. El mantenimiento resta \(Fmt.int(-shift.kcal)) kcal para no comer por encima del gasto.")
                .font(.body(12))
                .foregroundStyle(Color.mutedForeground)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var recommendationsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader("Recomendaciones")
            if let g = goalTarget, let m = maintenance {
                Text("Calculadas ahora con \(m.source.label) · el objetivo guardado se revisa semanalmente")
                    .font(.body(12))
                    .foregroundStyle(Color.mutedForeground)

                Card(padding: 0) {
                    VStack(spacing: 0) {
                        recRow(.bmr, "Metabolismo basal (BMR)", "Katch-McArdle · usando tu masa magra estimada", "\(Fmt.int(m.bmr)) kcal")
                        sep
                        recRow(.tdee, "Gasto total diario (TDEE)",
                               "Estimado con \(m.source.label)",
                               "\(Fmt.int(m.kcal)) kcal")
                        sep
                        recRow(.balance, "Balance diario", balanceSubtitle(g), balanceDisplayValue(g))
                        sep
                        recRow(.kcal, "Calorías objetivo/día", nil, "\(Fmt.int(g.kcal)) kcal", highlight: true)
                        sep
                        recRow(.protein, "Proteína objetivo/día", "2 g por kg de peso corporal", "\(g.proteinG) g", highlight: true)
                        sep
                        recRow(.time, "Tiempo para el peso",
                               g.weeksNeeded != nil
                                 ? "al ritmo que se aplica (\(Fmt.decimal(abs(g.targetRateKgPerWeek), places: 2)) kg/sem)"
                                 : "en recomposición no aplica",
                               weeksLabel(g))
                    }
                }
                if let a = m.adaptive {
                    Text(a.shortWindowWeight.map { short in
                        "Mantenimiento adaptativo ≈ \(Fmt.int(a.maintenanceKcal)) kcal: mezcla las últimas 4 semanas (\(Int((short * 100).rounded())) %) y las últimas 12 (\(Int(((1 - short) * 100).rounded())) %), cada una según lo fiable que es. Ingesta media \(Fmt.int(a.avgIntakeKcal)) kcal y tendencia de peso \(Fmt.signed(a.weeklyWeightChangeKg)) kg/sem."
                    } ?? "Mantenimiento adaptativo ≈ \(Fmt.int(a.maintenanceKcal)) kcal, con \(a.loggedDays - a.partialDaysIgnored) días completos de ingesta en \(a.windowDays / 7) semanas (media \(Fmt.int(a.avgIntakeKcal)) kcal) y tendencia de peso \(Fmt.signed(a.weeklyWeightChangeKg)) kg/sem." + (a.windowDays > AdaptiveMaintenance.windowDays ? " Usa 12 semanas porque en las últimas 4 faltan días o pesajes: reacciona más despacio." : ""))
                        .font(.body(12))
                        .foregroundStyle(Color.brandText)
                    if a.nonFatGainIgnored {
                        Text("Tu peso sube pero la cintura baja: esa subida es agua y masa magra, no grasa, así que no se ha restado del mantenimiento. Si lo hiciera, te daría de comer por debajo de lo que gastas.")
                            .font(.body(12))
                            .foregroundStyle(Color.mutedForeground)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if a.partialDaysIgnored > 0 {
                        Text("\(a.partialDaysIgnored) \(a.partialDaysIgnored == 1 ? "día" : "días") con menos del \(Int(AdaptiveMaintenance.partialDayFraction * 100)) % de tu ingesta habitual no \(a.partialDaysIgnored == 1 ? "entra" : "entran") en la media: parecen registrados a medias. Si de verdad comiste tan poco, la media queda algo alta.")
                            .font(.body(12))
                            .foregroundStyle(Color.mutedForeground)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    stepShiftNote(m)
                    if m.raisedToFloor {
                        Text("Ojo: el cálculo daba \(Fmt.int(a.maintenanceKcal)) kcal, un gasto de alguien en reposo casi absoluto (PAL \(Fmt.decimal(Double(a.maintenanceKcal) / Double(max(1, m.bmr)), places: 2))). Se ha subido al mínimo plausible (\(Fmt.int(m.floorKcal)) kcal = BMR × \(Fmt.decimal(MaintenanceResolver.minPAL, places: 1))). Suele significar que se registra menos comida de la que se come: pesa las raciones unos días y compruébalo.")
                            .font(.body(12))
                            .foregroundStyle(Color.destructive)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    stepShiftNote(m)
                    let coverage = AdaptiveMaintenance.coverage(kcalByDay: foodTotals.kcalByDay)
                    Text("TDEE provisional de Salud. El adaptativo se activará con \(AdaptiveMaintenance.minLoggedDays) días con comida en 4 semanas (≥\(Int(AdaptiveMaintenance.minCompleteness * 100))% de cobertura) y \(AdaptiveMaintenance.minWeighIns) pesajes, o con \(AdaptiveMaintenance.Window.long.minLoggedDays) días y \(AdaptiveMaintenance.Window.long.minWeighIns) pesajes en 12 semanas. Ahora, en 4 semanas: \(coverage.loggedDays)/\(AdaptiveMaintenance.minLoggedDays) días · \(Int((coverage.completeness * 100).rounded()))% de cobertura.")
                        .font(.body(12))
                        .foregroundStyle(Color.mutedForeground)
                    if let rejected = rawAdaptive, rejected.maintenanceKcal < m.bmr {
                        Text("Estimador adaptativo descartado: daba \(Fmt.int(rejected.maintenanceKcal)) kcal, por debajo de tu BMR (\(Fmt.int(m.bmr)) kcal).")
                            .font(.body(12))
                            .foregroundStyle(Color.destructive)
                    }
                }
                Text(g.reason)
                    .font(.body(12))
                    .foregroundStyle(g.waistTrimmed ? Color.destructive
                                     : (g.dateCapped ? Color.carbs : Color.mutedForeground))
                surplusLine(g)
                Button { applyRecommendedGoal() } label: {
                    Text("Guardar este objetivo")
                }
                .buttonStyle(SecondaryButtonStyle())
                Text("Toca cualquier fila para ver su fórmula con tus datos.")
                    .font(.body(12))
                    .foregroundStyle(Color.mutedForeground)
            } else {
                Text(recEmptyMessage)
                    .font(.body(13))
                    .foregroundStyle(Color.mutedForeground)
            }
            // Fuera del if: un fallo al guardar se ve aunque aún no haya recomendación.
            if let saveMessage {
                Text(saveMessage)
                    .font(.body(12))
                    .foregroundStyle(saveMessage.hasPrefix("No se pudo") ? Color.destructive : Color.brandText)
            }
        }
    }

    /// Semanas al ritmo que se aplica de verdad, no al que pediría la fecha.
    private func weeksLabel(_ g: GoalTarget) -> String {
        if let w = g.weeksNeeded { return "\(Int(w.rounded())) semanas" }
        return Fmt.dash
    }

    private var recEmptyMessage: String {
        if currentWeightKg == nil || currentFatPct == nil {
            return "Registra tu peso y % de grasa en Salud para calcular tus recomendaciones."
        }
        return "Necesito más datos para tu gasto real: registra tus comidas unos días y pésate con regularidad (o sincroniza tu actividad desde el iPhone)."
    }

    private var sep: some View { Divider().overlay(Color.hairline).padding(.leading, 16) }

    /// % de superávit/déficit del objetivo respecto al mantenimiento real, con el
    /// contexto del 15% recomendado para ganancia limpia.
    @ViewBuilder
    private func surplusLine(_ g: GoalTarget) -> some View {
        let pctStr = String(format: "%+.0f%%", g.surplusPct)
        switch g.mode {
        case .bulk:
            let within = g.surplusPct <= Double(Int(AdaptiveGoal.maxCleanSurplusPct * 100)) + 0.5
            Text("Superávit: \(pctStr) sobre tu mantenimiento" +
                 (within ? " · dentro del \(Int(AdaptiveGoal.maxCleanSurplusPct * 100))% para ganancia limpia ✓"
                         : " · supera el \(Int(AdaptiveGoal.maxCleanSurplusPct * 100))% recomendado"))
                .font(.body(12))
                .foregroundStyle(within ? Color.brandText : Color.destructive)
        case .cut:
            Text("Déficit: \(pctStr) de tu mantenimiento")
                .font(.body(12))
                .foregroundStyle(Color.brandText)
        case .recomp:
            Text("Mantenimiento (0% de superávit)")
                .font(.body(12))
                .foregroundStyle(Color.mutedForeground)
        }
    }

    private func balanceSubtitle(_ g: GoalTarget) -> String {
        switch g.mode {
        case .bulk, .cut: return "Ritmo objetivo \(Fmt.signed(g.targetRateKgPerWeek)) kg/sem"
        case .recomp: return "Mantenimiento + proteína alta"
        }
    }
    private func balanceDisplayValue(_ g: GoalTarget) -> String {
        g.mode == .recomp ? "Mantenimiento" : Fmt.signedInt(g.balanceKcal) + " kcal"
    }

    private func recRow(_ row: RecRow, _ title: String, _ sub: String?, _ value: String, highlight: Bool = false) -> some View {
        Button { selectedRow = row } label: {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Text(title)
                            .font(.body(15, weight: highlight ? .semibold : .regular))
                            .foregroundStyle(highlight ? Color.brandText : Color.appForeground)
                        Image(systemName: "info.circle")
                            .font(.body(12))
                            .foregroundStyle(Color.mutedForeground)
                    }
                    if let sub {
                        Text(sub).font(.body(12)).foregroundStyle(Color.mutedForeground)
                    }
                }
                Spacer(minLength: 8)
                Text(value)
                    .font(.body(15, weight: highlight ? .bold : .medium))
                    .monospacedDigit()
                    .foregroundStyle(highlight ? Color.brandText : Color.appForeground)
            }
            .padding(16)
            .background(highlight ? Color.brand.opacity(0.08) : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }


    // MARK: - §12.6 API Keys

    private var apiKeysSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader("API Keys")
            keyField("Anthropic API key", text: $anthropicKey, key: .anthropic, help: "IA principal (Claude Haiku 5.5) · platform.claude.com")
            keyField("Gemini API key", text: $geminiKey, key: .gemini, help: "Respaldo si Claude falla · aistudio.google.com")
            keyField("USDA API key", text: $usdaKey, key: .usda, help: "api.data.gov")
        }
    }

    private func keyField(_ label: String, text: Binding<String>, key: KeychainStore.Key, help: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.body(14, weight: .medium)).foregroundStyle(Color.appForeground)
            SecureField("••••••••", text: text)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .padding(12)
                .background(Color.card, in: .rect(cornerRadius: Radius.base))
                .overlay(RoundedRectangle(cornerRadius: Radius.base).strokeBorder(Color.hairline))
                // Persistir al instante en Keychain (no requiere "Guardar ajustes").
                .onChange(of: text.wrappedValue) { _, newValue in KeychainStore.set(newValue, for: key) }
            Text(help).font(.body(11)).foregroundStyle(Color.mutedForeground)
        }
    }

    // MARK: - Acciones rápidas (icono)

    private var quickActionsSection: some View {
        @Bindable var settings = settings
        return VStack(alignment: .leading, spacing: 12) {
            SectionHeader("Acciones rápidas")
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Comidas del menú al mantener pulsado el icono")
                        .font(.body(14, weight: .medium))
                        .foregroundStyle(Color.appForeground)
                    Picker("Modo", selection: $settings.quickActionMode) {
                        ForEach(QuickActionMode.allCases) { m in Text(m.label).tag(m) }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: settings.quickActionMode) { _, mode in
                        QuickActionsUpdater.refresh(context: context, mode: mode)
                    }
                    Text("Mantén pulsado el icono de la app para registrar una comida guardada al instante (máx. 4). «Marcadas» usa las que señales con ⭐ en Comidas guardadas.")
                        .font(.body(11))
                        .foregroundStyle(Color.mutedForeground)
                }
            }
        }
    }

    // MARK: - Sincronización con Salud

    private var syncSection: some View {
        @Bindable var settings = settings
        return VStack(alignment: .leading, spacing: 12) {
            SectionHeader("Sincronización")
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Actualización automática")
                        .font(.body(14, weight: .medium))
                        .foregroundStyle(Color.appForeground)
                    Picker("Intervalo", selection: $settings.syncInterval) {
                        ForEach(SyncInterval.allCases) { i in Text(i.label).tag(i) }
                    }
                    .pickerStyle(.segmented)
                    Text("Con la app abierta se refresca al intervalo elegido y siempre que vuelves a ella. También puedes **deslizar hacia abajo en Hoy** para forzar la sincronización. En segundo plano, Salud limita los avisos a ~1 vez por hora (energía y pasos).")
                        .font(.body(11))
                        .foregroundStyle(Color.mutedForeground)
                }
            }
        }
    }

    // MARK: - Recordatorios

    private var remindersSection: some View {
        @Bindable var settings = settings
        return VStack(alignment: .leading, spacing: 12) {
            SectionHeader("Recordatorios")
            Card {
                VStack(alignment: .leading, spacing: 14) {
                    Toggle(isOn: $settings.weighInReminderEnabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Pesaje diario")
                                .font(.body(14, weight: .medium))
                                .foregroundStyle(Color.appForeground)
                            Text("Cada mañana, salvo si ya te has pesado. Con pesajes diarios el objetivo se ajusta a tu gasto real.")
                                .font(.body(11))
                                .foregroundStyle(Color.mutedForeground)
                        }
                    }
                    .tint(Color.brandText)
                    if settings.weighInReminderEnabled {
                        DatePicker("Hora", selection: $settings.weighInReminderTime, displayedComponents: .hourAndMinute)
                            .font(.body(14))
                            .foregroundStyle(Color.appForeground)
                    }

                    Divider().overlay(Color.hairline)

                    Toggle(isOn: $settings.mondayReminderEnabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(settings.weighInReminderEnabled
                                 ? "Cintura (\(settings.goalUpdateDayName.lowercased()))"
                                 : "Pesaje y cintura (\(settings.goalUpdateDayName.lowercased()))")
                                .font(.body(14, weight: .medium))
                                .foregroundStyle(Color.appForeground)
                            Text(settings.weighInReminderEnabled
                                 ? "Cada \(settings.goalUpdateDayName.lowercased()): mide tu cintura; ese día se recalcula tu objetivo."
                                 : "Cada \(settings.goalUpdateDayName.lowercased()): pésate y mide tu cintura; ese día se recalcula tu objetivo.")
                                .font(.body(11))
                                .foregroundStyle(Color.mutedForeground)
                        }
                    }
                    .tint(Color.brandText)
                    if settings.mondayReminderEnabled {
                        DatePicker("Hora", selection: $settings.mondayReminderTime, displayedComponents: .hourAndMinute)
                            .font(.body(14))
                            .foregroundStyle(Color.appForeground)
                    }
                }
            }
        }
        .onChange(of: settings.mondayReminderEnabled) { rescheduleReminders() }
        .onChange(of: settings.mondayReminderTime) { rescheduleReminders() }
        .onChange(of: settings.weighInReminderEnabled) { rescheduleReminders() }
        .onChange(of: settings.weighInReminderTime) { rescheduleReminders() }
    }

    private func rescheduleReminders() {
        Task { await NotificationManager.reschedule(settings, lastWeighIn: health.latestWeighIn?.date) }
    }

    // MARK: - Ciclo del objetivo semanal

    private var goalCycleSection: some View {
        @Bindable var settings = settings
        return VStack(alignment: .leading, spacing: 12) {
            SectionHeader("Objetivo semanal")
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Día de recálculo")
                            .font(.body(14, weight: .medium))
                            .foregroundStyle(Color.appForeground)
                        Spacer()
                        Picker("Día", selection: $settings.goalUpdateWeekday) {
                            ForEach([2, 3, 4, 5, 6, 7, 1], id: \.self) { wd in
                                Text(AppSettings.weekdayNames[wd] ?? "").tag(wd)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(Color.brandText)
                    }
                    .onChange(of: settings.goalUpdateWeekday) { rescheduleReminders() }
                    Text("El objetivo se recalcula solo la primera vez que abras la app ese día (ideal: el día que te pesas y haces la compra). El recordatorio de pesaje y cintura sigue este mismo día.")
                        .font(.body(11))
                        .foregroundStyle(Color.mutedForeground)
                }
            }
        }
    }

    // MARK: - §12.7 Apariencia

    private var appearanceSection: some View {
        @Bindable var settings = settings
        return VStack(alignment: .leading, spacing: 12) {
            SectionHeader("Apariencia")
            Card {
                Picker("Apariencia", selection: $settings.appearance) {
                    ForEach(AppAppearance.allCases) { a in Text(a.label).tag(a) }
                }
                .pickerStyle(.segmented)
            }
        }
    }

    // MARK: - Carga / guardado

    private func loadForm() {
        guard !loaded else { return }
        loaded = true
        if let p = profile {
            if let w = p.goalWeightKg { goalWeightKg = w }
            if let f = p.goalBodyFatPct { goalFatPct = f }
            if let d = p.goalDate { goalDate = d; useOptimalDate = false } else if p.goalsUpdatedAt != nil { useOptimalDate = true }
            heightText = p.heightCm.map { String(format: "%g", $0) } ?? ""
            neckText = p.neckCm.map { String(format: "%g", $0) } ?? ""
            hipText = p.hipCm.map { String(format: "%g", $0) } ?? ""
        }
        anthropicKey = KeychainStore.get(.anthropic) ?? ""
        geminiKey = KeychainStore.get(.gemini) ?? ""
        usdaKey = KeychainStore.get(.usda) ?? ""
    }

    /// false si SwiftData no pudo guardar (el mensaje de error queda en pantalla).
    private func save() -> Bool {
        saveMessage = nil

        let target = profile ?? {
            let p = UserProfile(); context.insert(p); return p
        }()
        target.goalWeightKg = (goalWeightKg * 100).rounded() / 100
        target.goalBodyFatPct = goalFatPct
        target.goalDate = useOptimalDate ? nil : goalDate
        target.heightCm = heightCmValue
        target.neckCm = neckCmValue
        target.hipCm = hipCmValue
        // goalsUpdatedAt solo se toca al recalcular recomendaciones (§12.8), lo que
        // requiere datos reales de peso/grasa/actividad.
        if let kcal = appliedKcal, let protein = appliedProtein {
            target.goalKcal = kcal
            target.goalProteinG = protein
            target.goalsUpdatedAt = Date()
        }

        do {
            try context.save()
            saveMessage = "Guardado correctamente."
            autoDismissSaveMessage()
            return true
        } catch {
            saveMessage = "No se pudo guardar: \(String(error.localizedDescription.prefix(220)))"
            return false
        }
    }

    /// Oculta el mensaje de éxito tras ~2 s si no ha cambiado (los de error se quedan).
    private func autoDismissSaveMessage() {
        let msg = saveMessage
        Task {
            try? await Task.sleep(for: .seconds(2))
            if saveMessage == msg { saveMessage = nil }
        }
    }

    /// Aplica el objetivo recomendado (basado en tu gasto real) al perfil, sin tocar
    /// preferencias ni keys. El anillo de Hoy pasa a reflejarlo.
    private func applyRecommendedGoal() {
        guard let kcal = appliedKcal, let protein = appliedProtein, save() else { return }
        saveMessage = "Objetivo actualizado: \(Fmt.int(kcal)) kcal · \(protein) g proteína."
        autoDismissSaveMessage()
    }

    // MARK: - Helpers

    private static var defaultGoalDate: Date {
        var c = DateComponents(); c.year = 2026; c.month = 9; c.day = 18
        return Calendar.current.date(from: c) ?? Date()
    }

    /// Energía diaria real (HealthKit) para la gráfica del TDEE. Vacío → estado vacío.
    private var dailyEnergy: [DayEnergy] {
        health.dailyEnergyLast(30).map { DayEnergy(date: $0.date, resting: $0.resting, active: $0.active) }
    }
}

// MARK: - InfoCard (§12.1)

struct InfoCard: View {
    struct Delta {
        var text: String
        var value: Double
        var approaches: Bool
    }

    let label: String
    let value: String
    var valueColor: Color = .appForeground
    var delta: Delta?

    var body: some View {
        Card(padding: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text(label.uppercased())
                    .font(.body(11, weight: .medium))
                    .tracking(0.5)
                    .foregroundStyle(Color.mutedForeground)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(value)
                        .font(.display(22))
                        .monospacedDigit()
                        .foregroundStyle(valueColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    if let delta {
                        Text(deltaText(delta))
                            .font(.body(12, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(deltaColor(delta))
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func deltaText(_ d: Delta) -> String {
        abs(d.value) < 0.05 ? "±0" : d.text
    }
    private func deltaColor(_ d: Delta) -> Color {
        abs(d.value) < 0.05 ? .mutedForeground : (d.approaches ? .brandText : .destructive)
    }
}

#Preview {
    let container = try! ModelContainer(
        for: UserProfile.self, FoodLog.self, SavedMeal.self, PantryItem.self,
        configurations: ModelConfiguration(isStoredInMemoryOnly: true)
    )
    return NavigationStack { SettingsView() }
        .environment(AppSettings())
        .environment(HealthMetricsStore())
        .environment(FoodTotalsStore(context: container.mainContext))
        .modelContainer(container)
}
