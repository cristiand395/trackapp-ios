//
//  ExportFolder.swift
//  TrackApp-IOS
//
//  Carpeta externa (normalmente en iCloud Drive) donde se deja una copia del
//  JSON de exportación. Se elige una vez desde Ajustes con el selector de
//  archivos y se guarda como bookmark: no hace falta la capacidad de iCloud
//  (que la cuenta gratuita no tiene), porque el acceso lo concede el selector.
//  iCloud Drive se encarga de subirla y de bajarla al Mac.
//

import Foundation

enum ExportFolder {
    private static let bookmarkKey = "dataExport.folderBookmark"
    private static let lastCopyKey = "dataExport.folderLastCopyAt"
    private static let lastErrorKey = "dataExport.folderLastError"

    static var isConfigured: Bool {
        UserDefaults.standard.data(forKey: bookmarkKey) != nil
    }
    static var lastCopyAt: Date? {
        UserDefaults.standard.object(forKey: lastCopyKey) as? Date
    }
    static var lastError: String? {
        UserDefaults.standard.string(forKey: lastErrorKey)
    }

    /// Nombre visible de la carpeta elegida (nil si no hay o ya no se encuentra).
    static var displayName: String? {
        guard let url = try? resolve() else { return nil }
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        // Nombre que enseña Archivos ("En mi iPhone"), no el interno del proveedor.
        return (try? url.resourceValues(forKeys: [.localizedNameKey]))?.localizedName
            ?? url.lastPathComponent
    }

    /// Guarda la carpeta que devolvió el selector de archivos.
    static func choose(_ url: URL) throws {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        let bookmark = try url.bookmarkData(options: .minimalBookmark,
                                            includingResourceValuesForKeys: nil, relativeTo: nil)
        UserDefaults.standard.set(bookmark, forKey: bookmarkKey)
        UserDefaults.standard.removeObject(forKey: lastErrorKey)
    }

    static func forget() {
        for key in [bookmarkKey, lastCopyKey, lastErrorKey] {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    /// Escribe `data` en la carpeta elegida. No lanza: el JSON local ya está
    /// escrito y un fallo aquí solo se apunta para enseñarlo en Ajustes.
    static func write(_ data: Data, fileName: String) {
        guard isConfigured else { return }
        do {
            let folder = try resolve()
            guard folder.startAccessingSecurityScopedResource() else {
                throw CocoaError(.fileReadNoPermission)
            }
            defer { folder.stopAccessingSecurityScopedResource() }

            // Coordinado: iCloud Drive puede estar subiendo o bajando el archivo.
            var coordinationError: NSError?
            var writeError: Error?
            NSFileCoordinator().coordinate(writingItemAt: folder.appending(path: fileName),
                                           options: .forReplacing,
                                           error: &coordinationError) { url in
                do { try data.write(to: url, options: .atomic) } catch { writeError = error }
            }
            if let error = coordinationError ?? writeError { throw error }

            UserDefaults.standard.set(Date(), forKey: lastCopyKey)
            UserDefaults.standard.removeObject(forKey: lastErrorKey)
        } catch {
            print("ExportFolder: copia fallida (\(error)).")
            UserDefaults.standard.set(error.localizedDescription, forKey: lastErrorKey)
        }
    }

    private static func resolve() throws -> URL {
        guard let bookmark = UserDefaults.standard.data(forKey: bookmarkKey) else {
            throw CocoaError(.fileNoSuchFile)
        }
        var isStale = false
        let url = try URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil,
                          bookmarkDataIsStale: &isStale)
        if isStale {
            // La carpeta se movió o renombró: se renueva el bookmark para la próxima vez.
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            if let fresh = try? url.bookmarkData(options: .minimalBookmark,
                                                 includingResourceValuesForKeys: nil, relativeTo: nil) {
                UserDefaults.standard.set(fresh, forKey: bookmarkKey)
            }
        }
        return url
    }
}
