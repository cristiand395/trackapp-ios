//
//  GuidedRoutineStore.swift
//  TrackApp-IOS
//
//  Rutinas guiadas editables (ver Domain/GuidedRoutine.swift) y los consejos de cada
//  ejercicio del banco editados por el usuario. JSON en Application Support, fuera de
//  SwiftData: sin migración. La primera vez se copian las rutinas de casa de serie.
//  Van en export.json; no se suben a Supabase.
//

import Foundation
import Observation

@Observable
final class GuidedRoutineStore {
    static let shared = GuidedRoutineStore()

    private(set) var routines: [GuidedRoutine] = []
    /// Consejos editados, por nombre del ejercicio del banco: valen en todas las rutinas.
    private(set) var tips: [String: [String]] = [:]
    var error: String?

    private struct File: Codable {
        var routines: [GuidedRoutine]
        var tips: [String: [String]]
    }

    private static var url: URL {
        URL.applicationSupportDirectory.appending(path: "GuidedRoutines.json")
    }

    private init() {
        guard let data = try? Data(contentsOf: Self.url) else { return }
        if let file = try? JSONDecoder().decode(File.self, from: data) {
            routines = file.routines
            tips = file.tips
        } else {
            // Ilegible: se aparta para no sobrescribirlo con una lista vacía.
            let aside = Self.url.deletingLastPathComponent()
                .appending(path: "GuidedRoutines-\(Int(Date.now.timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: Self.url, to: aside)
            error = "No se pudieron leer las rutinas; el archivo se apartó en \(aside.lastPathComponent)."
        }
    }

    /// La primera vez (sin archivo), copia las rutinas de casa de serie para el sitio «Casa».
    func seedIfNeeded(places: [GymPlace]) {
        guard routines.isEmpty, !FileManager.default.fileExists(atPath: Self.url.path()) else { return }
        let home = places.first { $0.name.localizedCaseInsensitiveContains("casa") }
        routines = PresetRoutine.all.map { GuidedRoutine(preset: $0, place: home) }
        persist()
    }

    func routine(_ id: String) -> GuidedRoutine? { routines.first { $0.id == id } }

    func upsert(_ routine: GuidedRoutine) {
        var r = routine
        r.updatedAt = .now
        if let i = routines.firstIndex(where: { $0.id == r.id }) { routines[i] = r } else { routines.append(r) }
        persist()
    }

    func delete(_ id: String) {
        routines.removeAll { $0.id == id }
        persist()
    }

    /// Consejos de un ejercicio del banco; vacío = volver a los de serie.
    func setTips(_ lines: [String], for bankName: String) {
        let clean = lines.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        tips[bankName] = clean.isEmpty ? nil : clean
        persist()
    }

    private func persist() {
        do {
            try FileManager.default.createDirectory(at: Self.url.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try JSONEncoder().encode(File(routines: routines, tips: tips)).write(to: Self.url, options: .atomic)
            error = nil
        } catch {
            self.error = "No se pudo guardar la rutina: \(error.localizedDescription)"
        }
        DataExporter.hasUnexportedChanges = true
        WatchLink.shared.publish()
    }
}
