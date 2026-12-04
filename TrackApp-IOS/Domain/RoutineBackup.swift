//
//  RoutineBackup.swift
//  TrackApp-IOS
//
//  Copia en disco de una rutina predefinida a medias: si la app se cierra (la mata
//  iOS o se instala otra versión), las series siguen ahí al abrirla. Puro.
//

import Foundation

struct SetLog: Codable, Equatable {
    var reps: Int?
    var seconds: Int?
    var weightKg: Double?
    /// Reps en reserva que dijiste tras la serie.
    var rir: Int?
}

/// Campos nuevos, siempre opcionales: si no, una versión nueva no lee la copia de la anterior.
struct RoutineBackup: Codable, Equatable {
    /// Series hechas, por id de ejercicio.
    var logs: [String: [SetLog]]
    var pickedWeight: [String: Double]
    var weightedOn: Set<String>
    var startedAt: Date?
    var lastSetAt: Date?

    private static func key(_ routineID: String) -> String { "routine.inProgress.\(routineID)" }

    /// La copia de esa rutina con los ejercicios que sigue teniendo (nil = nada a medias).
    static func load(_ routineID: String, exercises: [String], from defaults: UserDefaults = .standard) -> RoutineBackup? {
        guard let data = defaults.data(forKey: key(routineID)),
              var b = try? JSONDecoder().decode(RoutineBackup.self, from: data) else { return nil }
        b.logs = b.logs.filter { exercises.contains($0.key) && !$0.value.isEmpty }
        return b.logs.isEmpty ? nil : b
    }

    /// Sin series no hay nada que guardar: borra la copia.
    func save(_ routineID: String, to defaults: UserDefaults = .standard) {
        let empty = logs.values.allSatisfy(\.isEmpty)
        defaults.set(empty ? nil : try? JSONEncoder().encode(self), forKey: Self.key(routineID))
    }

    /// Minutos de la sesión. Si se guarda mucho después de la última serie (rutina
    /// recuperada más tarde), cuenta hasta esa serie.
    static func minutes(start: Date, lastSet: Date?, now: Date = .now) -> Int {
        let end = lastSet.map { now.timeIntervalSince($0) > 1800 ? $0 : now } ?? now
        return max(1, Int(end.timeIntervalSince(start) / 60))
    }
}
