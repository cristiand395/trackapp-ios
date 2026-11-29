//
//  RoutineStore.swift
//  TrackApp-IOS
//
//  Rutinas guardadas por el usuario (ver Shared/SavedRoutine.swift). JSON en
//  Application Support/SavedRoutines.json, fuera de SwiftData: sin migración.
//  Van en export.json y en la copia de iCloud del iPhone; no se suben a Supabase.
//  Cada cambio se manda al Apple Watch (WatchLink).
//

import Foundation
import Observation

@Observable
final class RoutineStore {
    static let shared = RoutineStore()

    private(set) var routines: [SavedRoutine] = []
    /// Sesión de un día mandada al reloj (ver `SavedRoutine.oneOff`). Se quita sola al hacerla.
    private(set) var oneOff: SavedRoutine?
    private static let oneOffKey = "routines.oneOff"
    var error: String?

    private static var url: URL {
        URL.applicationSupportDirectory.appending(path: "SavedRoutines.json")
    }

    private init() {
        oneOff = WatchMessage.decode(SavedRoutine.self, from: UserDefaults.standard.data(forKey: Self.oneOffKey))
        guard let data = try? Data(contentsOf: Self.url) else { return }
        if let list = WatchMessage.decode([SavedRoutine].self, from: data) {
            routines = list
        } else {
            // Ilegible (p. ej. formato antiguo): se aparta para no sobrescribirlo con una lista vacía.
            let aside = Self.url.deletingLastPathComponent()
                .appending(path: "SavedRoutines-\(Int(Date.now.timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: Self.url, to: aside)
            error = "No se pudieron leer las rutinas guardadas; el archivo se apartó en \(aside.lastPathComponent)."
        }
    }

    func routine(_ id: UUID?) -> SavedRoutine? { routines.first { $0.id == id } }

    func upsert(_ routine: SavedRoutine) {
        var r = routine
        r.updatedAt = .now
        for i in r.items.indices { r.items[i].plan = nil }
        if let i = routines.firstIndex(where: { $0.id == r.id }) { routines[i] = r } else { routines.append(r) }
        persist()
    }

    /// Manda (o quita, con nil) la sesión de un día al reloj. Sustituye a la anterior.
    func setOneOff(_ routine: SavedRoutine?) {
        var r = routine
        r?.oneOff = true
        if let items = r?.items.indices { for i in items { r?.items[i].plan = nil } }
        oneOff = r
        UserDefaults.standard.set(r.flatMap { WatchMessage.encode($0) }, forKey: Self.oneOffKey)
        WatchLink.shared.publish()
    }

    func delete(_ id: UUID) {
        routines.removeAll { $0.id == id }
        persist()
    }

    private func persist() {
        do {
            try FileManager.default.createDirectory(at: Self.url.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            guard let data = WatchMessage.encode(routines) else { throw CocoaError(.fileWriteUnknown) }
            try data.write(to: Self.url, options: .atomic)
            error = nil
        } catch {
            self.error = "No se pudo guardar la rutina: \(error.localizedDescription)"
        }
        DataExporter.hasUnexportedChanges = true
        WatchLink.shared.publish()
    }
}
