//
//  FoodView.swift
//  TrackApp-IOS
//
//  Pantalla "Registrar comida" (§10.1): Fecha/Hora, segmented de 4 modos
//  (Texto | Foto | Guardados | Suplem.) y preview editable del borrador.
//

import SwiftUI
import SwiftData
import PhotosUI
import UIKit

enum FoodMode: String, CaseIterable, Identifiable {
    case texto, foto, guardados, suplem
    var id: String { rawValue }
    var label: String {
        switch self {
        case .texto: "Texto"
        case .foto: "Foto"
        case .guardados: "Guardados"
        case .suplem: "Suplem."
        }
    }
}

struct FoodView: View {
    @Environment(AppRouter.self) private var router
    /// Guardadas: el análisis de texto las reconoce y usa SUS valores.
    @Query private var savedMeals: [SavedMeal]

    @State private var date = Date()
    @State private var time = Date()
    @State private var mode: FoodMode = .texto

    @State private var textInput = ""
    @State private var hint = ""
    @State private var photoItem: PhotosPickerItem?
    @State private var photoImage: UIImage?
    @State private var showPhotoSource = false
    @State private var showCamera = false
    @State private var showLibrary = false

    @State private var draft: FoodDraft?
    @State private var errorMessage: String?
    @State private var missingKeys = false
    @State private var isAnalyzing = false
    @State private var isLookingUp = false
    @State private var showManager = false
    @State private var showScanner = false

    /// loggedAt = fecha + hora locales, nunca en el futuro (Salud rechaza muestras
    /// futuras en silencio y la app y Salud divergirían para siempre).
    private var loggedAt: Date {
        var cal = Calendar.current
        cal.timeZone = .current
        let d = cal.dateComponents([.year, .month, .day], from: date)
        let t = cal.dateComponents([.hour, .minute], from: time)
        var c = DateComponents()
        c.year = d.year; c.month = d.month; c.day = d.day
        c.hour = t.hour; c.minute = t.minute
        return min(cal.date(from: c) ?? Date(), Date())
    }

    /// Fecha/hora precargadas se quedan rancias si la vista sobrevive a la medianoche
    /// (la pestaña Comidas no se recrea al cambiar de día): reponerlas a "ahora".
    private func refreshStaleDateTime() {
        guard draft == nil, !Calendar.current.isDate(time, inSameDayAs: Date()) else { return }
        date = Date()
        time = Date()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Registrar comida")
                    .font(.display(34))
                    .foregroundStyle(Color.appForeground)

                dateTimeCard

                // Segmented + escáner — ocultos mientras hay borrador (§10.1).
                if draft == nil {
                    scanButton
                    weekPlanLink
                    shoppingPlanLink

                    Picker("Modo", selection: $mode) {
                        ForEach(FoodMode.allCases) { m in Text(m.label).tag(m) }
                    }
                    .pickerStyle(.segmented)

                    modeContent
                }

                if let errorMessage {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(errorMessage)
                            .font(.body(13))
                            .foregroundStyle(Color.destructive)
                        if missingKeys {
                            Button("Ir a Ajustes") { router.go(to: .settings) }
                                .font(.body(13, weight: .semibold))
                                .foregroundStyle(Color.brandText)
                                .buttonStyle(.plain)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(Color.destructive.opacity(0.10), in: .rect(cornerRadius: Radius.base))
                }

                if let draft {
                    FoodPreviewView(
                        draft: draft,
                        loggedAt: loggedAt,
                        onDiscard: { self.draft = nil },
                        onSaved: {
                            self.draft = nil
                            resetInputs()
                            router.go(to: .today)
                        }
                    )
                }
            }
            .frame(maxWidth: Metrics.contentMaxWidth)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Metrics.hPadding)
            .padding(.vertical, 20)
        }
        .screenBackground()
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .keyboardDoneToolbar()
        .onAppear(perform: refreshStaleDateTime)
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            refreshStaleDateTime()
        }
        .navigationDestination(isPresented: $showManager) {
            SavedMealsManagerView()
        }
        .sheet(isPresented: $showScanner) {
            BarcodeScannerView { code in lookupBarcode(code) }
        }
    }

    private var shoppingPlanLink: some View {
        NavigationLink { ShoppingPlanView() } label: {
            HStack(spacing: 10) {
                Image(systemName: "cart.fill")
                    .font(.body(20, weight: .medium))
                    .foregroundStyle(Color.brand)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Plan de compra")
                        .font(.body(15, weight: .medium))
                        .foregroundStyle(Color.appForeground)
                    Text("Días × tus guardados → cuánto comprar")
                        .font(.body(11))
                        .foregroundStyle(Color.mutedForeground)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.body(13, weight: .semibold))
                    .foregroundStyle(Color.mutedForeground)
            }
            .padding(14)
            .background(Color.card, in: .rect(cornerRadius: Radius.base))
            .overlay(RoundedRectangle(cornerRadius: Radius.base).strokeBorder(Color.hairline))
        }
        .buttonStyle(.plain)
    }

    private var weekPlanLink: some View {
        NavigationLink { WeekPlanView() } label: {
            HStack(spacing: 10) {
                Image(systemName: "calendar.badge.clock")
                    .font(.body(20, weight: .medium))
                    .foregroundStyle(Color.brand)
                Text("Plan semanal de comidas")
                    .font(.body(15, weight: .medium))
                    .foregroundStyle(Color.appForeground)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.body(13, weight: .semibold))
                    .foregroundStyle(Color.mutedForeground)
            }
            .padding(14)
            .background(Color.card, in: .rect(cornerRadius: Radius.base))
            .overlay(RoundedRectangle(cornerRadius: Radius.base).strokeBorder(Color.hairline))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Escáner de código de barras

    private var scanButton: some View {
        Button { showScanner = true } label: {
            HStack(spacing: 10) {
                Image(systemName: "barcode.viewfinder")
                    .font(.body(20, weight: .medium))
                    .foregroundStyle(Color.brand)
                Text(isLookingUp ? "Buscando producto…" : "Escanear código de barras")
                    .font(.body(15, weight: .medium))
                    .foregroundStyle(Color.appForeground)
                Spacer()
                if isLookingUp {
                    ProgressView()
                } else {
                    Image(systemName: "chevron.right")
                        .font(.body(13, weight: .semibold))
                        .foregroundStyle(Color.mutedForeground)
                }
            }
            .padding(14)
            .background(Color.card, in: .rect(cornerRadius: Radius.base))
            .overlay(RoundedRectangle(cornerRadius: Radius.base).strokeBorder(Color.hairline))
        }
        .buttonStyle(.plain)
        .disabled(isLookingUp)
    }

    private func lookupBarcode(_ code: String) {
        clearError()
        isLookingUp = true
        Task {
            if let product = await OpenFoodFactsClient.product(barcode: code) {
                draft = FoodDraft.fromProduct(product)
            } else {
                errorMessage = "No encontré ese producto (código \(code)). Puedes registrarlo a mano en Texto o Guardados."
            }
            isLookingUp = false
        }
    }

    // MARK: - Fecha / Hora

    private var dateTimeCard: some View {
        Card(padding: 0) {
            VStack(spacing: 0) {
                HStack {
                    Label("Fecha", systemImage: "calendar")
                        .font(.body(15))
                        .foregroundStyle(Color.mutedForeground)
                    Spacer()
                    DatePicker("", selection: $date, in: ...Date(), displayedComponents: .date)
                        .labelsHidden()
                }
                .padding(16)
                Divider().overlay(Color.hairline).padding(.leading, 16)
                HStack {
                    Label("Hora", systemImage: "clock")
                        .font(.body(15))
                        .foregroundStyle(Color.mutedForeground)
                    Spacer()
                    DatePicker("", selection: $time, displayedComponents: .hourAndMinute)
                        .labelsHidden()
                }
                .padding(16)
            }
        }
    }

    // MARK: - Contenido por modo

    @ViewBuilder
    private var modeContent: some View {
        switch mode {
        case .texto: textMode
        case .foto: photoMode
        case .guardados:
            VStack(alignment: .leading, spacing: 12) {
                // Armar plato: empezar vacío y componer con varios guardados,
                // ajustando los gramos de cada uno.
                DashedEmptyBox(action: {
                    openDraft(FoodDraft(name: "Plato combinado", items: [], source: .manual))
                }) {
                    HStack(spacing: 6) {
                        Image(systemName: "square.stack.3d.up")
                        Text("Armar plato (combinar guardados)")
                    }
                    .font(.body(14, weight: .medium))
                    .foregroundStyle(Color.brandText)
                }
                SavedMealsPicker(kind: .meal,
                                 onSelect: { openDraft(FoodDraft.fromSavedMeal($0)) },
                                 onManage: { showManager = true })
            }
        case .suplem:
            SavedMealsPicker(kind: .supplement,
                             onSelect: { openDraft(FoodDraft.fromSupplement($0)) },
                             onManage: { showManager = true })
        }
    }

    private var textMode: some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack(alignment: .topLeading) {
                if textInput.isEmpty {
                    Text("Ej: 2 huevos fritos con tostada · o usa tus guardadas: \"300g de chapo de plátano y 30g de clear whey\"")
                        .font(.body(15))
                        .foregroundStyle(Color.mutedForeground)
                        .padding(.horizontal, 5).padding(.vertical, 8)
                }
                TextEditor(text: $textInput)
                    .font(.body(15))
                    .frame(minHeight: 96)
                    .scrollContentBackground(.hidden)
            }
            .padding(10)
            .background(Color.card, in: .rect(cornerRadius: Radius.base))
            .overlay(RoundedRectangle(cornerRadius: Radius.base).strokeBorder(Color.hairline))

            Button(action: analyzeText) {
                Text(isAnalyzing ? "Analizando…" : "Analizar")
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(isAnalyzing)
        }
    }

    private var photoMode: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let photoImage {
                ZStack(alignment: .topTrailing) {
                    Image(uiImage: photoImage)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity, maxHeight: 256)
                        .clipShape(RoundedRectangle(cornerRadius: Radius.base))
                    Button {
                        self.photoImage = nil; self.photoItem = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.body(13, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(8)
                            .background(Color.black.opacity(0.6), in: .circle)
                    }
                    .padding(8)
                }
                TextField("¿Qué es? Ej: pollo con arroz (opcional)", text: $hint)
                    .textFieldStyle(.plain)
                    .padding(12)
                    .background(Color.card, in: .rect(cornerRadius: Radius.base))
                    .overlay(RoundedRectangle(cornerRadius: Radius.base).strokeBorder(Color.hairline))

                Button(action: analyzePhoto) {
                    Text(isAnalyzing ? "Analizando…" : "Analizar foto")
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(isAnalyzing)

                Button(action: analyzeLabelPhoto) {
                    Label(isAnalyzing ? "Leyendo…" : "Leer tabla nutricional", systemImage: "tablecells")
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(isAnalyzing)
                Text("Usa «tabla nutricional» si fotografiaste la etiqueta del envase: copia los valores exactos en vez de estimarlos.")
                    .font(.body(11))
                    .foregroundStyle(Color.mutedForeground)
            } else {
                Button { showPhotoSource = true } label: {
                    VStack(spacing: 8) {
                        Image(systemName: "camera").font(.system(size: 36))
                        Text("Toca para hacer o elegir una foto")
                            .font(.body(14, weight: .medium))
                    }
                    .foregroundStyle(Color.mutedForeground)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
                    .background(
                        RoundedRectangle(cornerRadius: Radius.base)
                            .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [6, 4]))
                            .foregroundStyle(Color.hairline)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .confirmationDialog("Añadir foto", isPresented: $showPhotoSource, titleVisibility: .visible) {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button("Hacer foto") { showCamera = true }
            }
            Button("Elegir de la galería") { showLibrary = true }
            Button("Cancelar", role: .cancel) {}
        }
        .photosPicker(isPresented: $showLibrary, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { _, newItem in
            Task { await loadPhoto(newItem) }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { image in photoImage = image }
                .ignoresSafeArea()
        }
    }

    // MARK: - Acciones

    private func openDraft(_ d: FoodDraft) {
        errorMessage = nil
        draft = d
    }

    private func analyzeText() {
        clearError()
        let trimmed = textInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { errorMessage = "Escribe qué comiste"; return }
        guard trimmed.count <= 1000 else { errorMessage = "La descripción es demasiado larga"; return }
        isAnalyzing = true
        Task {
            do { draft = try await MealAnalyzer.analyze(text: trimmed, savedMeals: savedMeals) }
            catch { handle(error) }
            isAnalyzing = false
        }
    }

    private func analyzePhoto() {
        clearError()
        guard let img = photoImage, let data = img.jpegData(compressionQuality: 0.7) else {
            errorMessage = "Selecciona una foto"; return
        }
        isAnalyzing = true
        Task {
            do { draft = try await MealAnalyzer.analyze(imageData: data, hint: hint.isEmpty ? nil : hint) }
            catch { handle(error) }
            isAnalyzing = false
        }
    }

    /// Lee la tabla nutricional de la foto (valores exactos, sin USDA) y abre el
    /// borrador anclado por-100g con selector de gramos (como el barcode).
    private func analyzeLabelPhoto() {
        clearError()
        guard let img = photoImage, let data = img.jpegData(compressionQuality: 0.85) else {
            errorMessage = "Selecciona una foto"; return
        }
        guard let gemini = GeminiClient.fromKeychain() else {
            handle(GeminiError.missingKey); return
        }
        isAnalyzing = true
        Task {
            do {
                let label = try await gemini.analyzeLabel(imageData: data, mimeType: "image/jpeg")
                let product = FoodProduct(
                    name: label.name,
                    kcal100: label.kcal100, protein100: label.protein100,
                    carbs100: label.carbs100, fat100: label.fat100,
                    fiber100: label.fiber100,
                    servingGrams: label.servingG)
                draft = FoodDraft.fromProduct(product)
            } catch { handle(error) }
            isAnalyzing = false
        }
    }

    private func clearError() { errorMessage = nil; missingKeys = false }

    private func handle(_ error: Error) {
        if case GeminiError.missingKey = error {
            missingKeys = true
            errorMessage = "Configura tus API keys de Gemini y USDA en Ajustes para analizar comidas."
        } else if let g = error as? GeminiError {
            errorMessage = g.errorDescription
        } else {
            errorMessage = "No se pudo analizar: \(String(error.localizedDescription.prefix(220)))"
        }
    }

    private func loadPhoto(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) {
            await MainActor.run { self.photoImage = img }
        }
    }

    private func resetInputs() {
        textInput = ""; hint = ""; photoImage = nil; photoItem = nil
    }
}

#Preview {
    let container = try! ModelContainer(
        for: UserProfile.self, FoodLog.self, SavedMeal.self,
        configurations: ModelConfiguration(isStoredInMemoryOnly: true)
    )
    return NavigationStack { FoodView() }
        .environment(AppRouter())
        .environment(AppSettings())
        .environment(FoodTotalsStore(context: container.mainContext))
        .modelContainer(container)
}
