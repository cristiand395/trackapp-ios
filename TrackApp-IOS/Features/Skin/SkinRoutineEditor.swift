//
//  SkinRoutineEditor.swift
//  TrackApp-IOS
//
//  Editor de la rutina de piel: pasos AM/PM (producto, activo, cadencia), añadir,
//  activar/desactivar, borrar. Fuente de verdad de la rutina del dermatólogo.
//

import SwiftUI
import SwiftData

struct SkinRoutineEditor: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \SkinRoutineStep.order) private var steps: [SkinRoutineStep]
    @State private var editing: SkinRoutineStep?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Tu rutina la marca tu dermatólogo. Aquí solo la reflejas para el seguimiento; los cambios de tratamiento consúltalos con él.")
                    .font(.body(12)).foregroundStyle(Color.mutedForeground)

                ForEach(RoutineTime.allCases) { time in
                    section(time)
                }
            }
            .frame(maxWidth: Metrics.contentMaxWidth)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Metrics.hPadding)
            .padding(.vertical, 20)
        }
        .background(Color.appBackground)
        .navigationTitle("Mi rutina")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { step in
            SkinStepEditor(step: step, onDone: { editing = nil })
        }
    }

    private func section(_ time: RoutineTime) -> some View {
        let items = steps.filter { $0.time == time }
        return VStack(alignment: .leading, spacing: 8) {
            Label(time.label, systemImage: time.icon)
                .font(.body(13, weight: .semibold)).foregroundStyle(Color.mutedForeground)
            Card(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, step in
                        if index > 0 { Divider().overlay(Color.hairline).padding(.leading, 16) }
                        row(step)
                    }
                    Divider().overlay(Color.hairline).padding(.leading, 16)
                    Button { addStep(time) } label: {
                        Label("Añadir paso", systemImage: "plus")
                            .font(.body(13, weight: .medium)).foregroundStyle(Color.brandText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func row(_ step: SkinRoutineStep) -> some View {
        Button { editing = step } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(step.product).font(.body(14, weight: .medium))
                        .foregroundStyle(step.enabled ? Color.appForeground : Color.mutedForeground)
                        .lineLimit(1)
                    Text([step.activeIngredient, step.cadence.label, step.spotOnly ? "solo lesiones" : nil]
                        .compactMap { $0 }.joined(separator: " · "))
                        .font(.body(11)).foregroundStyle(Color.mutedForeground)
                }
                Spacer(minLength: 8)
                Toggle("", isOn: Binding(get: { step.enabled }, set: { step.enabled = $0; try? context.save() }))
                    .labelsHidden().tint(Color.brand)
                Button { context.delete(step); try? context.save() } label: {
                    Image(systemName: "trash").font(.body(13)).foregroundStyle(Color.destructive)
                }
                .buttonStyle(.plain)
            }
            .padding(14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func addStep(_ time: RoutineTime) {
        let order = (steps.filter { $0.time == time }.map(\.order).max() ?? -1) + 1
        let step = SkinRoutineStep(time: time, order: order, product: "Nuevo paso")
        context.insert(step)
        try? context.save()
        editing = step
    }
}

struct SkinStepEditor: View {
    @Bindable var step: SkinRoutineStep
    var onDone: () -> Void
    @Environment(\.modelContext) private var context

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    field("Producto") { TextField("Producto", text: $step.product).font(.body(15, weight: .medium)) }
                    field("Activo (opcional)") {
                        TextField("ej: tretinoína", text: Binding(
                            get: { step.activeIngredient ?? "" },
                            set: { step.activeIngredient = $0.isEmpty ? nil : $0 })).font(.body(14))
                    }
                    Picker("Momento", selection: Binding(get: { step.time }, set: { step.time = $0 })) {
                        ForEach(RoutineTime.allCases) { t in Text(t.label).tag(t) }
                    }.pickerStyle(.segmented)
                    Picker("Cadencia", selection: Binding(get: { step.cadence }, set: { step.cadence = $0 })) {
                        ForEach(RoutineCadence.allCases) { c in Text(c.label).tag(c) }
                    }.pickerStyle(.menu)
                    Toggle("Solo en las lesiones", isOn: Binding(get: { step.spotOnly }, set: { step.spotOnly = $0 }))
                        .tint(Color.brand)
                }
                .padding(.horizontal, Metrics.hPadding).padding(.vertical, 16)
            }
            .background(Color.appBackground)
            .scrollDismissesKeyboard(.interactively)
            .keyboardDoneToolbar()
            .navigationTitle("Paso de rutina")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Listo") { try? context.save(); onDone() } }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func field<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased()).font(.body(11, weight: .semibold)).tracking(0.8).foregroundStyle(Color.mutedForeground)
            content()
                .padding(12)
                .background(Color.card, in: .rect(cornerRadius: Radius.base))
                .overlay(RoundedRectangle(cornerRadius: Radius.base).strokeBorder(Color.hairline))
        }
    }
}
