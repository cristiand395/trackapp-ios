//
//  ClassResult.swift
//  TrackApp-IOS
//
//  Resultado de una parte de una clase de CrossFit o HIIT: AMRAP (rondas + reps),
//  por tiempo (mm:ss o límite alcanzado), EMOM (minutos completados), Tabata
//  (reps totales) u otro formato sin marca. El cronómetro lo lleva el entrenador:
//  aquí solo se apunta la marca y se compara con la última vez que salió el mismo
//  entreno (mismo nombre y formato). Puro.
//

import Foundation

struct ClassResult: Codable, Equatable, Identifiable {
    enum Format: String, Codable, CaseIterable, Identifiable {
        case amrap, forTime, emom, tabata, other
        var id: String { rawValue }

        var label: String {
            switch self {
            case .amrap: "AMRAP"
            case .forTime: "Por tiempo"
            case .emom: "EMOM"
            case .tabata: "Tabata"
            case .other: "Otro"
            }
        }

        var detail: String {
            switch self {
            case .amrap: "Tantas rondas como puedas en el tiempo: apunta rondas completas y reps sueltas."
            case .forTime: "Terminar lo antes posible: apunta el tiempo, o las reps si llegó el límite."
            case .emom: "Cada minuto, al empezar el minuto: apunta cuántos minutos completaste."
            case .tabata: "20 s a tope y 10 s de descanso, 8 rondas: apunta las reps totales."
            case .other: "Intervalos, circuito o fuerza: solo el contenido y cómo fue."
            }
        }
    }

    var id = UUID()
    var format: Format
    /// Nombre del entreno («Cindy», «Murph») para compararlo con la próxima vez.
    var name: String?
    /// Duración o límite de tiempo (min).
    var minutes: Int?
    /// AMRAP: rondas completas. EMOM: minutos completados.
    var rounds: Int?
    /// AMRAP: reps de la ronda sin acabar. Tabata: reps totales. Por tiempo con límite: reps hechas.
    var reps: Int?
    /// Por tiempo: tiempo final (s).
    var timeSeconds: Int?
    /// Por tiempo: llegó el límite sin acabar.
    var capped = false
    /// Contenido: «5 dominadas, 10 flexiones, 15 sentadillas».
    var movements: String?

    /// «7 rondas + 5», «12:34», «Límite + 85 reps», «9/10 min», «87 reps».
    var score: String? {
        switch format {
        case .amrap:
            guard let r = rounds else { return reps.map { "\($0) reps" } }
            return "\(r) ronda\(r == 1 ? "" : "s")" + (reps.map { $0 > 0 ? " + \($0)" : "" } ?? "")
        case .forTime:
            if capped { return "Límite" + (reps.map { " + \($0) reps" } ?? "") }
            return timeSeconds.map(Self.clock)
        case .emom:
            guard let r = rounds else { return nil }
            return minutes.map { "\(r)/\($0) min" } ?? "\(r) min"
        case .tabata:
            return reps.map { "\($0) reps" }
        case .other:
            return nil
        }
    }

    /// true si esta marca es mejor que `other` (mismo formato); nil si no se pueden comparar.
    func isBetter(than other: ClassResult) -> Bool? {
        guard format == other.format else { return nil }
        switch format {
        case .amrap:
            guard rounds != nil || reps != nil, other.rounds != nil || other.reps != nil else { return nil }
            let a = (rounds ?? 0, reps ?? 0), b = (other.rounds ?? 0, other.reps ?? 0)
            return a == b ? false : a > b
        case .forTime:
            switch (capped, other.capped) {
            case (false, true): return timeSeconds != nil
            case (true, false): return false
            case (true, true):
                guard let a = reps, let b = other.reps else { return nil }
                return a > b
            case (false, false):
                guard let a = timeSeconds, let b = other.timeSeconds else { return nil }
                return a < b
            }
        case .emom:
            guard let a = rounds, let b = other.rounds else { return nil }
            return a > b
        case .tabata:
            guard let a = reps, let b = other.reps else { return nil }
            return a > b
        case .other:
            return nil
        }
    }

    /// Misma prueba: mismo formato y mismo nombre (sin mayúsculas ni tildes).
    func isSameWorkout(as other: ClassResult) -> Bool {
        guard format == other.format, let a = Self.key(name), let b = Self.key(other.name) else { return false }
        return a == b
    }

    static func key(_ name: String?) -> String? {
        let k = name?.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespaces)
        return (k?.isEmpty ?? true) ? nil : k
    }

    /// 754 → «12:34».
    static func clock(_ seconds: Int) -> String {
        String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    /// «12:34» o «754» → 754. nil si no se entiende.
    static func seconds(_ text: String) -> Int? {
        let parts = text.split(separator: ":").map { Int($0.trimmingCharacters(in: .whitespaces)) }
        switch parts.count {
        case 1: return parts[0]
        case 2: guard let m = parts[0], let s = parts[1], s < 60 else { return nil }; return m * 60 + s
        default: return nil
        }
    }

    /// Lista guardada en `Workout.classResultsData`.
    static func decode(_ data: Data?) -> [ClassResult] {
        data.flatMap { try? JSONDecoder().decode([ClassResult].self, from: $0) } ?? []
    }

    static func encode(_ list: [ClassResult]) -> Data? {
        list.isEmpty ? nil : try? JSONEncoder().encode(list)
    }
}
