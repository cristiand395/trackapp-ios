//
//  RecipePhotoStore.swift
//  TrackApp-IOS
//
//  Foto del plato de cada receta, generada con Gemini (Nano Banana). Se guarda
//  en el bucket privado `recipe-photos` de Supabase (para que llegue a otros
//  equipos) y en caché en disco (para no descargarla cada vez).
//

import Foundation
import Supabase
import UIKit

enum PhotoError: LocalizedError {
    case noGeminiKey
    var errorDescription: String? { "Para la foto del plato hace falta la API key de Gemini (Ajustes)." }
}

@MainActor
enum RecipePhotoStore {
    static let bucket = "recipe-photos"
    private static let dir = URL.cachesDirectory.appending(path: "RecipePhotos", directoryHint: .isDirectory)

    private static func cacheURL(_ meal: SavedMeal) -> URL { dir.appending(path: "\(meal.id.uuidString).jpg") }

    /// La foto en caché, sin red. nil si aún no se ha bajado ni generado.
    static func cached(_ meal: SavedMeal) -> UIImage? {
        UIImage(contentsOfFile: cacheURL(meal).path)
    }

    /// Caché, después Supabase y, si no hay foto o se pide otra, la genera.
    static func image(for meal: SavedMeal, regenerate: Bool = false) async throws -> UIImage {
        if !regenerate {
            if let image = cached(meal) { return image }
            if !meal.photoPath.isEmpty, let client = CloudSync.shared.client,
               let data = try? await client.storage.from(bucket).download(path: meal.photoPath),
               let image = UIImage(data: data) {
                save(data, for: meal)
                return image
            }
        }
        guard let gemini = GeminiClient.fromKeychain(), gemini.apiKey != nil else { throw PhotoError.noGeminiKey }
        let raw = try await gemini.generateRecipePhoto(name: meal.name, ingredients: meal.breakdown ?? [])
        guard let image = UIImage(data: raw), let jpeg = compressed(image) else { throw GeminiError.badResponse }
        save(jpeg, for: meal)
        // Sin sesión o sin red la foto queda solo en este iPhone; se reintenta al regenerarla.
        let path = "\(meal.id.uuidString.lowercased()).jpg"
        if let client = CloudSync.shared.client, CloudSync.shared.isSignedIn,
           (try? await client.storage.from(bucket).upload(
               path, data: jpeg, options: FileOptions(contentType: "image/jpeg", upsert: true))) != nil {
            meal.photoPath = path
        }
        return UIImage(data: jpeg) ?? image
    }

    /// JPEG de ~1024 px de lado mayor.
    private static func compressed(_ image: UIImage) -> Data? {
        let maxSide: CGFloat = 1024
        let scale = min(1, maxSide / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return resized.jpegData(compressionQuality: 0.75)
    }

    private static func save(_ data: Data, for meal: SavedMeal) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? data.write(to: cacheURL(meal), options: .atomic)
    }
}
