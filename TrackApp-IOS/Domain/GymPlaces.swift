//
//  GymPlaces.swift
//  TrackApp-IOS
//
//  Sitios donde entrenas (casa, gimnasio…) y el material de cada uno: tipos de
//  equipo, mancuernas, kettlebells, barra, discos y la pila de pesos de cada
//  máquina o polea. La progresión, los métodos de serie, los sustitutos y la
//  calculadora de discos trabajan con lo que se puede cargar en el sitio activo.
//  Puro (sin SwiftUI/SwiftData) para poder probarlo desde Tests/.
//

import Foundation

struct GymPlace: Codable, Equatable, Hashable, Identifiable {
    var id = UUID()
    var name: String
    /// Tipos de equipo que hay. El peso corporal está siempre.
    var equipment: [Equipment]
    /// Mancuernas de peso fijo que hay (kg por mancuerna).
    var dumbbellsKg: [Double] = []
    /// Mancuernas de barra con discos: peso de cada barra, tamaño de disco y discos
    /// en total para las dos. Opcionales para leer los sitios guardados antes.
    var dumbbellHandleKg: Double?
    var dumbbellDiscKg: Double?
    var dumbbellDiscCount: Int?
    var kettlebellsKg: [Double] = []
    var barKg: Double = 20
    /// Tipos de disco (se cargan por parejas, uno a cada lado).
    var platesKg: [Double] = []
    /// Pila de pesos de cada máquina o polea, por ejercicio del banco.
    var machines: [MachineStack] = []

    func has(_ e: Equipment) -> Bool { e == .pesoCorporal || e == .otro || equipment.contains(e) }

    /// El ejercicio se puede hacer aquí: su equipo principal y todos los extra.
    func allows(_ main: Equipment, extra: [Equipment] = []) -> Bool {
        has(main) && extra.allSatisfy(has)
    }

    func machine(for exerciseID: UUID) -> MachineStack? { machines.first { $0.exerciseID == exerciseID } }

    var hasDiscDumbbells: Bool { dumbbellHandleKg != nil }

    /// Lo que se puede llevar en una sola mano (paseo del granjero, remo a una mano): una
    /// mancuerna con cualquier número de discos, hasta todos, las fijas, las
    /// kettlebells o un disco suelto cogido por el borde.
    var singleHandWeights: [Double] {
        var out = kettlebellsKg + platesKg
        if let handle = dumbbellHandleKg {
            let disc = dumbbellDiscKg ?? 2.5
            let count = disc > 0 ? max(0, dumbbellDiscCount ?? 0) : 0
            out += (0...count).map { LoadGrid.round(handle + disc * Double($0)) }
        } else {
            out += dumbbellsKg
        }
        return Array(Set(out.map(LoadGrid.round))).sorted()
    }

    /// Pesos por mano que se pueden montar: los fijos o, con barra y discos, la barra más
    /// los discos que quepan con las dos iguales (también impares: dos a un lado y uno al
    /// otro) y un disco suelto en cada mano.
    var dumbbellWeights: [Double] {
        guard let handle = dumbbellHandleKg else { return dumbbellsKg }
        let disc = dumbbellDiscKg ?? 2.5
        let steps = disc > 0 ? max(0, (dumbbellDiscCount ?? 0) / 2) : 0
        let loose = (dumbbellDiscCount ?? 0) >= 2 ? [disc] : []
        return Array(Set((0...steps).map { LoadGrid.round(handle + disc * Double($0)) } + loose)).sorted()
    }

    /// Casa: el material que tiene el usuario (mancuernas de discos de 2,5 kg hasta 10 kg por mano).
    static func home() -> GymPlace {
        GymPlace(name: "Casa", equipment: [.mancuernas, .ruedaAbdominal], dumbbellsKg: [5, 10],
                 barKg: 5, platesKg: [20, 2.5])
    }

    /// Gimnasio estándar: todo el equipo y la gama habitual de pesos.
    static func gym(barKg: Double = 20, platesKg: [Double] = [25, 20, 15, 10, 5, 2.5, 1.25]) -> GymPlace {
        GymPlace(name: "Gimnasio", equipment: Equipment.allCases.filter { $0 != .otro },
                 dumbbellsKg: Array(stride(from: 2.0, through: 40, by: 2)),
                 kettlebellsKg: [8, 12, 16, 20, 24, 28, 32],
                 barKg: barKg, platesKg: platesKg)
    }
}

/// Pila de una máquina o polea: de `minKg` a `maxKg` de `stepKg` en `stepKg`.
struct MachineStack: Codable, Equatable, Hashable, Identifiable {
    var exerciseID: UUID
    var name: String
    var minKg: Double = 5
    var stepKg: Double = 5
    var maxKg: Double = 100
    var id: UUID { exerciseID }

    var weights: [Double] {
        guard stepKg > 0, maxKg >= minKg else { return [minKg] }
        return stride(from: minKg, through: maxKg + 0.001, by: stepKg).map(LoadGrid.round)
    }
}

/// Pesos que se pueden cargar de verdad, para redondear sugerencias.
enum LoadGrid {
    static func round(_ v: Double) -> Double { (v * 100).rounded() / 100 }

    /// Pesos posibles para ese equipo en el sitio, de menor a mayor. nil = sin
    /// rejilla conocida: el que llama usa el incremento del ejercicio.
    static func weights(equipment: Equipment, exerciseID: UUID?, isBodyweight: Bool,
                        at place: GymPlace?) -> [Double]? {
        guard let place else { return nil }
        if let id = exerciseID, let m = place.machine(for: id) { return m.weights }
        // Lastre: discos sumados o una sola mancuerna (no varias, que no hay).
        if isBodyweight {
            guard !place.platesKg.isEmpty else { return nil }
            return Array(Set(singleLoads(place.platesKg) + place.dumbbellWeights.filter { $0 > 0 })).sorted()
        }
        let grid: [Double]?
        switch equipment {
        case .mancuernas: grid = place.dumbbellWeights
        case .kettlebell: grid = place.kettlebellsKg
        case .barraDiscos: grid = barbell(bar: place.barKg, plates: place.platesKg)
        // shortcut: la EZ se supone de 10 kg; añade su peso al sitio si alguna vez importa.
        case .barraEZ: grid = barbell(bar: 10, plates: place.platesKg)
        default: grid = nil
        }
        guard let grid, !grid.isEmpty else { return nil }
        return Array(Set(grid.map(round))).sorted()
    }

    /// Barra + parejas de discos. shortcut: supone discos ilimitados de cada tipo.
    static func barbell(bar: Double, plates: [Double], maxKg: Double = 300) -> [Double] {
        let side = sums(of: plates, upTo: (maxKg - bar) / 2)
        return side.map { round(bar + 2 * $0) }
    }

    /// Un disco o combinación colgando (cinturón de lastre, chaleco).
    static func singleLoads(_ weights: [Double], maxKg: Double = 60) -> [Double] {
        sums(of: weights, upTo: maxKg).filter { $0 > 0 }
    }

    /// Sumas alcanzables (incluido 0) con cantidades ilimitadas, en pasos de 0,25 kg.
    private static func sums(of items: [Double], upTo limit: Double) -> [Double] {
        let units = items.map { Int(($0 * 4).rounded()) }.filter { $0 > 0 }
        let cap = Int((limit * 4).rounded())
        guard cap > 0 else { return [0] }
        var ok = [Bool](repeating: false, count: cap + 1)
        ok[0] = true
        for i in 1...cap where units.contains(where: { $0 <= i && ok[i - $0] }) { ok[i] = true }
        return ok.indices.filter { ok[$0] }.map { Double($0) / 4 }
    }

    static func next(above w: Double, in grid: [Double]) -> Double? { grid.sorted().first { $0 > w + 0.001 } }
    static func next(below w: Double, in grid: [Double]) -> Double? { grid.sorted().last { $0 < w - 0.001 } }

    /// El peso de la rejilla más cercano por debajo (o el más ligero si todos pesan más).
    static func floor(_ w: Double, in grid: [Double]) -> Double {
        grid.sorted().last { $0 <= w + 0.001 } ?? grid.min() ?? w
    }

    /// Siguiente peso: de la rejilla del sitio o, sin ella, sumando el incremento.
    static func step(_ w: Double, up: Bool, grid: [Double]?, increment: Double) -> Double? {
        if let grid { return up ? next(above: w, in: grid) : next(below: w, in: grid) }
        let v = round(w + (up ? increment : -increment))
        return v > 0 ? v : nil
    }
}
