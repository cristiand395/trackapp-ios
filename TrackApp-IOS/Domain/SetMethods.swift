//
//  SetMethods.swift
//  TrackApp-IOS
//
//  Métodos de serie que se generan de una vez: escalera 3-7 (Stragier et al. 2019),
//  pirámide, rest-pause y drop set. Cada método devuelve las filas a rellenar con
//  sus reps objetivo, el peso redondeado a lo que hay en el sitio y el descanso
//  previsto tras cada una. Puro.
//

import Foundation

enum SetStyle: String, Codable, CaseIterable, Identifiable {
    case normal, escalera, piramide, restPause, drop
    var id: String { rawValue }

    var label: String {
        switch self {
        case .normal: "Series normales"
        case .escalera: "Escalera 3-7"
        case .piramide: "Pirámide"
        case .restPause: "Rest-pause"
        case .drop: "Drop set"
        }
    }

    var short: String {
        switch self {
        case .normal: ""
        case .escalera: "ESC"
        case .piramide: "PIR"
        case .restPause: "RP"
        case .drop: "DROP"
        }
    }

    var detail: String {
        switch self {
        case .normal: "Las series de siempre, con el descanso por defecto."
        case .escalera: "3, 4, 5, 6 y 7 reps con 15 s entre tramos; 2:30 y otra escalera. Peso con el que harías 10-12."
        case .piramide: "12, 10 y 8 reps subiendo el peso en cada serie."
        case .restPause: "Una serie a 1 rep del fallo y 3 mini-series con 15 s de pausa, mismo peso."
        case .drop: "Una serie cerca del fallo y, sin descanso, dos bajadas de peso de un 20 %."
        }
    }

    var icon: String {
        switch self {
        case .normal: "square.stack.3d.up"
        case .escalera: "stairs"
        case .piramide: "triangle"
        case .restPause: "pause.circle"
        case .drop: "arrow.down.right"
        }
    }
}

enum SetMethods {
    struct Row: Equatable {
        var reps: Int?
        var weightKg: Double?
        /// Descanso previsto después de esta fila (s). nil = el de siempre.
        var restAfter: Int?
        var style: SetStyle
    }

    static let ladderPattern = [3, 4, 5, 6, 7]

    /// Escalera 3-7 repetida `rounds` veces: 15 s entre tramos y 150 s entre escaleras.
    static func ladder(weightKg: Double?, rounds: Int = 2) -> [Row] {
        (0..<max(1, rounds)).flatMap { r in
            ladderPattern.enumerated().map { i, reps in
                let lastOfRound = i == ladderPattern.count - 1
                return Row(reps: reps, weightKg: weightKg,
                           restAfter: lastOfRound ? (r < rounds - 1 ? 150 : nil) : 15, style: .escalera)
            }
        }
    }

    /// ¿Se completaron las escaleras tal cual (todas las reps de cada tramo)?
    static func ladderComplete(_ reps: [Int?], rounds: Int = 2) -> Bool {
        guard reps.count >= ladderPattern.count * rounds else { return false }
        return reps.enumerated().allSatisfy { i, r in (r ?? 0) >= ladderPattern[i % ladderPattern.count] }
    }

    /// Pirámide ascendente 12-10-8: el peso sube un escalón por serie hasta `topWeightKg`.
    static func pyramid(topWeightKg: Double?, grid: [Double]?, increment: Double, rest: Int = 90) -> [Row] {
        let reps = [12, 10, 8]
        // De la serie más pesada hacia atrás: un escalón menos por serie.
        var weights: [Double?] = []
        var w = topWeightKg
        for _ in reps {
            weights.insert(w, at: 0)
            w = w.flatMap { LoadGrid.step($0, up: false, grid: grid, increment: increment) } ?? w
        }
        return zip(reps, weights).enumerated().map { i, pair in
            Row(reps: pair.0, weightKg: pair.1, restAfter: i < reps.count - 1 ? rest : nil, style: .piramide)
        }
    }

    /// Serie de activación (cuenta como normal para la progresión) + mini-series con 15 s.
    static func restPause(weightKg: Double?, minis: Int = 3) -> [Row] {
        [Row(reps: nil, weightKg: weightKg, restAfter: 15, style: .normal)]
            + (0..<minis).map { i in Row(reps: nil, weightKg: weightKg, restAfter: i < minis - 1 ? 15 : nil, style: .restPause) }
    }

    /// Serie principal + bajadas de ~20 % sin descanso, redondeadas a lo que hay.
    static func dropSet(weightKg: Double?, grid: [Double]?, increment: Double, drops: Int = 2) -> [Row] {
        var rows = [Row(reps: nil, weightKg: weightKg, restAfter: 0, style: .normal)]
        var current = weightKg
        for i in 0..<drops {
            if let w = current {
                let target = w * 0.8
                let rounded = grid.map { LoadGrid.floor(target, in: $0) } ?? LoadGrid.round((target / increment).rounded(.down) * increment)
                current = rounded < w - 0.001 ? rounded : LoadGrid.step(w, up: false, grid: grid, increment: increment)
            }
            rows.append(Row(reps: nil, weightKg: current, restAfter: i < drops - 1 ? 0 : nil, style: .drop))
        }
        return rows
    }
}
