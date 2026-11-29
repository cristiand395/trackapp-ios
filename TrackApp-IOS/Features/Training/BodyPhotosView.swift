//
//  BodyPhotosView.swift
//  TrackApp-IOS
//
//  Fotos de progreso del cuerpo: la sesión del día (de frente, de perfil y de
//  espaldas), comparar dos fechas lado a lado con el peso y la cintura de esos
//  días, y la lista de sesiones. En recomposición la báscula apenas se mueve:
//  las fotos y la cintura son las que enseñan el cambio.
//

import PhotosUI
import SwiftUI

struct BodyPhotosView: View {
    @Environment(HealthMetricsStore.self) private var health
    @State private var days: [String] = []
    @State private var sessionDate = Date.now
    @State private var before = ""
    @State private var after = ""
    @State private var pose: BodyPose = .front
    @State private var slot: BodyPose?
    @State private var camera: BodyPose?
    @State private var pick: PhotosPickerItem?
    @State private var showPicker = false
    /// Pose de la foto que se elige en Fotos (no se borra al cerrarse el selector).
    @State private var pickPose: BodyPose = .front
    @State private var toDelete: String?
    @State private var version = 0
    @State private var error: String?

    private var sessionDay: String { DayKey.string(sessionDate) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Metrics.sectionSpacing) {
                sessionCard
                if let error { Text(error).font(.body(13)).foregroundStyle(Color.destructive) }

                if days.count >= 2 {
                    SectionHeader("Comparar")
                    compareCard
                }

                if !days.isEmpty {
                    SectionHeader("Sesiones")
                    ForEach(days, id: \.self) { sessionRow($0) }
                }
            }
            .frame(maxWidth: Metrics.contentMaxWidth)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, Metrics.hPadding)
            .padding(.vertical, 20)
        }
        .screenBackground()
        .navigationTitle("Fotos del cuerpo")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: reload)
        .confirmationDialog(slot?.label ?? "", isPresented: Binding(get: { slot != nil }, set: { if !$0 { slot = nil } }),
                            titleVisibility: .visible, presenting: slot) { p in
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button("Hacer foto") { camera = p }
            }
            Button("Elegir de Fotos") { pickPose = p; showPicker = true }
        } message: { p in Text(p.hint) }
        .fullScreenCover(item: $camera) { p in
            CameraPicker { img in store(img, pose: p) }.ignoresSafeArea()
        }
        .photosPicker(isPresented: $showPicker, selection: $pick, matching: .images)
        .onChange(of: pick) { _, item in
            guard let item else { return }
            let p = pickPose
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) {
                    store(img, pose: p)
                } else {
                    error = "No se pudo leer la foto elegida."
                }
                pick = nil
            }
        }
        .confirmationDialog("¿Borrar las fotos de este día?", isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }),
                            titleVisibility: .visible) {
            Button("Borrar", role: .destructive) {
                if let d = toDelete { BodyPhotoStore.delete(day: d) }
                toDelete = nil
                reload()
            }
        } message: { Text("Se borran del iPhone y no se pueden recuperar.") }
    }

    private func reload() {
        days = BodyPhotoStore.days()
        version += 1
        if !days.contains(after) { after = days.first ?? "" }
        if !days.contains(before) { before = days.last ?? "" }
    }

    private func store(_ image: UIImage, pose: BodyPose) {
        do {
            try BodyPhotoStore.save(image, day: sessionDay, pose: pose)
            error = nil
        } catch {
            self.error = "No se pudo guardar la foto: \(error.localizedDescription)"
        }
        reload()
    }

    // MARK: Sesión

    private var sessionCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Sesión").font(.display(22)).foregroundStyle(Color.appForeground)
                Spacer()
                DatePicker("Fecha", selection: $sessionDate, in: ...Date(), displayedComponents: .date)
                    .labelsHidden()
            }
            HStack(spacing: 10) {
                ForEach(BodyPose.allCases) { p in
                    Button { slot = p } label: { thumb(BodyPhotoStore.thumbnail(day: sessionDay, pose: p), label: p.label) }
                        .buttonStyle(.plain)
                }
            }
            .id(version)
            Text(lastText + " Misma luz, mismo sitio y misma ropa; por la mañana, en ayunas y antes de entrenar. Móvil a la altura del pecho, a 2-3 m, con temporizador o en un espejo.")
                .font(.body(12)).foregroundStyle(Color.mutedForeground)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .background(Color.card, in: .rect(cornerRadius: Radius.card))
    }

    private var lastText: String {
        guard let n = BodyPhotoStore.daysSinceLast() else { return "Primera sesión: sirve de punto de partida." }
        if n == 0 { return "Hoy ya hay fotos." }
        return n >= BodyPhotoStore.intervalDays ? "Última sesión hace \(n) días: toca otra (cada 4 semanas)."
            : "Última sesión hace \(n) días; la siguiente, a las 4 semanas."
    }

    private func thumb(_ image: UIImage?, label: String) -> some View {
        VStack(spacing: 6) {
            photoBox(image, radius: 12) {
                Image(systemName: "camera.fill").font(.body(20)).foregroundStyle(Color.mutedForeground)
            }
            Text(label).font(.body(12, weight: .medium)).foregroundStyle(Color.appForeground)
        }
    }

    // MARK: Comparar

    private var compareCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Pose", selection: $pose) {
                ForEach(BodyPose.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            HStack(alignment: .top, spacing: 10) {
                comparePane(title: "Antes", day: $before)
                comparePane(title: "Después", day: $after)
            }
            if let delta = deltaText { Text(delta).font(.body(13, weight: .medium)).foregroundStyle(Color.appForeground) }
        }
        .padding(16)
        .background(Color.card, in: .rect(cornerRadius: Radius.card))
    }

    private func comparePane(title: String, day: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Menu {
                ForEach(days, id: \.self) { d in Button(label(d)) { day.wrappedValue = d } }
            } label: {
                Label("\(title): \(label(day.wrappedValue))", systemImage: "chevron.up.chevron.down")
                    .font(.body(13, weight: .semibold))
            }
            photoBox(BodyPhotoStore.thumbnail(day: day.wrappedValue, pose: pose, side: 1200), radius: 12) {
                Text("Sin foto").font(.body(12)).foregroundStyle(Color.mutedForeground)
            }
            .id("\(day.wrappedValue)-\(pose.rawValue)-\(version)")
            Text(metrics(day.wrappedValue)).font(.body(12)).foregroundStyle(Color.mutedForeground)
        }
        .frame(maxWidth: .infinity)
    }

    /// Peso y cintura más cercanos a ese día (hasta 7 días antes o después).
    private func near(_ day: String) -> (kg: Double?, waist: Double?) {
        guard let date = DayKey.date(day) else { return (nil, nil) }
        let week: TimeInterval = 7 * 86_400
        let kg = health.weighIns.filter { abs($0.date.timeIntervalSince(date)) <= week }
            .min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }?.weightKg
        let waist = health.waistSamples.filter { abs($0.date.timeIntervalSince(date)) <= week }
            .min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }?.cm
        return (kg, waist)
    }

    private func metrics(_ day: String) -> String {
        let m = near(day)
        let parts = [m.kg.map { "\(Fmt.decimal($0)) kg" }, m.waist.map { "cintura \(Fmt.decimal($0)) cm" }].compactMap { $0 }
        return parts.isEmpty ? "Sin peso ni cintura esos días" : parts.joined(separator: " · ")
    }

    private var deltaText: String? {
        let a = near(before), b = near(after)
        var parts: [String] = []
        if let x = a.kg, let y = b.kg { parts.append("peso \(signed(y - x)) kg") }
        if let x = a.waist, let y = b.waist { parts.append("cintura \(signed(y - x)) cm") }
        guard !parts.isEmpty, before != after else { return nil }
        return "Entre las dos: " + parts.joined(separator: ", ") + "."
    }

    private func signed(_ v: Double) -> String { (v > 0 ? "+" : "") + Fmt.decimal(v) }

    // MARK: Sesiones

    private func sessionRow(_ day: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(label(day)).font(.body(15, weight: .semibold)).foregroundStyle(Color.appForeground)
                Text(metrics(day)).font(.body(12)).foregroundStyle(Color.mutedForeground)
                Spacer()
                Button { toDelete = day } label: { Image(systemName: "trash").foregroundStyle(Color.destructive) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Borrar las fotos del \(label(day))")
            }
            HStack(spacing: 8) {
                ForEach(BodyPose.allCases) { p in
                    photoBox(BodyPhotoStore.thumbnail(day: day, pose: p), radius: 8) { EmptyView() }
                }
            }
            .id(version)
        }
        .padding(12)
        .background(Color.card, in: .rect(cornerRadius: Radius.base))
    }

    /// Marco 3:4 fijo: la foto lo rellena sin cambiar el tamaño (una apaisada no desborda).
    private func photoBox<P: View>(_ image: UIImage?, radius: CGFloat, @ViewBuilder placeholder: () -> P) -> some View {
        Color.muted
            .aspectRatio(3 / 4, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .overlay {
                if let image { Image(uiImage: image).resizable().scaledToFill() } else { placeholder() }
            }
            .clipShape(.rect(cornerRadius: radius))
    }

    private func label(_ day: String) -> String {
        DayKey.date(day).map { Fmt.shortDate($0) } ?? day
    }
}
