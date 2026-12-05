//
//  SkinPhotoCapture.swift
//  TrackApp-IOS
//
//  Sesión de fotos de la piel: cámara frontal a pantalla completa con una
//  silueta guía y la foto anterior del mismo ángulo en transparencia, para
//  repetir siempre el mismo encuadre. Recorre los cinco ángulos en orden.
//

import SwiftUI
import AVFoundation
import PhotosUI

struct SkinPhotoCaptureView: View {
    @Environment(\.dismiss) private var dismiss
    let day: String
    var onFinish: () -> Void = {}

    @State private var camera = SkinCamera()
    @State private var index = 0
    @State private var shot: UIImage?
    @State private var ghost: UIImage?
    @State private var showGhost = true
    @State private var pick: PhotosPickerItem?
    @State private var error: String?

    private var angle: SkinPhotoAngle { SkinPhotoAngle.allCases[index] }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black
                if let shot {
                    Image(uiImage: shot).resizable().scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height).clipped()
                } else if camera.available {
                    CameraPreview(session: camera.session)
                    if showGhost, let ghost {
                        // Misma proporción y mismo relleno que la vista previa: encaja píxel a píxel.
                        Image(uiImage: ghost).resizable().scaledToFill()
                            .frame(width: geo.size.width, height: geo.size.height).clipped()
                            .opacity(0.35)
                            .allowsHitTesting(false)
                    }
                    FaceGuide(turn: angle.turn).allowsHitTesting(false)
                } else {
                    unavailable
                }
            }
            .ignoresSafeArea()
            .overlay(alignment: .top) { topBar }
            .overlay(alignment: .bottom) { controls }
        }
        .statusBarHidden()
        .task { await camera.start() }
        .onDisappear { camera.stop() }
        .onChange(of: index, initial: true) { _, _ in
            ghost = SkinPhotoStore.previous(angle: angle, before: day)
        }
        .onChange(of: pick) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) {
                    shot = img
                }
                pick = nil
            }
        }
        .alert("No se pudo guardar", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(error ?? "") }
    }

    // MARK: - Barras

    private var topBar: some View {
        VStack(spacing: 8) {
            HStack {
                Button("Cerrar") { dismiss() }
                Spacer()
                Text("\(index + 1) de \(SkinPhotoAngle.allCases.count)").monospacedDigit()
                Spacer()
                Button {
                    showGhost.toggle()
                } label: {
                    Image(systemName: showGhost ? "person.crop.rectangle.stack.fill" : "person.crop.rectangle.stack")
                }
                .disabled(ghost == nil)
                .opacity(ghost == nil ? 0.3 : 1)
                .accessibilityLabel(showGhost ? "Ocultar foto anterior" : "Mostrar foto anterior")
            }
            .font(.body(16, weight: .semibold))
            VStack(spacing: 2) {
                Text(angle.label).font(.body(17, weight: .semibold))
                Text(shot == nil ? angle.hint : "¿Se ve bien? Misma luz, sin flash, cara limpia.")
                    .font(.body(13)).multilineTextAlignment(.center)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20).padding(.vertical, 12)
        .background(.black.opacity(0.45))
    }

    @ViewBuilder
    private var controls: some View {
        HStack(alignment: .center) {
            if shot != nil {
                Button("Repetir") { shot = nil }
                    .buttonStyle(SecondaryButtonStyle())
                Button(index == SkinPhotoAngle.allCases.count - 1 ? "Guardar y acabar" : "Usar") { keep() }
                    .buttonStyle(PrimaryButtonStyle())
            } else {
                PhotosPicker(selection: $pick, matching: .images) {
                    Image(systemName: "photo.on.rectangle").font(.body(22))
                        .frame(width: 52, height: 52)
                }
                .accessibilityLabel("Elegir de la fototeca")
                Spacer()
                Button {
                    camera.capture { shot = $0 }
                } label: {
                    Circle().strokeBorder(.white, lineWidth: 4)
                        .frame(width: 76, height: 76)
                        .overlay(Circle().fill(.white).padding(8))
                }
                .disabled(!camera.available)
                .accessibilityLabel("Hacer foto")
                Spacer()
                Button {
                    if index < SkinPhotoAngle.allCases.count - 1 { index += 1 } else { finish() }
                } label: {
                    Text("Saltar").font(.body(15, weight: .medium)).frame(width: 52, height: 52)
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 24).padding(.vertical, 20)
        .background(.black.opacity(0.45))
    }

    private var unavailable: some View {
        VStack(spacing: 12) {
            Image(systemName: "camera.fill").font(.system(size: 40))
            Text(camera.denied
                 ? "Sin permiso de cámara. Actívalo en Ajustes › TrackApp, o elige una foto de la fototeca."
                 : "Cámara no disponible. Elige una foto de la fototeca.")
                .font(.body(14)).multilineTextAlignment(.center)
        }
        .foregroundStyle(.white.opacity(0.8))
        .padding(40)
    }

    // MARK: - Guardar

    private func keep() {
        guard let shot else { return }
        do {
            try SkinPhotoStore.save(shot, day: day, angle: angle)
        } catch {
            self.error = error.localizedDescription
            return
        }
        self.shot = nil
        if index < SkinPhotoAngle.allCases.count - 1 { index += 1 } else { finish() }
    }

    private func finish() {
        onFinish()
        dismiss()
    }
}

// MARK: - Silueta guía

/// Óvalo de la cara, línea de los ojos y eje de la nariz, desplazados según el giro.
private struct FaceGuide: View {
    let turn: CGFloat

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width * (0.62 - abs(turn) * 0.1)
            let h = geo.size.width * 0.86
            let cx = geo.size.width / 2 + turn * geo.size.width * 0.04
            let cy = geo.size.height * 0.46
            let dash = StrokeStyle(lineWidth: 2, dash: [8, 6])
            ZStack {
                Ellipse().stroke(.white.opacity(0.85), style: dash)
                    .frame(width: w, height: h)
                    .position(x: cx, y: cy)
                Path { p in
                    p.move(to: CGPoint(x: cx - w * 0.42, y: cy - h * 0.08))
                    p.addLine(to: CGPoint(x: cx + w * 0.42, y: cy - h * 0.08))
                    let nose = cx + turn * w * 0.4
                    p.move(to: CGPoint(x: nose, y: cy - h * 0.2))
                    p.addLine(to: CGPoint(x: nose, y: cy + h * 0.22))
                }
                .stroke(.white.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [4, 6]))
            }
        }
    }
}

// MARK: - Cámara

@Observable
final class SkinCamera: NSObject, AVCapturePhotoCaptureDelegate {
    @ObservationIgnored let session = AVCaptureSession()
    @ObservationIgnored private let output = AVCapturePhotoOutput()
    @ObservationIgnored private let queue = DispatchQueue(label: "skin.camera")
    @ObservationIgnored private var onPhoto: ((UIImage) -> Void)?
    private(set) var available = false
    private(set) var denied = false

    func start() async {
        var granted = AVCaptureDevice.authorizationStatus(for: .video) == .authorized
        if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined {
            granted = await AVCaptureDevice.requestAccess(for: .video)
        }
        denied = !granted
        guard granted,
              let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front),
              let input = try? AVCaptureDeviceInput(device: device) else { return }
        let session = session, output = output
        let ok: Bool = await withCheckedContinuation { cont in
            queue.async {
                session.beginConfiguration()
                session.sessionPreset = .photo   // 4:3, igual que las fotos guardadas
                guard session.canAddInput(input), session.canAddOutput(output) else {
                    session.commitConfiguration(); cont.resume(returning: false); return
                }
                session.addInput(input)
                session.addOutput(output)
                if let c = output.connection(with: .video) {
                    // Guardada como se ve en pantalla (espejo): la foto fantasma encaja con la vista previa.
                    c.automaticallyAdjustsVideoMirroring = false
                    c.isVideoMirrored = true
                    if c.isVideoRotationAngleSupported(90) { c.videoRotationAngle = 90 }
                }
                session.commitConfiguration()
                session.startRunning()
                cont.resume(returning: true)
            }
        }
        available = ok
    }

    func stop() {
        let session = session
        queue.async { session.stopRunning() }
    }

    func capture(_ done: @escaping (UIImage) -> Void) {
        guard available else { return }
        onPhoto = done
        let settings = AVCapturePhotoSettings()
        settings.flashMode = .off
        output.capturePhoto(with: settings, delegate: self)
    }

    // AVFoundation llama desde su propia cola: se vuelve al hilo principal para entregar la foto.
    nonisolated func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        guard let data = photo.fileDataRepresentation() else { return }
        Task { @MainActor [weak self] in
            guard let self, let image = UIImage(data: data) else { return }
            onPhoto?(image)
            onPhoto = nil
        }
    }
}

private struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.preview.session = session
        view.preview.videoGravity = .resizeAspectFill
        if let c = view.preview.connection, c.isVideoRotationAngleSupported(90) { c.videoRotationAngle = 90 }
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}
}
