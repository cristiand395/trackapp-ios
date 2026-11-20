//
//  SupplementEditor.swift
//  TrackApp-IOS
//
//  Alta y edición de un suplemento: dosis, cuándo toca, y el porqué. "Activo"
//  distingue lo que se toma de lo que está en el cajón, sin borrar el historial.
//

import SwiftUI
import SwiftData

struct SupplementEditor: View {
    @Bindable var supplement: Supplement
    var onDone: () -> Void

    @Environment(\.modelContext) private var context
    @State private var confirmDelete = false
    @State private var deleting = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    field("Nombre") {
                        TextField("Magnesio bisglicinato", text: $supplement.name)
                            .font(.body(15, weight: .medium))
                    }
                    field("Dosis") {
                        TextField("400 mg elemental", text: $supplement.dose)
                            .font(.body(15))
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("CUÁNDO").font(.body(11, weight: .semibold)).tracking(0.8)
                            .foregroundStyle(Color.mutedForeground)
                        Picker("Cuándo", selection: $supplement.time) {
                            ForEach(SupplementTime.allCases) { t in Text(t.label).tag(t) }
                        }
                        .pickerStyle(.menu).tint(Color.brand)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("FRECUENCIA").font(.body(11, weight: .semibold)).tracking(0.8)
                            .foregroundStyle(Color.mutedForeground)
                        Picker("Frecuencia", selection: $supplement.cadence) {
                            ForEach(SupplementCadence.allCases) { c in Text(c.label).tag(c) }
                        }
                        .pickerStyle(.menu).tint(Color.brand)
                    }

                    Card {
                        VStack(alignment: .leading, spacing: 6) {
                            Picker("Estado", selection: $supplement.status) {
                                ForEach(SupplementStatus.allCases) { s in Text(s.label).tag(s) }
                            }
                            .pickerStyle(.segmented)
                            Text("Por empezar = lo tienes o lo quieres probar. Dejado = lo tomabas y paraste. Ninguno pierde su historial.")
                                .font(.body(11)).foregroundStyle(Color.mutedForeground)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    field("Para qué (en tu caso)") {
                        TextField("Sueño y sensibilidad a la insulina…",
                                  text: $supplement.purpose, axis: .vertical)
                            .font(.body(14)).lineLimit(2...6)
                    }
                    field("Aviso de uso") {
                        TextField("Con comida, separado de…",
                                  text: Binding(get: { supplement.note ?? "" },
                                                set: { supplement.note = $0.isEmpty ? nil : $0 }),
                                  axis: .vertical)
                            .font(.body(14)).lineLimit(2...6)
                    }

                    Button(role: .destructive) { confirmDelete = true } label: {
                        Label("Eliminar suplemento", systemImage: "trash")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .tint(Color.destructive)
                }
                .padding(.horizontal, Metrics.hPadding)
                .padding(.vertical, 16)
            }
            .background(Color.appBackground)
            .scrollDismissesKeyboard(.interactively)
            .keyboardDoneToolbar()
            .navigationTitle("Suplemento")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { try? context.save(); onDone() }.fontWeight(.semibold)
                }
            }
            .confirmationDialog("¿Eliminar «\(supplement.name)»?",
                                isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Eliminar", role: .destructive) {
                    deleting = true
                    onDone()
                }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Se borra el suplemento. Las tomas ya registradas se quedan en el historial.")
            }
        }
        .presentationDetents([.large])
        .onDisappear {
            // Se borra al cerrar la hoja: así no se pinta un modelo ya borrado. El
            // alta en blanco que se cierra sin rellenar tampoco se queda.
            let untouchedBlank = supplement.name == SupplementsView.blankName && supplement.dose.isEmpty
                && supplement.purpose.isEmpty && supplement.note == nil
            guard deleting || untouchedBlank else { return }
            context.delete(supplement)
            try? context.save()
        }
    }

    private func field<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased()).font(.body(11, weight: .semibold)).tracking(0.8)
                .foregroundStyle(Color.mutedForeground)
            content()
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.card, in: .rect(cornerRadius: Radius.base))
                .overlay(RoundedRectangle(cornerRadius: Radius.base).strokeBorder(Color.hairline))
        }
    }
}
