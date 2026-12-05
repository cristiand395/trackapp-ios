//
//  SkinPhotoStore.swift
//  TrackApp-IOS
//
//  Fotos de seguimiento de la piel: una sesión por día con los mismos ángulos.
//  Viven como JPEG en Application Support/SkinPhotos/AAAA-MM-DD/<ángulo>.jpg,
//  fuera de SwiftData (sin migración) y fuera de Supabase: solo en el iPhone,
//  su copia de iCloud y lo que tools/pull-data.sh se trae al Mac.
//

import UIKit

enum SkinPhotoAngle: String, CaseIterable, Identifiable {
    case front, leftThreeQuarter, leftProfile, rightThreeQuarter, rightProfile
    var id: String { rawValue }

    var label: String {
        switch self {
        case .front: "De frente"
        case .leftThreeQuarter: "Tres cuartos izquierda"
        case .leftProfile: "Perfil izquierdo"
        case .rightThreeQuarter: "Tres cuartos derecha"
        case .rightProfile: "Perfil derecho"
        }
    }

    /// Instrucción en pantalla al hacer la foto (la cámara frontal se ve como un espejo).
    var hint: String {
        switch self {
        case .front: "Mira a la cámara, cara dentro del óvalo."
        case .leftThreeQuarter: "Gira la cabeza a tu derecha a medias: se ve la mejilla izquierda."
        case .leftProfile: "Gira la cabeza a tu derecha del todo: perfil izquierdo."
        case .rightThreeQuarter: "Gira la cabeza a tu izquierda a medias: se ve la mejilla derecha."
        case .rightProfile: "Gira la cabeza a tu izquierda del todo: perfil derecho."
        }
    }

    /// Hacia dónde mira la nariz en la imagen (espejo): -1 izquierda, 0 centro, 1 derecha.
    var turn: CGFloat {
        switch self {
        case .front: 0
        case .leftThreeQuarter: -0.5
        case .leftProfile: -1
        case .rightThreeQuarter: 0.5
        case .rightProfile: 1
        }
    }
}

enum SkinPhotoStore {
    /// Lado largo máximo al guardar: de sobra para ver granos y marcas, ~0,5 MB por foto.
    static let maxPixels: CGFloat = 2048
    /// Cada cuántos días toca una sesión (plan de acné: cada 2 semanas).
    static let intervalDays = 14

    static var root: URL {
        URL.applicationSupportDirectory.appending(path: "SkinPhotos", directoryHint: .isDirectory)
    }

    static func url(day: String, angle: SkinPhotoAngle) -> URL {
        root.appending(path: day, directoryHint: .isDirectory).appending(path: "\(angle.rawValue).jpg")
    }

    /// Días con al menos una foto, del más reciente al más antiguo.
    static func days() -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path(percentEncoded: false))) ?? []
        return names.filter { name in
            name.count == 10 && SkinPhotoAngle.allCases.contains {
                FileManager.default.fileExists(atPath: url(day: name, angle: $0).path(percentEncoded: false))
            }
        }
        .sorted(by: >)
    }

    static func image(day: String, angle: SkinPhotoAngle) -> UIImage? {
        UIImage(contentsOfFile: url(day: day, angle: angle).path(percentEncoded: false))
    }

    /// La foto más reciente de ese ángulo anterior a `day` (para la silueta fantasma).
    static func previous(angle: SkinPhotoAngle, before day: String) -> UIImage? {
        for d in days() where d < day {
            if let img = image(day: d, angle: angle) { return img }
        }
        return nil
    }

    static func save(_ image: UIImage, day: String, angle: SkinPhotoAngle) throws {
        let target = url(day: day, angle: angle)
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        guard let data = downscaled(image).jpegData(compressionQuality: 0.85) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try data.write(to: target, options: .atomic)
    }

    static func delete(day: String) {
        try? FileManager.default.removeItem(at: root.appending(path: day, directoryHint: .isDirectory))
    }

    /// Días desde la última sesión hasta hoy; nil si no hay ninguna.
    static func daysSinceLast(today: Date = .now) -> Int? {
        guard let last = days().first, let date = DayKey.date(last) else { return nil }
        let cal = Calendar.current
        return cal.dateComponents([.day], from: cal.startOfDay(for: date), to: cal.startOfDay(for: today)).day
    }

    /// Reescala y deja la orientación aplicada en los píxeles (UIImage.draw la respeta).
    private static func downscaled(_ image: UIImage) -> UIImage {
        let side = max(image.size.width, image.size.height)
        let scale = min(1, maxPixels / side)
        let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}
