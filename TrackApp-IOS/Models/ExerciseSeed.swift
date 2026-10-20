//
//  ExerciseSeed.swift
//  TrackApp-IOS
//
//  Formato del banco precargado (Resources/ExerciseBank.json) y su validación.
//  Tipo puro, sin SwiftData: lo usan el seeder y los tests de `Tests/`.
//

import Foundation

struct SeedExercise: Decodable, Equatable {
    struct Share: Decodable, Equatable {
        let muscle: String
        let pct: Int
    }

    let seedID: String
    let name: String
    let aliases: [String]
    let kind: String
    let equipment: String
    let extraEquipment: [String]
    let family: String
    let compound: Bool
    let level: String
    let muscles: [Share]
    let instructions: [String]
    let tips: [String]

    var exerciseKind: ExerciseKind { ExerciseKind(rawValue: kind) ?? .pesas }
    var equipmentValue: Equipment { Equipment(rawValue: equipment) ?? .otro }
    var extraEquipmentValues: [Equipment] { extraEquipment.compactMap(Equipment.init) }
    var levelValue: ExerciseLevel? { ExerciseLevel(rawValue: level) }
    var involvement: [MuscleShare] {
        muscles.compactMap { s in Muscle(rawValue: s.muscle).map { MuscleShare(muscle: $0, pct: s.pct) } }
    }

    /// Clave de comparación de nombres: sin tildes, mayúsculas ni espacios extra.
    nonisolated static func key(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es"))
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static func decode(_ data: Data) throws -> [SeedExercise] {
        try JSONDecoder().decode([SeedExercise].self, from: data)
    }

    /// Problemas de un banco completo (vacío = válido).
    static func problems(in bank: [SeedExercise]) -> [String] {
        var out: [String] = []
        var ids = Set<String>()
        var names: [String: String] = [:]      // clave → seedID
        var aliasOwner: [String: String] = [:] // clave → seedID
        for ex in bank {
            let tag = ex.seedID
            if !ids.insert(ex.seedID).inserted { out.append("\(tag): seedID repetido") }
            let nameKey = key(ex.name)
            if let other = names[nameKey] { out.append("\(tag): nombre igual a \(other)") }
            names[nameKey] = tag
            if ExerciseKind(rawValue: ex.kind) == nil { out.append("\(tag): kind inválido \(ex.kind)") }
            if Equipment(rawValue: ex.equipment) == nil { out.append("\(tag): equipo inválido \(ex.equipment)") }
            for e in ex.extraEquipment where Equipment(rawValue: e) == nil { out.append("\(tag): equipo extra inválido \(e)") }
            if ExerciseLevel(rawValue: ex.level) == nil { out.append("\(tag): nivel inválido \(ex.level)") }
            for m in ex.muscles where Muscle(rawValue: m.muscle) == nil { out.append("\(tag): músculo inválido \(m.muscle)") }
            let total = ex.muscles.reduce(0) { $0 + $1.pct }
            if total != 100 { out.append("\(tag): implicación suma \(total)") }
            if Set(ex.muscles.map(\.muscle)).count != ex.muscles.count { out.append("\(tag): músculo repetido") }
            if ex.instructions.isEmpty { out.append("\(tag): sin técnica") }
            for a in ex.aliases {
                let k = key(a)
                if k == nameKey { out.append("\(tag): alias repite el nombre (\(a))") }
                if let owner = aliasOwner[k], owner != tag { out.append("\(tag): alias «\(a)» también en \(owner)") }
                aliasOwner[k] = tag
            }
        }
        // Un alias no puede ser el nombre canónico de otro ejercicio.
        for (k, owner) in aliasOwner {
            if let named = names[k], named != owner { out.append("\(owner): alias igual al nombre de \(named)") }
        }
        return out.sorted()
    }
}
