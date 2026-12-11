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
        UserDefaults.standard.set(true, forKey: Self.lowBackKey)
        persist()
    }

    private static let lowBackKey = "guidedRoutines.addedLowBack"

    /// Una vez: añade el bloque de espalda baja a «Espalda en casa» si ya estaba sembrada sin él.
    /// shortcut: parche de un solo uso; si las rutinas de serie cambian más, versionar las semillas.
    func addLowBackIfNeeded() {
        guard !UserDefaults.standard.bool(forKey: Self.lowBackKey) else { return }
        UserDefaults.standard.set(true, forKey: Self.lowBackKey)
        guard let i = routines.firstIndex(where: { $0.id == PresetRoutine.backHome.id }) else { return }
        let fresh = GuidedRoutine(preset: .backHome, place: nil)
        let have = Set(routines[i].items.map(\.bankName))
        let missing = fresh.items.filter { !have.contains($0.bankName) }
        guard !missing.isEmpty else { return }
        routines[i].items += missing
        routines[i].summary = fresh.summary
        if !routines[i].notes.contains(where: { $0.hasPrefix("Espalda baja") }) {
            routines[i].notes += fresh.notes.filter { $0.hasPrefix("Espalda baja") }
        }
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
