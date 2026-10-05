//
//  LabSeeder.swift
//  TrackApp-IOS
//
//  Precarga informes de `Resources/LabSeed.json`. Ese archivo es LOCAL: está en
//  .gitignore para que los valores de salud no acaben en el repositorio. Si no
//  existe, no hace nada. Cada informe se carga una sola vez: si se borra en la
//  app, no vuelve.
//

import Foundation
import OSLog
import SwiftData

enum LabSeeder {
    private static let log = Logger(subsystem: "dev.cristiandavila.track", category: "LabSeeder")
    private static let seededKey = "labSeedIDs"

    @MainActor
    static func runIfNeeded(context: ModelContext) {
        guard let url = Bundle.main.url(forResource: "LabSeed", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return }
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let file = try decoder.decode(SeedFile.self, from: data)
            var done = Set(UserDefaults.standard.stringArray(forKey: seededKey) ?? [])
            let existing = Set(try context.fetch(FetchDescriptor<LabPanel>()).compactMap(\.seedID))
            var inserted = 0
            for seed in file.panels where !done.contains(seed.seedID) {
                if !existing.contains(seed.seedID) {
                    context.insert(seed.makePanel())
                    inserted += 1
                }
                done.insert(seed.seedID)
            }
            if inserted > 0 { try context.save() }
            UserDefaults.standard.set(Array(done).sorted(), forKey: seededKey)
            if inserted > 0 { log.info("analíticas precargadas: \(inserted)") }
        } catch {
            log.error("LabSeed.json ilegible: \(String(describing: error), privacy: .public)")
        }
    }

    private struct SeedFile: Decodable {
        let panels: [SeedPanel]
    }

    private struct SeedPanel: Decodable {
        let seedID: String
        let date: Date
        let source: String
        let fasting: Bool
        let trainedWithin72h: Bool
        let weightKg: Double?
        let heightCm: Double?
        let waistCm: Double?
        let systolic: Int?
        let diastolic: Int?
        let restingHR: Int?
        let note: String?
        let results: [LabResult]

        func makePanel() -> LabPanel {
            let panel = LabPanel(date: date, source: source, fasting: fasting,
                                 trainedWithin72h: trainedWithin72h, results: results, seedID: seedID)
            panel.weightKg = weightKg
            panel.heightCm = heightCm
            panel.waistCm = waistCm
            panel.systolic = systolic
            panel.diastolic = diastolic
            panel.restingHR = restingHR
            panel.note = note
            return panel
        }
    }
}
