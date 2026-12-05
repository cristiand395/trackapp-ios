//
//  SkinPhotosView.swift
//  TrackApp-IOS
//
//  Fotos de seguimiento de la piel: comparar dos fechas del mismo ángulo con
//  una cortinilla que se arrastra, y la lista de sesiones. Se abre desde la
//  tarjeta de fotos de la pestaña Piel.
//

import SwiftUI
import PhotosUI

struct SkinPhotosView: View {
    @State private var days: [String] = []
    @State private var before = ""
    @State private var after = ""
    @State private var angle: SkinPhotoAngle = .front
    @State private var split: CGFloat = 0.5
    @State private var capture = false
    @State private var importing = false
    @State private var toDelete: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Metrics.sectionSpacing) {
                Button { capture = true } label: {
                    Label("Hacer fotos de hoy", systemImage: "camera.fill")
                }
                .buttonStyle(PrimaryButtonStyle())

                if days.count >= 2 {
                    SectionHeader("Comparar")
                    compareCard
                } else if days.count == 1 {
                    Text("Con una segunda sesión podrás comparar dos fechas.")
                        .font(.body(13)).foregroundStyle(Color.mutedForeground)
                }

                if !days.isEmpty {
                    SectionHeader("Sesiones") {
                        Button("Importar") { importing = true }.font(.body(13, weight: .semibold))
                    }
                    ForEach(days, id: \.self) { sessionRow($0) }
                } else {
                    Button("Importar fotos antiguas") { importing = true }
                        .buttonStyle(SecondaryButtonStyle())
                }
            }
            .frame(maxWidth: Metrics.contentMaxWidth)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, Metrics.hPadding)
            .padding(.vertical, 20)
        }
        .screenBackground()
        .navigationTitle("Fotos de la piel")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: reload)
        .fullScreenCover(isPresented: $capture, onDismiss: reload) {
            SkinPhotoCaptureView(day: DayKey.string(.now))
        }
        .sheet(isPresented: $importing, onDismiss: reload) { SkinPhotoImportView() }
        .confirmationDialog("¿Borrar las fotos de este día?", isPresented: Binding(
            get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }), titleVisibility: .visible) {
            Button("Borrar", role: .destructive) {
                if let d = toDelete { SkinPhotoStore.delete(day: d) }
                reload()
            }
        } message: { Text("Se borran del iPhone. La copia del Mac (pull-data) se conserva.") }
    }

    private func reload() {
        days = SkinPhotoStore.days()
        if !days.contains(after) { after = days.first ?? "" }
        if !days.contains(before) || before == after { before = days.last ?? "" }
    }

    // MARK: - Comparar

    private var compareCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Ángulo", selection: $angle) {
                ForEach(SkinPhotoAngle.allCases) { Text(short($0)).tag($0) }
            }
            .pickerStyle(.segmented)

            HStack {
                datePicker("Antes", selection: $before)
                Spacer()
                datePicker("Después", selection: $after)
            }

            WipeCompare(before: SkinPhotoStore.image(day: before, angle: angle),
                        after: SkinPhotoStore.image(day: after, angle: angle),
                        split: $split)
                .aspectRatio(3 / 4, contentMode: .fit)
                .clipShape(.rect(cornerRadius: Radius.base))

            Text("Arrastra la línea: izquierda \(label(before)), derecha \(label(after)).")
                .font(.body(12)).foregroundStyle(Color.mutedForeground)
        }
        .padding(14)
        .background(Color.card, in: .rect(cornerRadius: Radius.card))
    }

    private func datePicker(_ title: String, selection: Binding<String>) -> some View {
        Menu {
            Picker(title, selection: selection) {
                ForEach(days, id: \.self) { Text(label($0)).tag($0) }
            }
        } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(title.uppercased()).font(.body(11, weight: .semibold)).foregroundStyle(Color.mutedForeground)
                Text(label(selection.wrappedValue)).font(.body(15, weight: .semibold)).foregroundStyle(Color.appForeground)
            }
        }
    }

    // MARK: - Sesiones

    private func sessionRow(_ day: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(label(day)).font(.body(15, weight: .semibold)).foregroundStyle(Color.appForeground)
                Spacer()
                // Para pasárselas a un chat de Claude (o a la dermatólogo) sin depender de ninguna API.
                ShareLink(items: SkinPhotoAngle.allCases.map { SkinPhotoStore.url(day: day, angle: $0) }
                    .filter { FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) },
                          subject: Text("Fotos de la piel \(label(day))"),
                          message: Text("Fotos de la piel del \(label(day)): " + SkinPhotoAngle.allCases.map(\.label).joined(separator: ", ") + ".")) {
                    Label("Compartir", systemImage: "square.and.arrow.up")
                        .font(.body(13, weight: .semibold)).foregroundStyle(Color.brandText)
                }
            }
            HStack(spacing: 6) {
                ForEach(SkinPhotoAngle.allCases) { a in
                    Group {
                        if let img = SkinPhotoStore.image(day: day, angle: a) {
                            Image(uiImage: img).resizable().scaledToFill()
                        } else {
                            Color.muted
                        }
                    }
                    .frame(maxWidth: .infinity).aspectRatio(3 / 4, contentMode: .fit)
                    .clipShape(.rect(cornerRadius: 6))
                }
            }
        }
        .padding(12)
        .background(Color.card, in: .rect(cornerRadius: Radius.card))
        .contextMenu {
            Button("Borrar fotos de este día", systemImage: "trash", role: .destructive) { toDelete = day }
        }
    }

    private func label(_ day: String) -> String {
        guard let d = DayKey.date(day) else { return day }
        return d.formatted(.dateTime.day().month(.abbreviated).year().locale(Locale(identifier: "es_ES")))
    }

    private func short(_ a: SkinPhotoAngle) -> String {
        switch a {
        case .front: "Frente"
        case .leftThreeQuarter: "¾ izq"
        case .leftProfile: "Perfil izq"
        case .rightThreeQuarter: "¾ der"
        case .rightProfile: "Perfil der"
        }
    }
}

/// Dos fotos superpuestas; la de antes se ve a la izquierda de la línea.
private struct WipeCompare: View {
    let before: UIImage?
    let after: UIImage?
    @Binding var split: CGFloat

    var body: some View {
        GeometryReader { geo in
            let x = geo.size.width * split
            ZStack(alignment: .leading) {
                photo(after, size: geo.size)
                photo(before, size: geo.size)
                    .mask(alignment: .leading) { Rectangle().frame(width: x) }
                Rectangle().fill(.white).frame(width: 2).offset(x: x - 1)
                Circle().fill(.white).frame(width: 28, height: 28)
                    .overlay(Image(systemName: "arrow.left.and.right").font(.body(12, weight: .bold)).foregroundStyle(.black))
                    .offset(x: x - 14)
            }
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                split = min(1, max(0, v.location.x / geo.size.width))
            })
        }
    }

    @ViewBuilder
    private func photo(_ image: UIImage?, size: CGSize) -> some View {
        if let image {
            Image(uiImage: image).resizable().scaledToFill().frame(width: size.width, height: size.height).clipped()
        } else {
            Color.muted.frame(width: size.width, height: size.height)
                .overlay(Text("Sin foto").font(.body(13)).foregroundStyle(Color.mutedForeground))
        }
    }
}

/// Fotos hechas antes de existir esta pantalla: se eligen en el orden de los ángulos.
private struct SkinPhotoImportView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date.now
    @State private var items: [PhotosPickerItem] = []
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Día de las fotos", selection: $date, in: ...Date.now, displayedComponents: .date)
                Section {
                    PhotosPicker(selection: $items, maxSelectionCount: SkinPhotoAngle.allCases.count,
                                 selectionBehavior: .ordered, matching: .images) {
                        Label(items.isEmpty ? "Elegir fotos" : "\(items.count) elegidas", systemImage: "photo.on.rectangle")
                    }
                } footer: {
                    Text("Elígelas en este orden: " + SkinPhotoAngle.allCases.map(\.label).joined(separator: ", ") + ".")
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("Importar fotos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") { Task { await save() } }.disabled(items.isEmpty || saving)
                }
            }
        }
    }

    private func save() async {
        saving = true
        defer { saving = false }
        let day = DayKey.string(date)
        for (item, angle) in zip(items, SkinPhotoAngle.allCases) {
            guard let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) else {
                error = "No se pudo leer una de las fotos."
                return
            }
            do { try SkinPhotoStore.save(img, day: day, angle: angle) } catch {
                self.error = error.localizedDescription
                return
            }
        }
        dismiss()
    }
}
