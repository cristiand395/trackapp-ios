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
    /// Día desde el que se abrió (Alimentación): permite apuntar cuántas se tomaron.
    var day: Date? = nil
    var onDone: () -> Void

    @Environment(\.modelContext) private var context
    @State private var confirmDelete = false
    @State private var deleting = false
    /// Unidades tomadas en `day` (0 = no tomado).
    @State private var takenUnits = 0

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if !supplement.imageURL.isEmpty {
                        ProductThumb(url: supplement.imageURL, size: 200).frame(maxWidth: .infinity)
                    }
                    if let day, let planned = supplement.plannedUnits {
                        dayCard(day, planned)
                    }
                    if let link = URL(string: supplement.productURL), !supplement.productURL.isEmpty {
                        Link(destination: link) {
                            Label("Ver el producto en la tienda", systemImage: "safari")
                                .font(.body(13, weight: .medium)).foregroundStyle(Color.brandText)
                        }
                        .frame(maxWidth: .infinity)
                    }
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

                    field("Enlace del producto") {
                        TextField("https://…", text: $supplement.productURL)
                            .font(.body(13)).keyboardType(.URL)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                    }
                    field("URL de la foto") {
                        TextField("https://…", text: $supplement.imageURL)
                            .font(.body(12)).foregroundStyle(Color.mutedForeground)
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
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

    // MARK: - Toma del día

    private func dayCard(_ day: Date, _ planned: (count: Int, unit: String)) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 6) {
                Text((Calendar.current.isDateInToday(day) ? "Toma de hoy"
                      : "Toma del \(day.formatted(.dateTime.day().month(.wide)))").uppercased())
                    .font(.body(11, weight: .semibold)).tracking(0.8)
                    .foregroundStyle(Color.mutedForeground)
                Stepper(value: Binding(get: { takenUnits }, set: { setTaken($0, day: day, planned: planned.count) }),
                        in: 0...(planned.count + 2)) {
                    Text(takenUnits == 0 ? "Sin tomar" : "\(takenUnits) de \(planned.count) \(planned.unit)")
                        .font(.body(15, weight: .medium)).monospacedDigit()
                        .foregroundStyle(takenUnits == 0 ? Color.mutedForeground
                                         : (takenUnits < planned.count ? Color.carbs : Color.brandText))
                }
                Text("Si te quedaste corto (se acabó el bote), apunta las que tomaste. La pauta no cambia.")
                    .font(.body(11)).foregroundStyle(Color.mutedForeground)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { takenUnits = intake(on: day).map { $0.units ?? planned.count } ?? 0 }
    }

    private func intake(on day: Date) -> SupplementIntake? {
        let key = DayKey.string(day), id = supplement.id
        return try? context.fetch(FetchDescriptor<SupplementIntake>(
            predicate: #Predicate { $0.supplementID == id && $0.dayKey == key })).first
    }

    private func setTaken(_ n: Int, day: Date, planned: Int) {
        takenUnits = n
        let existing = intake(on: day)
        if n == 0 {
            if let existing { context.delete(existing) }
        } else if let existing {
            existing.units = n == planned ? nil : n
        } else {
            // Un día pasado se apunta a mediodía de ese día, no a la hora actual.
            let cal = Calendar.current
            let at = cal.isDateInToday(day) ? Date.now : (cal.date(byAdding: .hour, value: 12, to: day) ?? day)
            let new = SupplementIntake(supplementID: supplement.id, dayKey: DayKey.string(day), takenAt: at)
            new.units = n == planned ? nil : n
            context.insert(new)
        }
        try? context.save()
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
