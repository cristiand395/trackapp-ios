//
//  ExerciseSeeder.swift
//  TrackApp-IOS
//
//  Carga el banco precargado (Resources/ExerciseBank.json) en SwiftData.
//  Idempotente: solo trabaja cuando cambia el contenido del JSON. Nunca pisa un
//  ejercicio que el usuario editó ni resucita uno que borró.
//

import Foundation
import OSLog
import SwiftData

enum ExerciseSeeder {
    private static let log = Logger(subsystem: "dev.cristiandavila.track", category: "ExerciseSeeder")
    private static let versionKey = "exerciseSeedVersion"
    private static let deletedKey = "exerciseSeedDeleted"

    /// Recordar que el usuario borró un ejercicio precargado (para no volver a crearlo).
    static func markDeleted(_ exercise: GymExercise) {
        guard let seedID = exercise.seedID else { return }
        var deleted = UserDefaults.standard.stringArray(forKey: deletedKey) ?? []
        if !deleted.contains(seedID) { deleted.append(seedID) }
        UserDefaults.standard.set(deleted, forKey: deletedKey)
    }

    @MainActor
    static func runIfNeeded(context: ModelContext) {
        guard let url = Bundle.main.url(forResource: "ExerciseBank", withExtension: "json"),
              let data = try? Data(contentsOf: url) else {
            log.error("falta ExerciseBank.json en el bundle")
            return
        }
        // Versión = tamaño + hash simple del contenido; cambia con cada edición del JSON.
        let version = "\(data.count)-\(data.reduce(into: UInt64(5381)) { $0 = ($0 &* 33) &+ UInt64($1) })"
        guard UserDefaults.standard.string(forKey: versionKey) != version else { return }
        do {
            let seeds = try SeedExercise.decode(data)
            try apply(seeds, context: context)
            UserDefaults.standard.set(version, forKey: versionKey)
            log.info("banco precargado aplicado (\(seeds.count) ejercicios)")
        } catch {
            log.error("seed fallido: \(String(describing: error), privacy: .public)")
        }
    }

    @MainActor
    static func apply(_ seeds: [SeedExercise], context: ModelContext) throws {
        let deleted = Set(UserDefaults.standard.stringArray(forKey: deletedKey) ?? [])
        let existing = try context.fetch(FetchDescriptor<GymExercise>())
        var bySeed = Dictionary(existing.compactMap { ex in ex.seedID.map { ($0, ex) } },
                                uniquingKeysWith: { a, _ in a })
        var byName = Dictionary(existing.map { (SeedExercise.key($0.name), $0) },
                                uniquingKeysWith: { a, _ in a })

        for seed in seeds where !deleted.contains(seed.seedID) {
            if let ex = bySeed[seed.seedID] {
                guard !ex.userEdited else { continue }
                // Conservar los alias aprendidos (confirmados en "¿es este?").
                let seedKeys = Set(seed.aliases.map(SeedExercise.key))
                let learned = ex.aliases.filter { !seedKeys.contains(SeedExercise.key($0)) }
                fill(ex, from: seed)
                ex.aliases = mergeAliases(seed.aliases, learned, name: seed.name)
            } else if let own = byName[SeedExercise.key(seed.name)] {
                // Ya existe uno propio con el mismo nombre: se vincula y se completa
                // solo lo que falta, sin tocar lo que el usuario puso.
                own.seedID = seed.seedID
                own.aliases = mergeAliases(own.aliases, seed.aliases, name: own.name)
                if own.involvement.isEmpty { own.involvement = seed.involvement }
                if own.equipment == .otro { own.equipment = seed.equipmentValue }
                if own.family == nil { own.family = seed.family }
                if own.instructions.isEmpty { own.instructions = seed.instructions; own.tips = seed.tips }
                bySeed[seed.seedID] = own
            } else {
                let ex = GymExercise(name: seed.name, seedID: seed.seedID)
                fill(ex, from: seed)
                context.insert(ex)
                bySeed[seed.seedID] = ex
                byName[SeedExercise.key(seed.name)] = ex
            }
        }
        try context.save()
    }

    private static func fill(_ ex: GymExercise, from seed: SeedExercise) {
        ex.name = seed.name
        ex.aliases = seed.aliases
        ex.kind = seed.exerciseKind
        ex.involvement = seed.involvement
        ex.equipment = seed.equipmentValue
        ex.extraEquipment = seed.extraEquipmentValues
        ex.family = seed.family
        ex.isCompound = seed.compound
        ex.level = seed.levelValue
        ex.instructions = seed.instructions
        ex.tips = seed.tips
    }

    private static func mergeAliases(_ own: [String], _ extra: [String], name: String) -> [String] {
        var seen = Set(own.map(SeedExercise.key))
        seen.insert(SeedExercise.key(name))
        var out = own
        for a in extra where seen.insert(SeedExercise.key(a)).inserted { out.append(a) }
        return out
    }
}
