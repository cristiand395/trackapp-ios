//
//  SkillLadder.swift
//  TrackApp-IOS
//
//  Escaleras de habilidad: progresiones de peso corporal de más fácil a más
//  difícil (flexiones, dominadas, fondos, sentadilla a una pierna…). Cuando el
//  motor pide «una variante más difícil», esto dice cuál. Cada escalón puede tener
//  alternativas equivalentes. Se refiere a los ejercicios por su `seedID` del banco.
//  Puro.
//

import Foundation

enum SkillLadder {
    struct Ladder {
        let name: String
        /// Escalones de más fácil a más difícil; dentro de cada uno, alternativas.
        let steps: [[String]]
    }

    static let ladders: [Ladder] = [
        Ladder(name: "Flexiones", steps: [
            ["flexiones-inclinadas"], ["flexiones"], ["flexiones-declinadas", "flexiones-diamante"],
        ]),
        Ladder(name: "Empuje vertical", steps: [["pike-push-up"], ["flexiones-pino-pared"]]),
        Ladder(name: "Dominadas", steps: [
            ["dominadas-asistidas-banda", "dominadas-asistidas-maquina"],
            ["dominadas-supinas", "dominadas-neutras"],
            ["dominadas-pronas"],
        ]),
        Ladder(name: "Remo invertido", steps: [["remo-invertido"], ["remo-anillas"]]),
        Ladder(name: "Fondos", steps: [["fondos-banco"], ["fondos-paralelas"], ["fondos-anillas"]]),
        Ladder(name: "Sentadilla a una pierna", steps: [
            ["sentadilla-peso-corporal"], ["zancada-inversa"], ["sentadilla-bulgara"], ["sentadilla-pistol"],
        ]),
        Ladder(name: "Piernas colgado", steps: [
            ["elevacion-piernas-suelo"], ["elevacion-rodillas-colgado"], ["elevacion-piernas-colgado"],
        ]),
        Ladder(name: "L-sit", steps: [["l-sit-colgado"], ["l-sit"]]),
        Ladder(name: "Abdominales", steps: [["crunch"], ["v-up"]]),
        Ladder(name: "Colgarse", steps: [["colgada-pasiva"], ["colgada-activa"]]),
    ]

    /// Escalón siguiente al del ejercicio: sus alternativas (vacío si es el último o no está en ninguna).
    static func nextStep(after seedID: String) -> [String] {
        for ladder in ladders {
            if let i = ladder.steps.firstIndex(where: { $0.contains(seedID) }) {
                return i + 1 < ladder.steps.count ? ladder.steps[i + 1] : []
            }
        }
        return []
    }

    /// Todos los seeds de las escaleras (para comprobar que existen en el banco).
    static var allSeeds: [String] { ladders.flatMap { $0.steps.flatMap { $0 } } }
}
