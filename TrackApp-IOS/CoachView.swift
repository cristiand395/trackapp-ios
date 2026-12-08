//
//  CoachView.swift
//  TrackApp-IOS
//
//  Pantalla "Coach" (§11): chat con historial efímero, burbujas usuario/coach,
//  indicador de escritura, barra de entrada glass y propuestas de actualización de
//  contexto (§11.3).
//

import SwiftUI
import SwiftData

struct CoachView: View {
    var domain: CoachDomain = .general
    /// Si se presenta como hoja, cierra el chat (muestra la X en la cabecera).
    var onClose: (() -> Void)? = nil

    @Environment(CoachHub.self) private var hub
    @Environment(\.modelContext) private var context
    @Environment(HealthMetricsStore.self) private var health
    @Environment(FoodTotalsStore.self) private var foodTotals
    @Query private var profiles: [UserProfile]
    @Query private var pantryItems: [PantryItem]
    @Query private var savedMeals: [SavedMeal]
    @Query(sort: \Workout.date, order: .reverse) private var workouts: [Workout]
    @Query private var exercises: [GymExercise]
    @Query(sort: \SkinDayLog.date, order: .reverse) private var skinLogs: [SkinDayLog]
    @Query(sort: \SkinRoutineStep.order) private var skinSteps: [SkinRoutineStep]
    @Query(sort: [SortDescriptor(\LabPanel.date, order: .reverse)]) private var labPanels: [LabPanel]

    @State private var threadWidth: CGFloat = 320
    @State private var showPantry = false
    @State private var recipeDraft: FoodDraft?
    @State private var analyzingRecipe = false
    /// Sesión de entreno a revisar antes de guardarla (texto con IA, manual o repetir).
    @State private var workoutDraft: WorkoutDraft?
    @State private var analyzingWorkout = false

    private var chat: CoachChat { hub.chat(for: domain) }
    private var profile: UserProfile? { profiles.first }
    private var maxBubbleWidth: CGFloat { threadWidth * 0.82 }

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, Metrics.hPadding)
                .padding(.top, 12)
                .padding(.bottom, 8)

            thread
        }
        .screenBackground()
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear { threadWidth = geo.size.width }
                    .onChange(of: geo.size.width) { _, w in threadWidth = w }
            }
        )
        // Sin barra "check" del teclado aquí: el botón de enviar y el deslizar hacia
        // abajo sobre la conversación ya cierran el teclado (evita solaparse con enviar).
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                suggestionChips
                CoachInputBar(isPending: chat.isPending, onSend: send)
            }
        }
        .sheet(isPresented: $showPantry) {
            NavigationStack {
                PantryView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Listo") { showPantry = false } }
                    }
            }
        }
        .sheet(item: $recipeDraft) { draft in
            NavigationStack {
                ScrollView {
                    FoodPreviewView(draft: draft, loggedAt: .now,
                                    onDiscard: { recipeDraft = nil },
                                    onSaved: { recipeDraft = nil })
                        .padding(.horizontal, Metrics.hPadding)
                        .padding(.vertical, 16)
                }
                .background(Color.appBackground)
                .scrollDismissesKeyboard(.interactively)
                .keyboardDoneToolbar()
                .navigationTitle("Revisar comida")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { recipeDraft = nil } }
                }
            }
        }
        .sheet(item: $workoutDraft) { draft in
            WorkoutPreviewSheet(draft: draft,
                                onSaved: {
                                    workoutDraft = nil
                                    chat.messages.append(CoachMessage(role: .assistant, text: "Guardado en tu historial de entreno."))
                                },
                                onDiscard: { workoutDraft = nil })
        }
        .overlay {
            if analyzingRecipe || analyzingWorkout {
                ProgressView(analyzingWorkout ? "Analizando entreno…" : "Analizando receta…")
                    .padding(20)
                    .background(.ultraThinMaterial, in: .rect(cornerRadius: 16))
            }
        }
    }

    // MARK: - Registrar receta sugerida

    /// Muestra el botón "Registrar como comida" bajo respuestas del coach que sean
    /// recetas (solo el coach de nutrición).
    private func canLogAsMeal(_ message: CoachMessage) -> Bool {
        guard domain == .nutrition else { return false }
        guard message.role == .assistant, !message.text.hasPrefix("Coach"), !message.text.hasPrefix("Hola") else { return false }
        let statusPrefixes = ["He preparado", "Guardado en tu", "Vale, no he cambiado", "🛒"]
        if statusPrefixes.contains(where: { message.text.hasPrefix($0) }) { return false }
        return message.text.count > 60 // respuestas sustanciales (recetas)
    }

    private func logRecipe(_ text: String) {
        guard !analyzingRecipe else { return }
        chat.errorMessage = nil
        analyzingRecipe = true
        Task {
            do {
                // Conserva los números que la receta declara (no re-estimar con USDA):
                // lo que promete el coach es lo que se registra.
                recipeDraft = try await MealAnalyzer.analyzeRecipe(text: text)
            } catch {
                chat.errorMessage = coachError(error)
            }
            analyzingRecipe = false
        }
    }

    // MARK: - Registrar entreno (coach de entreno)

    /// Bajo lo que escribes en el coach de entreno: convierte el texto en una sesión.
    private func canLogAsWorkout(_ message: CoachMessage) -> Bool {
        domain == .training && message.role == .user && message.text.count >= 8
    }

    private func logWorkout(_ text: String) {
        guard !analyzingWorkout else { return }
        guard let gemini = GeminiClient.fromKeychain() else {
            chat.errorMessage = GeminiError.missingKey.errorDescription
            return
        }
        chat.errorMessage = nil
        analyzingWorkout = true
        let known = GymExercise.promptList(exercises)
        Task {
            do {
                let parse = try await gemini.parseWorkout(text: text, knownExercises: known)
                workoutDraft = WorkoutDraft.fromParse(parse, context: context)
            } catch {
                chat.errorMessage = coachError(error)
            }
            analyzingWorkout = false
        }
    }

    /// Última sesión con series (las del reloj sin series no sirven para repetir).
    private var lastWorkout: Workout? {
        workouts.first { !($0.isFromWatch && $0.sets.isEmpty) }
    }

    // MARK: - Atajos (chips)

    private var suggestionChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                // Registrar va primero: es lo más usado en el coach de entreno.
                if domain == .training {
                    chip("Entreno manual", icon: "plus") { workoutDraft = WorkoutDraft(name: "Entreno", kind: .fuerza) }
                    if let last = lastWorkout {
                        chip("Repetir último", icon: "arrow.counterclockwise") {
                            workoutDraft = WorkoutDraft.repeating(last, context: context)
                        }
                    }
                }
                ForEach(Array(domain.suggestions.enumerated()), id: \.offset) { _, s in
                    chip(s.title, icon: s.icon) { send(s.prompt) }
                }
                if domain == .nutrition {
                    chip("Mi alimentación base", icon: "leaf.fill") { showPantry = true }
                }
            }
            .padding(.horizontal, Metrics.hPadding)
        }
    }

    private func chip(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                Text(title)
            }
            .font(.body(13, weight: .medium))
            .foregroundStyle(Color.brandText)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.brand.opacity(0.12), in: .capsule)
        }
        .buttonStyle(.plain)
        .disabled(chat.isPending)
    }

    // MARK: - Header (§11.1)

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: domain.icon)
                .font(.body(20, weight: .semibold))
                .foregroundStyle(Color.primaryForeground)
                .frame(width: 40, height: 40)
                .background(Color.brand, in: .rect(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 2) {
                Text(domain.title).font(.body(20, weight: .bold))
                    .foregroundStyle(Color.appForeground)
                Text("Basado en tus datos reales")
                    .font(.body(12))
                    .foregroundStyle(Color.mutedForeground)
            }
            Spacer()
            if let onClose {
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.body(26))
                        .foregroundStyle(Color.mutedForeground)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Cerrar")
            }
        }
    }

    // MARK: - Hilo

    private var thread: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(chat.messages) { message in
                        VStack(alignment: .leading, spacing: 6) {
                            MessageBubble(message: message, maxWidth: maxBubbleWidth)
                            if canLogAsMeal(message) {
                                Button { logRecipe(message.text) } label: {
                                    Label(analyzingRecipe ? "Analizando…" : "Registrar como comida",
                                          systemImage: "plus.circle.fill")
                                        .font(.body(13, weight: .medium))
                                        .foregroundStyle(Color.brandText)
                                }
                                .buttonStyle(.plain)
                                .disabled(analyzingRecipe)
                                .padding(.leading, 4)
                            }
                            if canLogAsWorkout(message) {
                                Button { logWorkout(message.text) } label: {
                                    Label(analyzingWorkout ? "Analizando…" : "Registrar como entreno",
                                          systemImage: "plus.circle.fill")
                                        .font(.body(13, weight: .medium))
                                        .foregroundStyle(Color.brandText)
                                }
                                .buttonStyle(.plain)
                                .disabled(analyzingWorkout)
                                .frame(maxWidth: .infinity, alignment: .trailing)
                                .padding(.trailing, 4)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .id(message.id)
                    }
                    if chat.isPending {
                        TypingIndicator()
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id("typing")
                    }
                    if let proposal = chat.proposal {
                        ProposalCard(
                            proposal: proposal,
                            onSave: { saveProposal(proposal) },
                            onDiscard: { discardProposal() }
                        )
                        .id("proposal")
                    }
                    if let error = chat.errorMessage {
                        Text(error)
                            .font(.body(12))
                            .foregroundStyle(Color.destructive)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                }
                .padding(.horizontal, Metrics.hPadding)
                .padding(.vertical, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: chat.messages.count) { _, _ in scrollToBottom(proxy) }
            .onChange(of: chat.isPending) { _, _ in scrollToBottom(proxy) }
            .onChange(of: chat.proposal) { _, _ in scrollToBottom(proxy) }
        }
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        withAnimation(.easeOut(duration: 0.25)) {
            if chat.proposal != nil { proxy.scrollTo("proposal", anchor: .bottom) }
            else if chat.isPending { proxy.scrollTo("typing", anchor: .bottom) }
            else if let last = chat.messages.last { proxy.scrollTo(last.id, anchor: .bottom) }
        }
    }

    // MARK: - Barra de entrada (§11.1)

    // MARK: - Envío

    /// Envía lo escrito en la barra o un mensaje predefinido (chips de atajo).
    private func send(_ raw: String) {
        let text = String(raw.trimmingCharacters(in: .whitespacesAndNewlines).prefix(2000))
        guard !text.isEmpty, !chat.isPending else { return }

        // Una propuesta pendiente se descarta al enviar otro mensaje (§11.3).
        chat.proposal = nil
        chat.errorMessage = nil
        chat.messages.append(CoachMessage(role: .user, text: text))

        guard let gemini = GeminiClient.fromKeychain() else {
            chat.messages.append(CoachMessage(role: .assistant, text: GeminiError.missingKey.errorDescription ?? "Falta la API key."))
            return
        }

        // El intent de contexto (personal/ciencia) solo en nutrición/general.
        if (domain == .nutrition || domain == .general), let doc = CoachIntent.detect(text) {
            handleContextIntent(doc, instruction: text, gemini: gemini)
        } else {
            chat.isPending = true
            let system = systemPrompt()
            let history = geminiHistory()
            Task {
                do {
                    let reply = try await gemini.chat(systemPrompt: system, messages: history)
                    chat.messages.append(CoachMessage(role: .assistant, text: reply))
                } catch {
                    chat.errorMessage = coachError(error)
                }
                chat.isPending = false
            }
        }
    }

    /// Prompt del sistema según el dominio (mismo motor, distinta experiencia y datos).
    private func systemPrompt() -> String {
        switch domain {
        case .nutrition:
            return CoachPrompt.system(
                health: health,
                eatenKcalToday: foodTotals.eatenKcalToday,
                eatenProteinToday: foodTotals.eatenProteinToday,
                eatenCarbsToday: foodTotals.eatenCarbsToday,
                eatenFatToday: foodTotals.eatenFatToday,
                eatenFiberToday: foodTotals.eatenFiberToday,
                pantry: pantryItems.map(\.name),
                staples: savedMeals.filter { $0.isStaple },
                profile: profile,
                labs: labsSummary())
        case .training:
            return CoachPrompt.training(health: health, profile: profile,
                                        workoutsSummary: workoutsSummary(),
                                        labs: labsSummary())
        case .sleep:
            return CoachPrompt.sleep(health: health, profile: profile, nightsSummary: sleepSummary(),
                                     workoutsSummary: workoutsSummary())
        case .skin:
            return CoachPrompt.skin(profile: profile,
                                    routineSummary: routineSummary(),
                                    skinSummary: skinSummary(),
                                    lifestyleSummary: lifestyleSummary())
        case .general:
            return CoachPrompt.general(
                health: health, profile: profile,
                eatenKcalToday: foodTotals.eatenKcalToday,
                goalKcal: profile?.goalKcal,
                workoutsSummary: workoutsSummary(),
                skinSummary: skinSummary(),
                labs: labsSummary())
        }
    }

    /// Última analítica con sus índices y lo pendiente de pedir.
    private func labsSummary() -> String {
        guard let latest = labPanels.first else { return "" }
        let body = latest.body(profileHeightCm: profile?.heightCm,
                               waistSamples: health.waistSamples, weighIns: health.weighInHistory)
        return LabSummary.coachText(
            date: latest.date, source: latest.source, fasting: latest.fasting,
            trainedWithin72h: latest.trainedWithin72h, note: latest.note,
            results: latest.results, indices: latest.indices(body),
            plan: labPanels.nextDrawPlan())
    }

    private func workoutsSummary() -> String {
        workouts.prefix(8).map { w in
            let sets = w.sets.filter { !$0.isWarmup }
            let exs = Dictionary(grouping: sets, by: { $0.exerciseName })
                .map { name, s -> String in
                    let best = s.compactMap { $0.weightKg }.max()
                    return best != nil ? "\(name) \(Fmt.decimal(best!))kg×\(s.count)" : "\(name) ×\(s.count)"
                }.prefix(6).joined(separator: ", ")
            return "· \(Fmt.shortDate(w.date)) \(w.kind.label): \(exs.isEmpty ? "\(w.durationMin ?? 0) min" : exs)"
        }.joined(separator: "\n")
    }

    private func routineSummary() -> String {
        let sorted = skinSteps.filter { $0.enabled }.sorted {
            ($0.zone.rawValue, $0.time.rawValue, $0.order) < ($1.zone.rawValue, $1.time.rawValue, $1.order)
        }
        return sorted.map { s in
            var line = "[\(s.zone.label) · \(s.time.label)] \(s.order + 1). \(s.stepName): \(s.product)"
            if let a = s.activeIngredient { line += " (\(a))" }
            line += " — \(s.cadence.label)\(s.spotOnly ? ", solo lesiones" : "")"
            let alts = s.options.filter { $0.priority > 1 }.map(\.name)
            if !alts.isEmpty { line += " · alternativas: \(alts.joined(separator: ", "))" }
            if let n = s.note { line += "\n   nota: \(n)" }
            return line
        }.joined(separator: "\n")
    }

    private func skinSummary() -> String {
        let recent = Array(skinLogs.prefix(14))
        guard !recent.isEmpty else { return "" }
        let tones = recent.compactMap { $0.tone }
        let irr = recent.compactMap { $0.irritation }.filter { $0 >= 4 }.count
        let spfDays = recent.filter { $0.sunscreenApplied }.count
        let lesions = recent.compactMap { $0.activeLesions }
        var parts: [String] = []
        if !tones.isEmpty { parts.append("tono medio autopercibido \(Fmt.decimal(Double(tones.reduce(0,+)) / Double(tones.count), places: 1))/5") }
        parts.append("SPF \(spfDays)/\(recent.count) días")
        if irr > 0 { parts.append("\(irr) días con irritación alta") }
        if let l = lesions.last, let f = lesions.first { parts.append("acné activo hoy≈\(l) (hace \(recent.count) días≈\(f))") }
        return parts.joined(separator: " · ")
    }

    /// Últimas 14 noches con lo de antes de dormir, y los patrones de las últimas 60.
    private func sleepSummary() -> String {
        let nights = health.sleepNights.filter { $0.day <= DayKey.string(.now) }.suffix(SleepView.patternNights)
        guard let from = nights.first?.bedtime.addingTimeInterval(-16 * 3600) else { return "" }
        let inputs = SleepInputs(
            meals: (try? context.fetch(FetchDescriptor<FoodLog>(predicate: #Predicate { $0.loggedAt >= from }))) ?? [],
            intakes: (try? context.fetch(FetchDescriptor<SupplementIntake>(predicate: #Predicate { $0.takenAt >= from }))) ?? [],
            supplements: (try? context.fetch(FetchDescriptor<Supplement>())) ?? [],
            workouts: workouts.filter { $0.date >= from })
        let samples = nights.map { n in
            SleepPatternFinder.Sample(night: n, score: SleepScoring.score(n, previous: health.sleepNights).total,
                                      factors: inputs.factors(before: n.bedtime))
        }

        let lines = samples.suffix(14).map { s -> String in
            let n = s.night, f = s.factors
            var line = "· \(n.day): \(s.score)/100, \(Fmt.time(n.bedtime))–\(Fmt.time(n.wakeTime)), dormido \(Fmt.sleep(minutes: n.asleepMin))"
            if n.hasStages { line += " (REM \(n.remMin), ligero \(n.coreMin), profundo \(n.deepMin) min)" }
            if let awake = n.awakeMin, let count = n.awakenings { line += ", \(count) despertares (\(awake) min)" }
            if let v = health.nightVitals[n.day] {
                let vitals = [v.hrvMs.map { "VFC \(Fmt.decimal($0, places: 0)) ms" },
                              v.heartRateAvg.map { "pulso \(Fmt.decimal($0, places: 0)) lpm" },
                              v.respiratoryRate.map { "resp. \(Fmt.decimal($0)) rpm" },
                              v.wristTempC.map { "temp. muñeca \(Fmt.decimal($0, places: 2)) °C" }].compactMap { $0 }
                if !vitals.isEmpty { line += "; " + vitals.joined(separator: ", ") }
            }
            guard inputs.hasMeals(before: n.bedtime) else { return line + "; sin comidas apuntadas" }
            var before = [f.dinner.map { "cena \(Fmt.time($0.time)) \($0.kcal) kcal (\($0.gapMin) min antes)" } ?? "sin cena"]
            if f.dairy { before.append("lácteos") }
            if let c = f.caffeine { before.append("cafeína \(c.gapMin) min antes") }
            if !f.supplements.isEmpty { before.append(f.supplements.map(\.name).joined(separator: "+")) }
            if let w = f.workout { before.append("entreno \(w.name) (acabó \(w.gapMin) min antes)") }
            return line + "; antes: " + before.joined(separator: ", ")
        }

        let patterns = SleepPatternFinder.patterns(samples.filter { inputs.hasMeals(before: $0.night.bedtime) })
            .filter(\.enoughNights)
            .map { "· \(SleepPatternsCard.text($0.kind).title): \(Fmt.decimal($0.withScore, places: 0)) con (\($0.withCount) noches) frente a \(Fmt.decimal($0.withoutScore, places: 0)) sin (\($0.withoutCount))" }
        return lines.joined(separator: "\n")
            + (patterns.isEmpty ? "" : "\nPATRONES (puntuación media con y sin el factor):\n" + patterns.joined(separator: "\n"))
    }

    private func lifestyleSummary() -> String {
        let sleep = health.sleepInsight()
        let sueño = sleep.avgMin.map { Fmt.sleep(minutes: $0) } ?? "sin datos"
        let sugar = foodTotals.eatenCarbsToday   // proxy simple; el azúcar exacto llega en fase 3
        return "Sueño medio 7 noches: \(sueño) (dormir poco frena la resolución de manchas). Carbohidratos hoy: \(sugar) g. Consume whey + kéfir a diario (posible factor de acné, evidencia mixta)."
    }

    private func handleContextIntent(_ doc: ContextDoc, instruction: String, gemini: GeminiClient) {
        let current = (doc == .personal ? profile?.personalContext : profile?.scienceContext) ?? ""
        let prompt = CoachPrompt.rewrite(doc: doc, currentDoc: current, instruction: instruction)
        chat.isPending = true
        Task {
            do {
                let raw = try await gemini.complete(prompt: prompt)
                let proposed = CoachPrompt.stripFences(raw)
                chat.messages.append(CoachMessage(
                    role: .assistant,
                    text: "He preparado esta actualización de tu \(doc.savedLabel). Revísala y confírmala para guardarla."
                ))
                chat.proposal = ContextProposal(doc: doc, proposedText: proposed)
            } catch {
                chat.errorMessage = coachError(error)
            }
            chat.isPending = false
        }
    }

    /// Historia para Gemini: últimos 30 mensajes, empezando por "user" y con roles
    /// alternados (fusiona consecutivos del mismo rol) — requisito de la API.
    private func geminiHistory() -> [GeminiClient.ChatMessage] {
        let mapped = chat.messages.suffix(30).map {
            (role: $0.role == .user ? "user" : "model", text: $0.text)
        }
        let trimmed = Array(mapped.drop { $0.role == "model" }) // empezar por user
        var merged: [GeminiClient.ChatMessage] = []
        for m in trimmed {
            if let last = merged.last, last.role == m.role {
                merged[merged.count - 1] = GeminiClient.ChatMessage(role: m.role, text: last.text + "\n\n" + m.text)
            } else {
                merged.append(GeminiClient.ChatMessage(role: m.role, text: m.text))
            }
        }
        return merged
    }

    /// Copys de error del chat (§11.1).
    private func coachError(_ error: Error) -> String {
        // El límite de uso ya trae su propio texto completo (§11.1).
        if case GeminiError.rateLimited = error, let msg = (error as? GeminiError)?.errorDescription { return msg }
        let detail = (error as? GeminiError)?.errorDescription ?? error.localizedDescription
        return "Error del asistente: \(String(detail.prefix(220)))"
    }

    private func saveProposal(_ proposal: ContextProposal) {
        let target = profile ?? {
            let p = UserProfile()
            context.insert(p)
            return p
        }()
        switch proposal.doc {
        case .personal: target.personalContext = proposal.proposedText
        case .science: target.scienceContext = proposal.proposedText
        }
        do {
            try context.save()
            chat.messages.append(CoachMessage(
                role: .assistant,
                text: "Guardado en tu \(proposal.doc.savedLabel). Ya lo tendré en cuenta."
            ))
            chat.proposal = nil
        } catch {
            chat.errorMessage = "No se pudo guardar: \(error.localizedDescription)"
        }
    }

    private func discardProposal() {
        chat.messages.append(CoachMessage(role: .assistant, text: "Vale, no he cambiado nada."))
        chat.proposal = nil
    }
}

// MARK: - Burbuja

private struct MessageBubble: View {
    let message: CoachMessage
    let maxWidth: CGFloat

    private var isUser: Bool { message.role == .user }

    var body: some View {
        HStack {
            if isUser { Spacer(minLength: 40) }
            Group {
                if isUser {
                    Text(message.text)
                        .font(.body(15))
                        .foregroundStyle(Color.primaryForeground)
                } else {
                    MarkdownText(markdown: message.text)
                        .foregroundStyle(Color.appForeground)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: maxWidth, alignment: .leading)
            .background(bubbleBackground)
            if !isUser { Spacer(minLength: 40) }
        }
        .frame(maxWidth: .infinity, alignment: isUser ? .trailing : .leading)
    }

    @ViewBuilder
    private var bubbleBackground: some View {
        if isUser {
            RoundedRectangle(cornerRadius: 14).fill(Color.brand)
        } else {
            RoundedRectangle(cornerRadius: 14)
                .fill(Color.card)
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.hairline))
        }
    }
}

// MARK: - Barra de entrada (§11.1)

/// El texto vive aquí y no en CoachView: así cada tecla repinta solo la barra,
/// no la conversación entera con su Markdown.
private struct CoachInputBar: View {
    let isPending: Bool
    var onSend: (String) -> Void

    @State private var input = ""
    @FocusState private var focused: Bool

    private var canSend: Bool {
        !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isPending
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("Pregunta algo…", text: $input, axis: .vertical)
                .lineLimit(1...8)
                .font(.body(17))
                .focused($focused)
                .padding(.horizontal, 18)
                .padding(.vertical, 15)
                .background(Color.muted, in: .rect(cornerRadius: 26))

            Button {
                let text = input
                input = ""
                focused = false // ocultar el teclado al enviar
                onSend(text)
            } label: {
                Image(systemName: "arrow.up")
                    .font(.body(20, weight: .semibold))
                    .foregroundStyle(Color.primaryForeground)
                    .frame(width: 52, height: 52)
                    .background(Color.brand.opacity(canSend ? 1 : 0.4), in: .circle)
            }
            .disabled(!canSend)
            .accessibilityLabel("Enviar")
        }
        .padding(.horizontal, Metrics.hPadding)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .background(Color.appBackground)
    }
}

// MARK: - Indicador de escritura (§11.1)

private struct TypingIndicator: View {
    @State private var animating = false

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<3) { i in
                Circle()
                    .fill(Color.mutedForeground)
                    .frame(width: 6, height: 6)
                    .opacity(animating ? 1 : 0.3)
                    .animation(
                        .easeInOut(duration: 0.6).repeatForever().delay(Double(i) * 0.15),
                        value: animating
                    )
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(Color.card)
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.hairline))
        )
        .onAppear { animating = true }
    }
}

// MARK: - Tarjeta de propuesta (§11.3)

private struct ProposalCard: View {
    let proposal: ContextProposal
    var onSave: () -> Void
    var onDiscard: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(proposal.doc.proposalLabel.uppercased())
                .font(.body(11, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(Color.brandText)

            ScrollView {
                Text(proposal.proposedText)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Color.appForeground)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 256)

            HStack(spacing: 10) {
                Button(action: onSave) {
                    Label("Guardar", systemImage: "checkmark")
                }
                .buttonStyle(PrimaryButtonStyle())
                Button(action: onDiscard) {
                    Label("Descartar", systemImage: "xmark")
                }
                .buttonStyle(SecondaryButtonStyle())
            }
        }
        .padding(16)
        .background(Color.brand.opacity(0.08), in: .rect(cornerRadius: Radius.card))
        .overlay(
            RoundedRectangle(cornerRadius: Radius.card)
                .strokeBorder(Color.brand.opacity(0.4), lineWidth: 1)
        )
    }
}

#Preview {
    let container = try! ModelContainer(
        for: UserProfile.self, FoodLog.self, SavedMeal.self, PantryItem.self,
        GymExercise.self, Workout.self, WorkoutSetEntry.self, SkinRoutineStep.self, SkinDayLog.self,
        configurations: ModelConfiguration(isStoredInMemoryOnly: true)
    )
    return CoachView(domain: .nutrition)
        .environment(CoachHub())
        .environment(HealthMetricsStore())
        .environment(FoodTotalsStore(context: container.mainContext))
        .modelContainer(container)
}
