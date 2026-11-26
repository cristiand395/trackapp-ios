//
//  SkinRoutineEditor.swift
//  TrackApp-IOS
//
//  Mi rutina: pasos EN ORDEN de aplicación por zona (Rostro / Cuerpo) y momento
//  (mañana / noche / semanal). Al tocar un paso se abre su detalle con las opciones
//  de producto priorizadas (marca + modelo) y las notas de uso/seguridad.
//

import SwiftUI
import SwiftData

struct SkinRoutineEditor: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \SkinRoutineStep.order) private var steps: [SkinRoutineStep]
    @State private var zone: SkinZone = .face
    @State private var selected: SkinRoutineStep?

    private func stepsFor(_ time: RoutineTime) -> [SkinRoutineStep] {
        steps.filter { $0.zone == zone && $0.time == time }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Picker("Zona", selection: $zone) {
                    ForEach(SkinZone.allCases) { z in Text(z.label).tag(z) }
                }
                .pickerStyle(.segmented)

                Text(zone == .face
                     ? "Tu rutina en orden de aplicación. Toca un paso para ver sus opciones de producto (marca y modelo) y las notas."
                     : "Cuerpo: pauta propia. El SPF en lo expuesto es lo que de verdad aclara brazos y piernas.")
                    .font(.body(12)).foregroundStyle(Color.mutedForeground)

                if zone == .face { irritationRule }

                ForEach(RoutineTime.allCases) { time in
                    let items = stepsFor(time)
                    if !items.isEmpty { section(time: time, items: items) }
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
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                NavigationLink { SkinProductsView() } label: { Label("Mis productos", systemImage: "shippingbox") }
            }
        }
        .sheet(item: $selected) { step in
            SkinStepDetail(step: step, onDone: { selected = nil })
        }
    }

    /// La regla que evita la sobre-exfoliación (su mayor riesgo).
    private var irritationRule: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.body(13)).foregroundStyle(Color.carbs)
            Text("**Máximo 1 exfoliante activo por noche.** Retinoide, tónico AHA y Exfoliante no se combinan: la irritación genera más manchas.")
                .font(.body(11)).foregroundStyle(Color.mutedForeground)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.carbs.opacity(0.10), in: .rect(cornerRadius: 12))
    }

    private func section(time: RoutineTime, items: [SkinRoutineStep]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(time.label, systemImage: time.icon)
                .font(.body(13, weight: .semibold)).foregroundStyle(Color.mutedForeground)
            Card(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, step in
                        if index > 0 { Divider().overlay(Color.hairline).padding(.leading, 16) }
                        row(step, number: index + 1)
                    }
                }
            }
        }
    }

    private func row(_ step: SkinRoutineStep, number: Int) -> some View {
        Button { selected = step } label: {
            HStack(spacing: 12) {
                Text("\(number)")
                    .font(.body(13, weight: .bold)).monospacedDigit()
                    .foregroundStyle(Color.primaryForeground)
                    .frame(width: 24, height: 24)
                    .background(step.enabled ? Color.brand : Color.mutedForeground, in: .circle)
                VStack(alignment: .leading, spacing: 2) {
                    Text(step.stepName)
                        .font(.body(13, weight: .semibold))
                        .foregroundStyle(step.enabled ? Color.appForeground : Color.mutedForeground)
                    Text(step.product)
                        .font(.body(12)).foregroundStyle(Color.brandText).lineLimit(1)
                    HStack(spacing: 6) {
                        if step.cadence != .daily {
                            Text(step.cadence.label).font(.body(10))
                                .padding(.horizontal, 5).padding(.vertical, 1)
                                .background(Color.muted, in: .capsule)
                                .foregroundStyle(Color.mutedForeground)
                        }
                        if step.spotOnly {
                            Text("solo lesiones").font(.body(10)).foregroundStyle(Color.mutedForeground)
                        }
                        if step.note != nil {
                            Image(systemName: "info.circle").font(.body(10)).foregroundStyle(Color.mutedForeground)
                        }
                    }
                }
                Spacer(minLength: 8)
                Text("\(step.options.count)")
                    .font(.body(11)).foregroundStyle(Color.mutedForeground)
                Image(systemName: "chevron.right").font(.body(12)).foregroundStyle(Color.mutedForeground)
            }
            .padding(14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Detalle del paso: opciones priorizadas + notas

struct SkinStepDetail: View {
    @Bindable var step: SkinRoutineStep
    var onDone: () -> Void
    @Environment(\.modelContext) private var context
    @Query(sort: \SkinProduct.name) private var products: [SkinProduct]
    @State private var shownProduct: SkinProduct?
    @State private var creating = false

    private func product(_ option: ProductOption) -> SkinProduct? {
        products.first { $0.id == option.productID }
    }

    /// Productos de la biblioteca que aún no son opción de este paso.
    private var addable: [SkinProduct] {
        products.filter { p in !step.options.contains { $0.productID == p.id } }
    }

    private func add(_ p: SkinProduct) {
        var options = step.options
        options.append(ProductOption(name: p.name, priority: (options.map(\.priority).max() ?? 0) + 1, productID: p.id))
        step.options = options
        try? context.save()
    }

    private func remove(_ option: ProductOption) {
        step.options = step.options.filter { $0.id != option.id }
        try? context.save()
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // Cabecera
                    VStack(alignment: .leading, spacing: 4) {
                        Text(step.stepName).font(.display(24)).foregroundStyle(Color.appForeground)
                        HStack(spacing: 6) {
                            Label(step.time.label, systemImage: step.time.icon)
                            Text("·")
                            Text(step.cadence.label)
                            if step.spotOnly { Text("· solo lesiones") }
                        }
                        .font(.body(12)).foregroundStyle(Color.mutedForeground)
                    }

                    if let note = step.note {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "info.circle.fill")
                                .font(.body(14)).foregroundStyle(Color.brandText)
                            Text(note).font(.body(12)).foregroundStyle(Color.appForeground)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.brand.opacity(0.08), in: .rect(cornerRadius: Radius.base))
                    }

                    Text("OPCIONES (toca para elegir la que usas)")
                        .font(.body(11, weight: .semibold)).tracking(0.8)
                        .foregroundStyle(Color.mutedForeground)

                    ForEach(step.options) { option in
                        optionCard(option)
                            .contextMenu {
                                Button("Quitar de este paso", systemImage: "minus.circle", role: .destructive) { remove(option) }
                            }
                    }

                    Menu {
                        ForEach(addable) { p in Button(p.name) { add(p) } }
                        Divider()
                        Button("Nuevo producto…", systemImage: "plus") { creating = true }
                    } label: {
                        Label("Añadir producto a este paso", systemImage: "plus.circle")
                            .font(.body(13, weight: .medium)).foregroundStyle(Color.brandText)
                    }

                    Toggle("Paso activo en mi rutina", isOn: Binding(
                        get: { step.enabled }, set: { step.enabled = $0; try? context.save() }))
                        .tint(Color.brand)
                        .font(.body(14))
                        .padding(.top, 4)
                }
                .padding(.horizontal, Metrics.hPadding)
                .padding(.vertical, 16)
            }
            .background(Color.appBackground)
            .navigationTitle("Paso de rutina")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { try? context.save(); onDone() }
                }
            }
        }
        .presentationDetents([.large])
        .sheet(item: $shownProduct) { SkinProductDetail(product: $0) }
        .sheet(isPresented: $creating) { SkinProductEditor(product: nil, onSaved: add) }
    }

    private func optionCard(_ option: ProductOption) -> some View {
        let p = product(option)
        let name = p?.name ?? option.name
        let actives = (p?.actives).flatMap { $0.isEmpty ? nil : $0 } ?? option.actives
        let owned = p?.owned ?? option.owned
        let isChosen = step.product == name || name.contains(step.product) || step.product.contains(name)
        let discarded = (option.note?.contains("❌") ?? false) || (option.note?.contains("⛔") ?? false)
        return Button {
            guard !discarded else { return }
            step.product = name
            if let actives { step.activeIngredient = actives }
            try? context.save()
        } label: {
            Card(padding: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        // Prioridad
                        Text(priorityLabel(option.priority))
                            .font(.body(9, weight: .bold)).tracking(0.4)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(priorityColor(option.priority).opacity(0.18), in: .capsule)
                            .foregroundStyle(priorityColor(option.priority))
                        if !owned {
                            Text("COMPRAR").font(.body(9, weight: .bold))
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Color.carbs.opacity(0.18), in: .capsule)
                                .foregroundStyle(Color.carbs)
                        }
                        Spacer()
                        if isChosen && !discarded {
                            Label("En uso", systemImage: "checkmark.circle.fill")
                                .font(.body(11, weight: .semibold)).foregroundStyle(Color.protein)
                        }
                        if let p {
                            Button { shownProduct = p } label: {
                                Image(systemName: "info.circle").font(.body(16)).foregroundStyle(Color.brandText)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Ficha de \(name)")
                        }
                    }
                    HStack(alignment: .top, spacing: 10) {
                    if let p, !p.imageURL.isEmpty { ProductThumb(url: p.imageURL, size: 44) }
                    Text(name)
                        .font(.body(14, weight: .semibold))
                        .foregroundStyle(discarded ? Color.mutedForeground : Color.appForeground)
                        .strikethrough(discarded)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    if let actives {
                        Text(actives).font(.body(11)).foregroundStyle(Color.mutedForeground)
                    }
                    if let note = option.note {
                        Text(note).font(.body(11))
                            .foregroundStyle(discarded ? Color.destructive : Color.mutedForeground)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func priorityLabel(_ p: Int) -> String {
        switch p {
        case 1: "⭐ 1ª OPCIÓN"
        case 2: "2ª OPCIÓN"
        case 3: "3ª OPCIÓN"
        default: "RESERVA"
        }
    }
    private func priorityColor(_ p: Int) -> Color {
        switch p {
        case 1: .brandText
        case 2: .protein
        default: .mutedForeground
        }
    }
}
