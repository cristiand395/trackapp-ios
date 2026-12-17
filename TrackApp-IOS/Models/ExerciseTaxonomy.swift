//
//  ExerciseTaxonomy.swift
//  TrackApp-IOS
//
//  Tipos de dominio puros (sin SwiftData) del banco de ejercicios: músculos finos
//  con su región en el mapa corporal, equipo, implicación porcentual, tempo y modo
//  excéntrico de una serie. Compilables sueltos para los tests de `Tests/`.
//

import Foundation

// MARK: - Grupos (coarse)

/// Grupos musculares gruesos: agrupan los músculos finos para filtros y resúmenes.
enum MuscleGroup: String, Codable, CaseIterable, Identifiable {
    case pecho, espalda, hombros, biceps, triceps, antebrazos,
         core, gluteos, cuadriceps, isquios, aductores, gemelos, cuello
    var id: String { rawValue }

    var label: String {
        switch self {
        case .pecho: "Pecho"
        case .espalda: "Espalda"
        case .hombros: "Hombros"
        case .biceps: "Bíceps"
        case .triceps: "Tríceps"
        case .antebrazos: "Antebrazos"
        case .core: "Core"
        case .gluteos: "Glúteos"
        case .cuadriceps: "Cuádriceps"
        case .isquios: "Isquios"
        case .aductores: "Aductores"
        case .gemelos: "Pierna baja"
        case .cuello: "Cuello"
        }
    }

    var muscles: [Muscle] { Muscle.allCases.filter { $0.group == self } }

    /// SF Symbol representativo (no hay símbolos de músculos: se usa el gesto típico).
    var icon: String {
        switch self {
        case .pecho: "figure.strengthtraining.traditional"
        case .espalda: "figure.rower"
        case .hombros: "figure.arms.open"
        case .biceps: "dumbbell.fill"
        case .triceps: "figure.boxing"
        case .antebrazos: "hand.raised.fill"
        case .core: "figure.core.training"
        case .gluteos: "figure.step.training"
        case .cuadriceps: "figure.run"
        case .isquios: "figure.walk"
        case .aductores: "figure.cross.training"
        case .gemelos: "shoeprints.fill"
        case .cuello: "person.fill"
        }
    }
}

// MARK: - Músculos finos

/// Vista del mapa corporal donde se dibuja un músculo.
enum BodySide: String, Codable, CaseIterable, Identifiable {
    case front, back
    var id: String { rawValue }
    var label: String { self == .front ? "Frontal" : "Posterior" }
}

/// Taxonomía fina: suficiente para separar cabezas/porciones que cambian con el
/// ejercicio (deltoide anterior vs posterior, pecho superior vs inferior…). Los
/// raw values son los tokens que usa la IA y el JSON del banco precargado.
enum Muscle: String, Codable, CaseIterable, Identifiable {
    case pechoSuperior, pechoMedio, pechoInferior
    case deltoideAnterior, deltoideLateral, deltoidePosterior
    case trapecioSuperior, trapecioMedio, dorsal, erectores
    case biceps, braquial, triceps, antebrazo
    case rectoAbdominal, oblicuos
    case gluteoMayor, gluteoMedio, aductores
    case cuadriceps, isquios, gemelos, tibial
    case cuello

    var id: String { rawValue }

    var label: String {
        switch self {
        case .pechoSuperior: "Pecho superior"
        case .pechoMedio: "Pecho medio"
        case .pechoInferior: "Pecho inferior"
        case .deltoideAnterior: "Deltoide anterior"
        case .deltoideLateral: "Deltoide lateral"
        case .deltoidePosterior: "Deltoide posterior"
        case .trapecioSuperior: "Trapecio superior"
        case .trapecioMedio: "Trapecio medio y romboides"
        case .dorsal: "Dorsal ancho"
        case .erectores: "Lumbares (erectores)"
        case .biceps: "Bíceps"
        case .braquial: "Braquial"
        case .triceps: "Tríceps"
        case .antebrazo: "Antebrazo"
        case .rectoAbdominal: "Recto abdominal"
        case .oblicuos: "Oblicuos"
        case .gluteoMayor: "Glúteo mayor"
        case .gluteoMedio: "Glúteo medio"
        case .aductores: "Aductores"
        case .cuadriceps: "Cuádriceps"
        case .isquios: "Isquiotibiales"
        case .gemelos: "Gemelos y sóleo"
        case .tibial: "Tibial anterior"
        case .cuello: "Cuello"
        }
    }

    var group: MuscleGroup {
        switch self {
        case .pechoSuperior, .pechoMedio, .pechoInferior: .pecho
        case .deltoideAnterior, .deltoideLateral, .deltoidePosterior: .hombros
        case .trapecioSuperior, .trapecioMedio, .dorsal, .erectores: .espalda
        case .biceps, .braquial: .biceps
        case .triceps: .triceps
        case .antebrazo: .antebrazos
        case .rectoAbdominal, .oblicuos: .core
        case .gluteoMayor, .gluteoMedio: .gluteos
        case .aductores: .aductores
        case .cuadriceps: .cuadriceps
        case .isquios: .isquios
        case .gemelos, .tibial: .gemelos
        case .cuello: .cuello
        }
    }

    /// Vista del mapa corporal donde se pinta (el lateral se ve de frente).
    var side: BodySide {
        switch self {
        case .deltoidePosterior, .trapecioMedio, .dorsal, .erectores, .triceps,
             .gluteoMayor, .gluteoMedio, .isquios, .gemelos:
            .back
        default:
            .front
        }
    }

    /// Tokens antiguos (taxonomía gruesa previa) → músculo fino equivalente.
    /// Permite leer respuestas de IA o datos con los nombres de grupo.
    static func fromLoose(_ token: String) -> Muscle? {
        if let m = Muscle(rawValue: token) { return m }
        switch token.lowercased() {
        case "pecho": return .pechoMedio
        case "espalda": return .dorsal
        case "hombros": return .deltoideAnterior
        case "antebrazos": return .antebrazo
        case "core", "abdomen", "abs": return .rectoAbdominal
        case "gluteos", "glúteos": return .gluteoMayor
        case "isquiotibiales": return .isquios
        case "lumbar", "lumbares": return .erectores
        case "trapecio": return .trapecioSuperior
        default:
            return Muscle.allCases.first { $0.rawValue.lowercased() == token.lowercased() }
        }
    }
}

// MARK: - Implicación

/// Porcentaje de trabajo que aporta un músculo en un ejercicio. La suma de un
/// ejercicio es 100; sirve para contar series efectivas por músculo.
struct MuscleShare: Codable, Equatable, Hashable, Identifiable {
    var muscle: Muscle
    var pct: Int
    var id: Muscle { muscle }

    /// Umbral para considerarlo "principal" (el resto son secundarios).
    static let primaryThreshold = 25

    var isPrimary: Bool { pct >= Self.primaryThreshold }
}

extension Array where Element == MuscleShare {
    /// Orden descendente, sin duplicados ni ceros, reescalado para sumar 100.
    func normalized() -> [MuscleShare] {
        var merged: [Muscle: Int] = [:]
        for s in self where s.pct > 0 { merged[s.muscle, default: 0] += s.pct }
        let total = merged.values.reduce(0, +)
        guard total > 0 else { return [] }
        var out = merged.map { MuscleShare(muscle: $0.key, pct: Int((Double($0.value) * 100 / Double(total)).rounded())) }
        out.sort { $0.pct != $1.pct ? $0.pct > $1.pct : $0.muscle.rawValue < $1.muscle.rawValue }
        // Ajustar el redondeo sobre el mayor para que sume exactamente 100.
        let drift = 100 - out.reduce(0) { $0 + $1.pct }
        if drift != 0, !out.isEmpty { out[0].pct += drift }
        return out.filter { $0.pct > 0 }
    }

    var primary: [Muscle] {
        let p = filter(\.isPrimary).map(\.muscle)
        return p.isEmpty ? Array(prefix(1)).map(\.muscle) : p
    }
    var secondary: [Muscle] {
        let primaries = Set(primary)
        return map(\.muscle).filter { !primaries.contains($0) }
    }
}

// MARK: - Equipo

enum Equipment: String, Codable, CaseIterable, Identifiable {
    case barraDiscos, barraEZ, mancuernas, kettlebell, maquina, polea,
         pesoCorporal, barraDominadas, paralelas, anillas, bandaElastica,
         ruedaAbdominal, trx, balonMedicinal, banco, lastre, otro
    var id: String { rawValue }

    var label: String {
        switch self {
        case .barraDiscos: "Barra con discos"
        case .barraEZ: "Barra EZ"
        case .mancuernas: "Mancuernas"
        case .kettlebell: "Kettlebell"
        case .maquina: "Máquina"
        case .polea: "Polea"
        case .pesoCorporal: "Peso corporal"
        case .barraDominadas: "Barra de dominadas"
        case .paralelas: "Paralelas"
        case .anillas: "Anillas"
        case .bandaElastica: "Banda elástica"
        case .ruedaAbdominal: "Rueda abdominal"
        case .trx: "TRX / suspensión"
        case .balonMedicinal: "Balón medicinal"
        case .banco: "Banco"
        case .lastre: "Cinturón de lastre"
        case .otro: "Otro"
        }
    }

    var icon: String {
        switch self {
        case .barraDiscos, .barraEZ: "figure.strengthtraining.traditional"
        case .mancuernas: "dumbbell.fill"
        case .kettlebell: "scalemass.fill"
        case .maquina: "gearshape.fill"
        case .polea: "cable.connector"
        case .pesoCorporal: "figure.stand"
        case .barraDominadas, .paralelas, .anillas: "figure.play"
        case .bandaElastica, .trx: "lasso"
        case .ruedaAbdominal: "circle.circle"
        case .balonMedicinal: "basketball.fill"
        case .banco: "bed.double.fill"
        case .lastre: "link"
        case .otro: "ellipsis.circle"
        }
    }

    /// Tipo de serie por defecto que implica el equipo principal.
    var defaultKind: ExerciseKind {
        switch self {
        case .pesoCorporal, .barraDominadas, .paralelas, .anillas, .trx, .ruedaAbdominal, .lastre:
            .calistenia
        default:
            .pesas
        }
    }
}

/// Tipo de ejercicio: decide qué campos tiene una serie.
enum ExerciseKind: String, Codable, CaseIterable, Identifiable {
    case pesas        // peso externo × reps
    case calistenia   // corporal: reps (+lastre) o aguante en segundos
    case movilidad    // sin series; duración/zonas a nivel de sesión
    var id: String { rawValue }

    var label: String {
        switch self {
        case .pesas: "Pesas"
        case .calistenia: "Calistenia"
        case .movilidad: "Movilidad"
        }
    }
    var icon: String {
        switch self {
        case .pesas: "dumbbell.fill"
        case .calistenia: "figure.play"
        case .movilidad: "figure.flexibility"
        }
    }
}

enum ExerciseLevel: String, Codable, CaseIterable, Identifiable {
    case principiante, intermedio, avanzado
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

// MARK: - Serie: tempo y modo excéntrico

/// Tempo por repetición en notación clásica "bajada-pausa abajo-subida-pausa arriba"
/// (ej. 3-1-1-0). Cero en la subida = explosiva ("X").
struct Tempo: Codable, Equatable, Hashable {
    var eccentric: Int
    var pauseBottom: Int
    var concentric: Int
    var pauseTop: Int

    /// Segundos que se asumen para una subida explosiva al calcular tiempo bajo tensión.
    static let explosiveSeconds = 1

    /// Segundos por repetición (la subida explosiva cuenta como 1 s).
    var secondsPerRep: Int {
        eccentric + pauseBottom + (concentric == 0 ? Self.explosiveSeconds : concentric) + pauseTop
    }

    /// Tiempo bajo tensión de una serie.
    func timeUnderTension(reps: Int) -> Int { max(0, reps) * secondsPerRep }

    /// "3-1-X-0"
    /// Tipos explícitos y sin cierre: la versión con enumerated() y map hacía que el
    /// compilador de la CI se rindiera al inferir el tipo.
    var notation: String {
        let concentricText: String = concentric == 0 ? "X" : String(concentric)
        let parts: [String] = [String(eccentric), String(pauseBottom), concentricText, String(pauseTop)]
        return parts.joined(separator: "-")
    }

    /// Acepta "3-1-1-0", "3110", "3/1/X/0", "3 1 x 0". Nil si no son 4 valores válidos.
    init?(notation raw: String) {
        let text = raw.trimmingCharacters(in: .whitespaces).uppercased()
        var tokens = text.split(whereSeparator: { "-/ .:".contains($0) }).map(String.init)
        if tokens.count == 1, tokens[0].count == 4 { tokens = tokens[0].map { String($0) } }
        guard tokens.count == 4 else { return nil }
        var values: [Int] = []
        for (i, t) in tokens.enumerated() {
            if t == "X" {
                guard i == 2 else { return nil }
                values.append(0)
            } else if let v = Int(t), (0...30).contains(v) {
                values.append(v)
            } else {
                return nil
            }
        }
        self.init(eccentric: values[0], pauseBottom: values[1], concentric: values[2], pauseTop: values[3])
    }

    /// Formatea lo que se va escribiendo: un dígito por fase y el guion se pone
    /// solo ("31" → "3-1", "3110" → "3-1-1-0"). La X (explosiva) se admite en la subida.
    static func typing(_ raw: String) -> String {
        var values: [Character] = []
        for ch in raw.uppercased() where values.count < 4 {
            if ch.isNumber { values.append(ch) }
            else if ch == "X", values.count == 2 { values.append("X") }
        }
        return values.map(String.init).joined(separator: "-")
    }

    /// Texto editable (dígitos, 0 en la subida en vez de X).
    var editingText: String {
        "\(eccentric)-\(pauseBottom)-\(concentric)-\(pauseTop)"
    }

    init(eccentric: Int, pauseBottom: Int, concentric: Int, pauseTop: Int) {
        self.eccentric = eccentric
        self.pauseBottom = pauseBottom
        self.concentric = concentric
        self.pauseTop = pauseTop
    }
}

/// Descanso escrito a mano como en un microondas: los dos últimos dígitos son
/// segundos ("130" → 1:30, "45" → 0:45, "200" → 2:00).
enum RestInput {
    /// Texto formateado a partir de lo tecleado (máx. 4 dígitos, sin ceros a la izquierda).
    static func typing(_ raw: String) -> String {
        let digits = String(raw.filter(\.isNumber).drop(while: { $0 == "0" }).prefix(4))
        guard !digits.isEmpty else { return "" }
        let padded = String(repeating: "0", count: max(0, 3 - digits.count)) + digits
        return "\(Int(padded.dropLast(2)) ?? 0):\(padded.suffix(2))"
    }

    /// Segundos del texto "m:ss" (los segundos pueden pasar de 59: "0:90" = 90 s).
    static func seconds(_ text: String) -> Int? {
        let parts = text.split(separator: ":")
        guard parts.count == 2, let m = Int(parts[0]), let s = Int(parts[1]) else { return nil }
        let total = m * 60 + s
        return total > 0 ? total : nil
    }

    /// Texto editable para un valor guardado.
    static func text(_ seconds: Int?) -> String {
        guard let seconds, seconds > 0 else { return "" }
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

/// Énfasis en la fase excéntrica (bajada) de una serie.
enum EccentricMode: String, Codable, CaseIterable, Identifiable {
    case normal          // serie normal
    case controlled      // toda la serie con bajada lenta y controlada
    case negativesOnly   // solo negativas: asistido al subir, bajada propia
    var id: String { rawValue }

    var label: String {
        switch self {
        case .normal: "Normal"
        case .controlled: "Bajada lenta"
        case .negativesOnly: "Solo negativas"
        }
    }
}
