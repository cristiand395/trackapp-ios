//
//  ContextView.swift
//  TrackApp-IOS
//
//  Pantalla "Contexto" (§11.5): editores del contexto personal y la base científica
//  que usa el Coach. Push desde Ajustes (§12.5).
//

import SwiftUI
import SwiftData

struct ContextView: View {
    @Environment(\.modelContext) private var context
    @Query private var profiles: [UserProfile]

    @State private var personal = ""
    @State private var science = ""
    @State private var savedOK = false
    @State private var saveError: String?
    @State private var loaded = false

    private var profile: UserProfile? { profiles.first }
    private let limit = 20_000

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Lo que el Coach sabe de ti y sus fuentes")
                    .font(.body(14))
                    .foregroundStyle(Color.mutedForeground)

                docSection(
                    label: "Contexto personal",
                    hint: "Perfil, objetivos, hábitos, preferencias y aprendizajes. Lo puedes editar aquí o pedirle al Coach que lo actualice.",
                    text: $personal,
                    placeholder: ContextDoc.personal.emptyTemplate
                )

                docSection(
                    label: "Base científica",
                    hint: "Principios, rangos y fuentes para lograr o ajustar tus objetivos. El Coach se apoya en esto para justificar sus recomendaciones.",
                    text: $science,
                    placeholder: ContextDoc.science.emptyTemplate
                )

                Button(action: save) {
                    Text("Guardar contexto")
                }
                .buttonStyle(PrimaryButtonStyle())

                if savedOK {
                    Pill(text: "Guardado correctamente.", color: .brand)
                }
                if let saveError {
                    Pill(text: saveError, color: .destructive)
                }
            }
            .frame(maxWidth: Metrics.contentMaxWidth)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Metrics.hPadding)
            .padding(.vertical, 20)
        }
        .background(Color.appBackground)
        .scrollDismissesKeyboard(.interactively)
        .keyboardDoneToolbar()
        .navigationTitle("Contexto")
        .navigationBarTitleDisplayMode(.large)
        .onAppear {
            guard !loaded else { return }
            personal = profile?.personalContext ?? ""
            science = profile?.scienceContext ?? ""
            loaded = true
        }
    }

    private func docSection(label: String, hint: String, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(.body(15, weight: .semibold))
                .foregroundStyle(Color.appForeground)
            Text(hint)
                .font(.body(12))
                .foregroundStyle(Color.mutedForeground)
            ZStack(alignment: .topLeading) {
                if text.wrappedValue.isEmpty {
                    Text(placeholder)
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundStyle(Color.mutedForeground.opacity(0.6))
                        .padding(.horizontal, 5).padding(.vertical, 8)
                }
                TextEditor(text: text)
                    .font(.system(size: 13, design: .monospaced))
                    .frame(minHeight: 200)
                    .scrollContentBackground(.hidden)
            }
            .padding(10)
            .background(Color.card, in: .rect(cornerRadius: Radius.base))
            .overlay(RoundedRectangle(cornerRadius: Radius.base).strokeBorder(Color.hairline))
        }
    }

    private func save() {
        savedOK = false
        saveError = nil
        let target = profile ?? {
            let p = UserProfile(); context.insert(p); return p
        }()
        target.personalContext = String(personal.prefix(limit))
        target.scienceContext = String(science.prefix(limit))
        do {
            try context.save()
        } catch {
            saveError = "No se pudo guardar: \(String(error.localizedDescription.prefix(220)))"
            return
        }
        savedOK = true
        Task {
            try? await Task.sleep(for: .seconds(2))
            savedOK = false
        }
    }
}

#Preview {
    let container = try! ModelContainer(
        for: UserProfile.self, FoodLog.self, SavedMeal.self,
        configurations: ModelConfiguration(isStoredInMemoryOnly: true)
    )
    return NavigationStack { ContextView() }
        .modelContainer(container)
}
