//
//  SkinProductViews.swift
//  TrackApp-IOS
//
//  Biblioteca de productos de piel: lista, ficha (foto, enlace a la tienda,
//  descripción, activos, INCI y en qué pasos se usa) y editor. Mismo aspecto que
//  la ficha de productos de comida.
//

import SwiftUI
import SwiftData

// MARK: - Lista

struct SkinProductsView: View {
    @Query(sort: \SkinProduct.name) private var products: [SkinProduct]
    @State private var selected: SkinProduct?
    @State private var creating = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Cada producto una sola vez. Los pasos de tu rutina lo enlazan desde aquí.")
                    .font(.body(12)).foregroundStyle(Color.mutedForeground)
                Card(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(products.enumerated()), id: \.element.id) { index, product in
                            if index > 0 { Divider().overlay(Color.hairline).padding(.leading, 68) }
                            Button { selected = product } label: { SkinProductRow(product: product) }
                                .buttonStyle(.plain)
                        }
                    }
                }
            }
            .frame(maxWidth: Metrics.contentMaxWidth)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Metrics.hPadding)
            .padding(.vertical, 20)
        }
        .background(Color.appBackground)
        .navigationTitle("Mis productos")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { creating = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Nuevo producto")
            }
        }
        .sheet(item: $selected) { SkinProductDetail(product: $0) }
        .sheet(isPresented: $creating) { SkinProductEditor(product: nil) }
    }
}

struct SkinProductRow: View {
    let product: SkinProduct

    var body: some View {
        HStack(spacing: 12) {
            ProductThumb(url: product.imageURL, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(product.name).font(.body(14, weight: .semibold))
                    .foregroundStyle(Color.appForeground).lineLimit(2)
                let sub = [product.brand, product.actives].filter { !$0.isEmpty }.joined(separator: " · ")
                if !sub.isEmpty {
                    Text(sub).font(.body(11)).foregroundStyle(Color.mutedForeground).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if !product.owned {
                Text("COMPRAR").font(.body(9, weight: .bold))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Color.carbs.opacity(0.18), in: .capsule)
                    .foregroundStyle(Color.carbs)
            }
            Image(systemName: "chevron.right").font(.body(12)).foregroundStyle(Color.mutedForeground)
        }
        .padding(12)
        .contentShape(Rectangle())
    }
}

// MARK: - Ficha

struct SkinProductDetail: View {
    @Bindable var product: SkinProduct
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \SkinRoutineStep.order) private var steps: [SkinRoutineStep]
    @State private var editing = false

    private var usedIn: [SkinRoutineStep] {
        steps.filter { s in s.options.contains { $0.productID == product.id } }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if !product.imageURL.isEmpty {
                        ProductThumb(url: product.imageURL, size: 240).frame(maxWidth: .infinity)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(product.name)
                                .font(.body(22, weight: .semibold))
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            if let url = URL(string: product.productURL), !product.productURL.isEmpty {
                                Link(destination: url) {
                                    Label("Ver producto", systemImage: "arrow.up.right")
                                        .font(.body(13, weight: .semibold))
                                        .labelStyle(.titleAndIcon).fixedSize()
                                }
                                .foregroundStyle(Color.brandText)
                            }
                        }
                        HStack(spacing: 6) {
                            if !product.store.isEmpty { tag(product.store, filled: true) }
                            if !product.brand.isEmpty,
                               product.brand.localizedCaseInsensitiveCompare(product.store) != .orderedSame {
                                tag(product.brand, filled: false)
                            }
                            tag(product.owned ? "En casa" : "Por comprar", filled: false)
                        }
                    }

                    if !product.details.isEmpty { section("Descripción") { text(product.details) } }
                    if !product.actives.isEmpty { section("Activos") { text(product.actives) } }
                    if !product.ingredients.isEmpty {
                        section("Ingredientes (INCI)") { text(product.ingredients).textSelection(.enabled) }
                    }
                    if !usedIn.isEmpty {
                        section("En tu rutina") {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(usedIn) { s in
                                    Label("\(s.zone.label) · \(s.time.label) · \(s.stepName)", systemImage: s.time.icon)
                                        .font(.body(13))
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, Metrics.hPadding)
                .padding(.vertical, 16)
            }
            .background(Color.appBackground)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } }
                ToolbarItem(placement: .primaryAction) { Button("Editar") { editing = true } }
            }
            .sheet(isPresented: $editing) {
                SkinProductEditor(product: product, onDeleted: { dismiss() })
            }
        }
    }

    private func text(_ s: String) -> some View {
        Text(s).font(.body(13)).fixedSize(horizontal: false, vertical: true)
    }

    private func tag(_ text: String, filled: Bool) -> some View {
        Text(text)
            .font(.body(12, weight: .semibold))
            .padding(.horizontal, 10).padding(.vertical, 4)
            .foregroundStyle(filled ? Color.white : Color.brandText)
            .background(filled ? Color.brandText : Color.brandText.opacity(0.12), in: .capsule)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.body(11, weight: .semibold)).tracking(0.8)
                .foregroundStyle(Color.mutedForeground)
            Card(padding: 12) { content().frame(maxWidth: .infinity, alignment: .leading) }
        }
    }
}

// MARK: - Editor

struct SkinProductEditor: View {
    /// nil = producto nuevo.
    let product: SkinProduct?
    var onSaved: ((SkinProduct) -> Void)? = nil
    var onDeleted: (() -> Void)? = nil

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var steps: [SkinRoutineStep]

    @State private var name = ""
    @State private var brand = ""
    @State private var store = ""
    @State private var productURL = ""
    @State private var imageURL = ""
    @State private var details = ""
    @State private var actives = ""
    @State private var ingredients = ""
    @State private var owned = true
    @State private var importing = false
    @State private var importNote: String?
    @State private var confirmDelete = false

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if !imageURL.isEmpty {
                        ProductThumb(url: imageURL, size: 160).frame(maxWidth: .infinity)
                    }
                    field("Enlace del producto") { linkFields }
                    field("Nombre") {
                        TextField("Marca + modelo exacto", text: $name).font(.body(15, weight: .medium))
                    }
                    field("Marca y tienda") {
                        HStack(spacing: 8) {
                            TextField("Marca", text: $brand).font(.body(13))
                            TextField("Tienda", text: $store).font(.body(13))
                        }
                    }
                    field("Descripción") {
                        TextField("Para qué sirve, textura, formato", text: $details, axis: .vertical)
                            .font(.body(13)).lineLimit(2...8)
                    }
                    field("Activos") {
                        TextField("Ej.: tretinoína + clindamicina", text: $actives, axis: .vertical)
                            .font(.body(13))
                    }
                    field("Ingredientes (INCI)") {
                        TextField("Lista del envase, en orden", text: $ingredients, axis: .vertical)
                            .font(.body(12)).lineLimit(3...12)
                    }
                    Toggle("Lo tengo en casa", isOn: $owned).tint(Color.brand).font(.body(14))

                    if product != nil {
                        Button("Borrar producto", role: .destructive) { confirmDelete = true }
                            .font(.body(14)).frame(maxWidth: .infinity).padding(.top, 8)
                    }
                }
                .padding(.horizontal, Metrics.hPadding)
                .padding(.vertical, 16)
            }
            .background(Color.appBackground)
            .navigationTitle(product == nil ? "Nuevo producto" : "Editar producto")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar", action: save).disabled(trimmedName.isEmpty)
                }
            }
            .confirmationDialog("¿Borrar este producto?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Borrar", role: .destructive, action: delete)
            } message: {
                Text("Se quita también de los pasos de tu rutina. Los días ya registrados no cambian.")
            }
            .onAppear(perform: load)
        }
    }

    private var linkFields: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("https://…", text: $productURL)
                .font(.body(13)).keyboardType(.URL)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            Button(action: importFromLink) {
                if importing { ProgressView().controlSize(.small) }
                else { Label("Traer foto y datos de la página", systemImage: "arrow.down.circle") }
            }
            .font(.body(13, weight: .medium))
            .foregroundStyle(Color.brandText)
            .disabled(importing || productURL.trimmingCharacters(in: .whitespaces).isEmpty)
            if let importNote {
                Text(importNote).font(.body(11)).foregroundStyle(Color.mutedForeground)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Divider().overlay(Color.hairline)
            TextField("URL de la foto", text: $imageURL)
                .font(.body(12)).foregroundStyle(Color.mutedForeground)
                .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
        }
    }

    private func load() {
        guard let p = product else { return }
        name = p.name; brand = p.brand; store = p.store; productURL = p.productURL
        imageURL = p.imageURL; details = p.details; actives = p.actives
        ingredients = p.ingredients; owned = p.owned
    }

    /// Rellena la foto siempre y el resto solo si está vacío: no pisa lo que ya escribiste.
    private func importFromLink() {
        importing = true
        importNote = nil
        Task {
            defer { importing = false }
            do {
                let meta = try await StoreProductClient.pageMeta(productURL)
                if !meta.imageURL.isEmpty { imageURL = meta.imageURL }
                if trimmedName.isEmpty { name = meta.title }
                if details.isEmpty { details = meta.summary }
                if store.isEmpty { store = meta.siteName }
                importNote = meta.imageURL.isEmpty
                    ? "La página no trae foto: pega la URL de la imagen a mano."
                    : "Revisa el nombre: algunas tiendas añaden su eslogan."
            } catch {
                importNote = "La página no se pudo leer (algunas tiendas, como Amazon, bloquean apps). Rellena los datos a mano."
            }
        }
    }

    private func save() {
        let p = product ?? SkinProduct(name: trimmedName)
        if product == nil { context.insert(p) }
        p.name = trimmedName
        p.brand = brand.trimmingCharacters(in: .whitespacesAndNewlines)
        p.store = store.trimmingCharacters(in: .whitespacesAndNewlines)
        p.productURL = productURL.trimmingCharacters(in: .whitespacesAndNewlines)
        p.imageURL = imageURL.trimmingCharacters(in: .whitespacesAndNewlines)
        p.details = details.trimmingCharacters(in: .whitespacesAndNewlines)
        p.actives = actives.trimmingCharacters(in: .whitespacesAndNewlines)
        p.ingredients = ingredients.trimmingCharacters(in: .whitespacesAndNewlines)
        p.owned = owned
        p.propagateName(to: steps)
        try? context.save()
        onSaved?(p)
        dismiss()
    }

    private func delete() {
        guard let p = product else { return }
        p.detach(from: steps)
        // Cierra la ficha antes de borrar para que no se pinte un producto ya borrado.
        onDeleted?()
        dismiss()
        context.delete(p)
        try? context.save()
    }

    private func field<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased())
                .font(.body(11, weight: .semibold)).tracking(0.8)
                .foregroundStyle(Color.mutedForeground)
            content()
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.card, in: .rect(cornerRadius: Radius.base))
                .overlay(RoundedRectangle(cornerRadius: Radius.base).strokeBorder(Color.hairline))
        }
    }
}
