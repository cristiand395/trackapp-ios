//
//  BodyPhotoStore.swift
//  TrackApp-IOS
//
//  Fotos de progreso del cuerpo (recomposición): una sesión por día, de frente,
//  de perfil y de espaldas. JPEG en Application Support/BodyPhotos/AAAA-MM-DD/
//  <pose>.jpg, fuera de SwiftData (sin migración) y fuera de Supabase: solo en el
//  iPhone, su copia de iCloud y lo que tools/pull-data.sh se trae al Mac.
//
//  shortcut: repite el patrón de SkinPhotoStore (sesión de Piel, aún sin commit);
//  unificar ambos en un almacén de fotos común cuando ese trabajo esté cerrado.
//

import UIKit

enum BodyPose: String, CaseIterable, Identifiable {
    case front, side, back
    var id: String { rawValue }

    var label: String {
        switch self {
        case .front: "De frente"
        case .side: "De perfil"
        case .back: "De espaldas"
        }
    }

    var hint: String {
        switch self {
        case .front: "Brazos sueltos a los lados, relajado, sin meter tripa."
        case .side: "Perfil derecho, brazos delante o sueltos, postura natural."
        case .back: "De espaldas, brazos sueltos a los lados."
        }
    }
}

enum BodyPhotoStore {
    static let maxPixels: CGFloat = 2048
    /// Cada cuántos días toca una sesión (recomposición: los cambios tardan semanas en verse).
    static let intervalDays = 28

    static var root: URL {
        URL.applicationSupportDirectory.appending(path: "BodyPhotos", directoryHint: .isDirectory)
    }

    static func url(day: String, pose: BodyPose) -> URL {
        root.appending(path: day, directoryHint: .isDirectory).appending(path: "\(pose.rawValue).jpg")
    }

    /// Días con al menos una foto, del más reciente al más antiguo.
    static func days() -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path(percentEncoded: false))) ?? []
        return names.filter { name in
            name.count == 10 && BodyPose.allCases.contains {
                FileManager.default.fileExists(atPath: url(day: name, pose: $0).path(percentEncoded: false))
            }
        }
        .sorted(by: >)
    }

    static func image(day: String, pose: BodyPose) -> UIImage? {
        UIImage(contentsOfFile: url(day: day, pose: pose).path(percentEncoded: false))
    }

    /// Miniatura en memoria (las fotos son de 2048 px: decodificarlas en cada pintado pesa).
    nonisolated(unsafe) private static let cache = NSCache<NSString, UIImage>()

    static func thumbnail(day: String, pose: BodyPose, side: CGFloat = 400) -> UIImage? {
        let key = "\(day)/\(pose.rawValue)/\(Int(side))" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard let img = image(day: day, pose: pose) else { return nil }
        let scale = min(1, side / max(img.size.width, img.size.height))
        let thumb = img.preparingThumbnail(of: CGSize(width: img.size.width * scale, height: img.size.height * scale)) ?? img
        cache.setObject(thumb, forKey: key)
        return thumb
    }

    static func save(_ image: UIImage, day: String, pose: BodyPose) throws {
        cache.removeAllObjects()
        let target = url(day: day, pose: pose)
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        guard let data = downscaled(image).jpegData(compressionQuality: 0.85) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try data.write(to: target, options: .atomic)
    }

    static func delete(day: String) {
        cache.removeAllObjects()
        try? FileManager.default.removeItem(at: root.appending(path: day, directoryHint: .isDirectory))
    }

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
