//
//  ExerciseDedup.swift
//  TrackApp-IOS
//
//  Crear ejercicios sin duplicar el banco: antes de crear se buscan parecidos
//  locales (búsqueda tolerante) y, tras el reconocimiento IA, si la IA lo mapea a
//  uno existente. Si hay candidatos se pregunta "¿es este?"; elegir uno guarda lo
//  escrito como alias para encontrarlo a la primera la próxima vez.
//

import SwiftUI
import SwiftData

struct DuplicatePrompt: Identifiable {
    let id = UUID()
    /// Lo que escribió el usuario.
    let typed: String
    let candidates: [GymExercise]
    /// true = la IA lo reconoció como uno del banco; false = parecido local.
    let aiRecognized: Bool
    /// Reconocimiento IA ya hecho (para crear sin volver a llamar).
    let match: GeminiClient.ExerciseMatch?

    var title: String {
        aiRecognized ? "«\(typed)» ya está en tu banco" : "¿Es alguno de estos?"
    }
}

@MainActor
enum ExerciseCreator {
    enum Outcome {
        case askDuplicate(DuplicatePrompt)
        case created(DraftExercise)
    }

    /// Reconoce `typed` con IA evitando duplicados. `force` = el usuario ya dijo
    /// que es nuevo: no se vuelve a preguntar.
    static func resolve(typed: String, force: Bool, exercises: [GymExercise],
                        gemini: GeminiClient) async throws -> Outcome {
        if !force {
            let similar = GymExercise.candidates(for: typed, in: exercises)
            if !similar.isEmpty {
                return .askDuplicate(DuplicatePrompt(typed: typed, candidates: similar,
                                                     aiRecognized: false, match: nil))
            }
        }
        let match = try await gemini.matchExercise(name: typed, bank: GymExercise.promptList(exercises))
        if !force, let existing = recognized(match, in: exercises) {
            return .askDuplicate(DuplicatePrompt(typed: typed, candidates: [existing],
                                                 aiRecognized: true, match: match))
        }
        return .created(draft(from: match, typed: typed, exercises: exercises))
    }

    /// Ejercicio del banco al que la IA dice que corresponde (por `existing` o
    /// porque su nombre canónico ya existe).
    static func recognized(_ match: GeminiClient.ExerciseMatch, in exercises: [GymExercise]) -> GymExercise? {
        if let existing = match.existing,
           let hit = exercises.first(where: { SeedExercise.key($0.name) == SeedExercise.key(existing) }) {
            return hit
        }
        let canonical = SeedExercise.key(match.canonical)
        return exercises.first { SeedExercise.key($0.name) == canonical }
    }

    /// Borrador nuevo con un nombre que no choca con el banco (el nombre es único).
    static func draft(from match: GeminiClient.ExerciseMatch, typed: String,
                      exercises: [GymExercise]) -> DraftExercise {
        var entry = DraftExercise(match: match, typedName: typed)
        let taken = Set(exercises.map { SeedExercise.key($0.name) })
        if taken.contains(SeedExercise.key(entry.name)) {
            var candidate = "\(entry.name) (\(typed))"
            var n = 2
            while taken.contains(SeedExercise.key(candidate)) {
                candidate = "\(entry.name) \(n)"
                n += 1
            }
            entry.aliases.removeAll { SeedExercise.key($0) == SeedExercise.key(candidate) }
            entry.name = candidate
        }
        return entry
    }
}

extension View {
    /// Diálogo "¿es este?" común al banco y al selector de ejercicios.
    func duplicatePrompt(_ prompt: Binding<DuplicatePrompt?>,
                         onUse: @escaping (GymExercise, DuplicatePrompt) -> Void,
                         onCreate: @escaping (DuplicatePrompt) -> Void) -> some View {
        confirmationDialog(
            prompt.wrappedValue?.title ?? "",
            isPresented: Binding(get: { prompt.wrappedValue != nil },
                                 set: { if !$0 { prompt.wrappedValue = nil } }),
            titleVisibility: .visible,
            presenting: prompt.wrappedValue
        ) { p in
            ForEach(p.candidates) { ex in
                Button("Es «\(ex.name)»") { onUse(ex, p) }
            }
            Button("No, crear «\(p.typed)» como nuevo") { onCreate(p) }
            Button("Cancelar", role: .cancel) {}
        } message: { p in
            Text("Si eliges uno, «\(p.typed)» se guarda como alias y lo encontrarás a la primera.")
        }
    }
}
