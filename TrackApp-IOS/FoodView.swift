//
//  FoodView.swift
//  TrackApp-IOS
//
//  Pantalla "Registrar comida" (§10.1): Fecha/Hora, segmented de 3 modos
//  (Nueva | Guardados | Recetas) y preview editable del borrador. Planes y "Armar plato"
//  van en el menú de la cabecera.
//

import SwiftUI
import SwiftData
import PhotosUI
import UIKit

enum FoodMode: String, CaseIterable, Identifiable {
    case nueva, guardados, recetas
    var id: String { rawValue }
    var label: String {
        switch self {
        case .nueva: "Nueva"
        case .guardados: "Guardados"
        case .recetas: "Recetas"
        }
    }
}

struct FoodView: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss
    /// Guardadas: el análisis de texto las reconoce y usa SUS valores.
    @Query private var savedMeals: [SavedMeal]

    @State private var date = Date()
    @State private var time = Date()
    /// Fecha u hora elegidas a mano (o desde Hoy): no se refrescan a "ahora".
    @State private var pickedDateTime = false
    @State private var mode: FoodMode = .nueva

    @State private var textInput = ""
    @State private var photoItem: PhotosPickerItem?
    @State private var photoImage: UIImage?
    /// Segunda foto del envase (ingredientes) para «Leer etiqueta».
    @State private var extraLabelImage: UIImage?
    /// La próxima foto elegida va a `extraLabelImage`, no a `photoImage`.
    @State private var pickingExtraPhoto = false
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
    @State private var showWeekPlan = false
    @State private var showShoppingPlan = false

    /// loggedAt = fecha + hora locales, nunca en el futuro (Salud rechaza muestras
    /// futuras en silencio y la app y Salud divergirían para siempre).
    private var loggedAt: Date {
        let cal = Calendar.current
        let t = cal.dateComponents([.hour, .minute], from: time)
        let d = cal.date(bySettingHour: t.hour ?? 0, minute: t.minute ?? 0, second: 0, of: date)
        return min(d ?? Date(), Date())
    }

    /// La pestaña Comidas sobrevive horas: con el formulario vacío, fecha y hora
    /// vuelven a "ahora" para que la comida no se guarde con la hora de apertura.
    private func refreshStaleDateTime() {
        guard draft == nil, !pickedDateTime, textInput.isEmpty, photoImage == nil else { return }
        date = Date()
        time = Date()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .center) {
                    Text("Registrar comida")
                        .font(.display(34))
                        .foregroundStyle(Color.appForeground)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 8)
                    moreMenu
                }

                DateTimeCard(date: $date, time: $time, picked: $pickedDateTime)

                // Segmented — oculto mientras hay borrador (§10.1).
                if draft == nil {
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
                            date = Date()
                            dismiss()   // vuelve al resumen de Alimentación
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
        // Con un borrador abierto, su barra Descartar/Guardar ocupa el sitio de
        // las pestañas: si no, quedaría tapada por ellas.
        .toolbar(draft == nil ? .automatic : .hidden, for: .tabBar)
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .keyboardDoneToolbar()
        .onAppear {
            refreshStaleDateTime()
            applyPendingDay()
        }
        .onChange(of: router.pendingFoodDay) { applyPendingDay() }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            refreshStaleDateTime()
        }
        .navigationDestination(isPresented: $showManager) {
            SavedMealsManagerView()
        }
        .navigationDestination(isPresented: $showWeekPlan) { WeekPlanView() }
        .navigationDestination(isPresented: $showShoppingPlan) { ShoppingPlanView() }
        .sheet(isPresented: $showScanner) {
            BarcodeScannerView { code in lookupBarcode(code) }
        }
    }

    // MARK: - Menú de la cabecera

    /// Lo que no es registrar al momento: fuera de la vista principal.
    private var moreMenu: some View {
        Menu {
            Button {
                openDraft(FoodDraft(name: "Plato combinado", items: [], source: .manual))
            } label: {
                Label("Armar plato", systemImage: "square.stack.3d.up")
            }
            .disabled(draft != nil)
            Button { showWeekPlan = true } label: {
                Label("Plan semanal", systemImage: "calendar.badge.clock")
            }
            Button { showShoppingPlan = true } label: {
                Label("Plan de compra", systemImage: "cart")
            }
            Button { showManager = true } label: {
                Label("Gestionar", systemImage: "slider.horizontal.3")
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

    // MARK: - Escáner de código de barras

    private func lookupBarcode(_ code: String) {
        clearError()
        isLookingUp = true
        Task {
            if let product = await OpenFoodFactsClient.product(barcode: code) {
                draft = FoodDraft.fromProduct(product)
            } else {
                errorMessage = "No encontré ese producto (código \(code)). Haz foto de la tabla nutricional y de los ingredientes y pulsa «Leer etiqueta»."
                pickingExtraPhoto = false
                showPhotoSource = true
            }
            isLookingUp = false
        }
    }

    // MARK: - Contenido por modo

    @ViewBuilder
    private var modeContent: some View {
        switch mode {
        case .nueva: newMode
        case .guardados:
            SavedMealsPicker(onSelect: { meal in
                openDraft(meal.kind == .supplement ? FoodDraft.fromSupplement(meal) : FoodDraft.fromSavedMeal(meal))
            }, onManage: { showManager = true })
        case .recetas:
            RecipesList(onLogged: {
                resetInputs()
                date = Date()
                dismiss()   // vuelve al resumen de Alimentación
            })
        }
    }

    /// Texto, foto y código de barras en un solo sitio. Con foto, el texto es la
    /// pista de qué hay en ella.
    private var newMode: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let photoImage {
                ZStack(alignment: .topTrailing) {
                    Image(uiImage: photoImage)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity, maxHeight: 220)
                        .clipShape(RoundedRectangle(cornerRadius: Radius.base))
                    Button {
                        self.photoImage = nil; self.photoItem = nil; self.extraLabelImage = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.body(13, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(8)
                            .background(Color.black.opacity(0.6), in: .circle)
                    }
                    .accessibilityLabel("Quitar foto")
                    .padding(8)
                }
            }

            ZStack(alignment: .topLeading) {
                if textInput.isEmpty {
                    Text(photoImage == nil
                         ? "Ej: 2 huevos fritos con tostada · o usa tus guardadas: \"300g de chapo de plátano y 30g de clear whey\""
                         : "¿Qué es? Ej: pollo con arroz (opcional)")
                        .font(.body(15))
                        .foregroundStyle(Color.mutedForeground)
                        .padding(.horizontal, 5).padding(.vertical, 8)
                }
                TextEditor(text: $textInput)
                    .font(.body(15))
                    .frame(minHeight: photoImage == nil ? 96 : 56)
                    .scrollContentBackground(.hidden)
            }
            .padding(10)
            .background(Color.card, in: .rect(cornerRadius: Radius.base))
            .overlay(RoundedRectangle(cornerRadius: Radius.base).strokeBorder(Color.hairline))

            HStack(spacing: 10) {
                Button { showPhotoSource = true } label: {
                    Label(photoImage == nil ? "Foto" : "Cambiar foto", systemImage: "camera")
                }
                .buttonStyle(SecondaryButtonStyle())
                Button { showScanner = true } label: {
                    Label(isLookingUp ? "Buscando…" : "Código", systemImage: "barcode.viewfinder")
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(isLookingUp)
            }
            .disabled(isAnalyzing)

            Button(action: { photoImage == nil ? analyzeText() : analyzePhoto() }) {
                Text(isAnalyzing ? "Analizando…" : "Analizar")
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(isAnalyzing)

            if photoImage != nil {
                HStack(spacing: 10) {
                    Button(action: analyzeLabelPhoto) {
                        Label(isAnalyzing ? "Leyendo…" : "Leer etiqueta", systemImage: "tablecells")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    if let extraLabelImage {
                        Image(uiImage: extraLabelImage)
                            .resizable().scaledToFill()
                            .frame(width: 44, height: 44)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .overlay(alignment: .topTrailing) {
                                Button { self.extraLabelImage = nil } label: {
                                    Image(systemName: "xmark.circle.fill").foregroundStyle(.white, .black.opacity(0.6))
                                }
                                .accessibilityLabel("Quitar foto de ingredientes")
                                .offset(x: 6, y: -6)
                            }
                    } else {
                        Button { pickingExtraPhoto = true; showPhotoSource = true } label: {
                            Label("Ingredientes", systemImage: "plus")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                    }
                }
                .disabled(isAnalyzing)
                Text("Si fotografiaste el envase, «Leer etiqueta» copia la tabla exacta, la marca y los ingredientes, y marca «(lácteo)» si lleva leche. Añade una segunda foto si los ingredientes están en otra cara.")
                    .font(.body(11))
                    .foregroundStyle(Color.mutedForeground)
            }
        }
        .confirmationDialog("Añadir foto", isPresented: $showPhotoSource, titleVisibility: .visible) {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button("Hacer foto") { showCamera = true }
            }
            Button("Elegir de la galería") { showLibrary = true }
            Button("Cancelar", role: .cancel) { pickingExtraPhoto = false }
        }
        .photosPicker(isPresented: $showLibrary, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { _, newItem in
            Task { await loadPhoto(newItem) }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { image in setPhoto(image) }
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
        guard let img = photoImage, let data = img.uploadJPEG(quality: 0.8) else {
            errorMessage = "Selecciona una foto"; return
        }
        let hint = textInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard hint.count <= 300 else { errorMessage = "La descripción es demasiado larga"; return }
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
        guard let img = photoImage, let data = img.uploadJPEG(quality: 0.9) else {
            errorMessage = "Selecciona una foto"; return
        }
        let images = [data] + [extraLabelImage?.uploadJPEG(quality: 0.9)].compactMap { $0 }
        guard let gemini = GeminiClient.fromKeychain() else {
            handle(GeminiError.missingKey); return
        }
        isAnalyzing = true
        Task {
            do {
                let label = try await gemini.analyzeLabel(images: images, mimeType: "image/jpeg")
                let product = FoodProduct(
                    name: label.name,
                    kcal100: label.kcal100, protein100: label.protein100,
                    carbs100: label.carbs100, fat100: label.fat100,
                    fiber100: label.fiber100,
                    servingGrams: label.servingG,
                    ingredients: label.ingredients.isEmpty ? nil : label.ingredients,
                    brand: label.brand.isEmpty ? nil : label.brand,
                    // Sin ingredientes en la foto no se sabe: mejor no afirmar nada.
                    containsMilk: label.ingredients.isEmpty ? nil
                        : label.containsMilk || DairyCheck.containsMilk(label.ingredients))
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
            setPhoto(img)
        }
    }

    private func setPhoto(_ img: UIImage) {
        if pickingExtraPhoto { extraLabelImage = img } else { photoImage = img }
        pickingExtraPhoto = false
    }

    /// Fecha pedida desde Hoy (día elegido en la tira semanal). Con borrador
    /// abierto no se toca: cambiaría la fecha de algo que ya se está revisando.
    private func applyPendingDay() {
        guard let day = router.pendingFoodDay else { return }
        router.pendingFoodDay = nil
        guard draft == nil else { return }
        date = min(day, Date())
        pickedDateTime = true
    }

    private func resetInputs() {
        textInput = ""; photoImage = nil; extraLabelImage = nil; photoItem = nil; pickedDateTime = false
    }
}

// MARK: - Fecha / Hora

/// Fecha y hora en su propia vista: con los pickers dentro de FoodView, cada
/// tecla del texto volvía a configurar los dos (el tope `...Date()` cambia en
/// cada render).
private struct DateTimeCard: View {
    @Binding var date: Date
    @Binding var time: Date
    /// Se activa al tocar cualquiera de los dos pickers.
    @Binding var picked: Bool

    var body: some View {
        Card(padding: 0) {
            HStack(spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "calendar")
                        .font(.body(15))
                        .foregroundStyle(Color.mutedForeground)
                    DatePicker("", selection: Binding(get: { date }, set: { date = $0; picked = true }),
                               in: ...Date(), displayedComponents: .date)
                        .labelsHidden()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 12)
                .padding(.horizontal, 14)

                Divider().overlay(Color.hairline).frame(height: 28)

                HStack(spacing: 8) {
                    Image(systemName: "clock")
                        .font(.body(15))
                        .foregroundStyle(Color.mutedForeground)
                    DatePicker("", selection: Binding(get: { time }, set: { time = $0; picked = true }),
                               displayedComponents: .hourAndMinute)
                        .labelsHidden()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 12)
                .padding(.horizontal, 14)
            }
        }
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

private extension UIImage {
    /// JPEG para Gemini con el lado largo limitado a 2048 px. La foto de cámara
    /// a resolución completa (12-48 MP) pesa varios MB en base64 y alarga la
    /// subida sin aportar detalle: Gemini reescala la imagen igualmente.
    func uploadJPEG(quality: CGFloat, maxDimension: CGFloat = 2048) -> Data? {
        let longest = max(size.width, size.height)
        guard longest > maxDimension else { return jpegData(compressionQuality: quality) }
        let scale = maxDimension / longest
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: target))
        }
        return resized.jpegData(compressionQuality: quality)
    }
}
