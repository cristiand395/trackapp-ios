//
//  GuidedRoutinePreset.swift
//  TrackApp-IOS
//
//  Puente entre la rutina editable (`GuidedRoutine`) y la que se hace (`PresetRoutine`):
//  copia editable de las rutinas de serie, y conversión con el dibujo, los consejos y
//  el porqué de cada ejercicio del banco.
//

import Foundation

/// Lo que cada ejercicio del banco trae por defecto, sacado de las rutinas de serie.
enum ExerciseDefaults {
    struct Entry {
        let figure: ExerciseFigure?
        let weightedFigure: ExerciseFigure?
        let cues: [String]
        let why: String
        let muscles: [MuscleShare]
        let equipment: Equipment
    }

    /// Por nombre del ejercicio del banco. Los bloques principales mandan sobre el calentamiento.
    static let byBank: [String: Entry] = {
        var out: [String: Entry] = [:]
        let blocks = PresetRoutine.all.flatMap(\.blocks).sorted { !$0.isWarmup && $1.isWarmup }
        for ex in blocks.flatMap(\.exercises) where out[ex.bank.name] == nil {
            // Fuera lo que depende del método o del peso de cada rutina: eso lo pone la conversión.
            let how = [ladderHow, ladderHowPerSide, ladderHowNonStop, ladderHowNonStopPerSide]
            let cues = ex.cues.filter { !how.contains($0) && !$0.contains("10-12") }
            out[ex.bank.name] = Entry(figure: ex.figure, weightedFigure: ex.weighted?.figure, cues: cues, why: ex.why,
                                      muscles: ex.bank.muscles, equipment: ex.bank.equipment)
        }
        return out
    }()

    static func figure(bankName: String, seedID: String?) -> ExerciseFigure? {
        byBank[bankName]?.figure ?? ExerciseFigure.forSeed(seedID)
    }

    /// Cómo se hace: lo editado por el usuario, lo de las rutinas de serie o lo del banco.
    static func cues(bankName: String, bank: GymExercise?, tips: [String: [String]]) -> [String] {
        tips[bankName] ?? byBank[bankName]?.cues ?? bank?.instructions ?? []
    }
}

extension GuidedRoutine {
    /// Copia editable de una rutina de serie.
    init(preset: PresetRoutine, place: GymPlace?) {
        self.init(id: preset.id, name: preset.name, icon: preset.icon, placeID: place?.id, placeName: place?.name ?? "Casa",
                  summary: preset.summary, frequency: preset.frequency, equipment: preset.equipment, notes: preset.rules)
        for block in preset.blocks {
            // "A · Dorsal: pullover en el suelo" → "Dorsal".
            let zone = block.isWarmup ? nil : block.title.split(separator: "·", maxSplits: 1).last
                .map { String($0.split(separator: ":").first ?? $0).trimmingCharacters(in: .whitespaces) }
            for ex in block.exercises {
                let item = Item(preset: ex, zone: zone)
                if block.isWarmup { warmup.append(item) } else { items.append(item) }
            }
        }
    }

    /// Lo que se hace: un bloque por ejercicio, con dibujo y consejos.
    func preset(bank: [String: GymExercise], tips: [String: [String]]) -> PresetRoutine {
        var used = Set<String>()
        // El id de cada ejercicio es su nombre: no puede repetirse dentro de la rutina.
        func unique(_ name: String, warmup: Bool) -> String {
            var n = warmup && items.contains(where: { $0.name == name }) ? "\(name) (calentamiento)" : name
            var k = 2
            while used.contains(n) { n = "\(name) \(k)"; k += 1 }
            used.insert(n)
            return n
        }
        var blocks: [PresetRoutine.Block] = []
        if !warmup.isEmpty {
            let secs = warmup.map { $0.seconds(warmup: true) }.reduce(0, +)
            blocks.append(PresetRoutine.Block(
                title: "Calentamiento", note: "Unos \(max(1, (secs + 30) / 60)) minutos.", isWarmup: true,
                exercises: warmup.map { exercise($0, name: unique($0.name, warmup: true), warmup: true, bank: bank, tips: tips) }))
        }
        for (i, item) in items.enumerated() {
            let letter = i < 26 ? String(UnicodeScalar(UInt8(65 + i))) : "\(i + 1)"
            let mins = max(1, (item.seconds(warmup: false) + 30) / 60)
            let note = item.method == .ladder
                ? "Unos \(mins) minutos: \(item.dose)."
                : "Unos \(mins) minutos."
            blocks.append(PresetRoutine.Block(
                title: "\(letter) · \(item.zone.flatMap { $0.isEmpty ? nil : $0 } ?? item.name)", note: note,
                exercises: [exercise(item, name: unique(item.name, warmup: false), warmup: false, bank: bank, tips: tips)]))
        }
        return PresetRoutine(id: id, name: name, icon: icon,
                             summary: summary.isEmpty ? subtitle : summary, minutes: minutes,
                             frequency: frequency.isEmpty ? "A tu ritmo" : frequency,
                             equipment: equipment.isEmpty ? (placeName.map { "Material de \($0)" } ?? "") : equipment,
                             blocks: blocks, rules: notes)
    }

    private func exercise(_ item: Item, name: String, warmup: Bool, bank: [String: GymExercise],
                          tips: [String: [String]]) -> PresetRoutine.Exercise {
        let ex = bank[item.bankName]
        let defaults = ExerciseDefaults.byBank[item.bankName]
        var cues: [String] = []
        if item.method == .ladder {
            cues.append(item.isNonStopLadder ? (item.perSide ? ladderHowNonStopPerSide : ladderHowNonStop)
                                             : (item.perSide ? ladderHowPerSide : ladderHow))
        }
        if !warmup, item.method != .time, item.load != .none {
            cues.append(item.load == .extra
                        ? "Con lastre, el peso con el que harías \(item.range) repeticiones como máximo."
                        : "Peso con el que harías \(item.range) repeticiones como máximo.")
        }
        cues += ExerciseDefaults.cues(bankName: item.bankName, bank: ex, tips: tips)
        let figure = ExerciseDefaults.figure(bankName: item.bankName, seedID: ex?.seedID)
        let weighted = item.load == .extra
            ? PresetRoutine.Weighted(how: item.loadHow ?? "Añade peso: una mochila con discos, una tobillera o una mancuerna.",
                                     figure: defaults?.weightedFigure ?? figure, maxKg: item.maxKg ?? 20)
            : nil
        let low = max(1, item.low), high = max(low, item.high)
        return PresetRoutine.Exercise(
            name: name, dose: item.dose,
            target: item.method == .time ? .seconds(low...high) : .reps(low...high),
            sets: item.sets, restSeconds: item.rest(warmup: warmup),
            perSide: item.perSide, sideName: item.sideName,
            usesWeight: item.load == .dumbbells || item.load == .oneHand, oneHand: item.load == .oneHand,
            ladder: item.method == .ladder, ladderNoRest: item.isNonStopLadder, cues: cues, why: item.why ?? defaults?.why ?? "", swap: item.swap,
            weighted: weighted, startWeighted: item.load == .extra && item.startWeighted, figure: figure,
            bank: PresetRoutine.BankRef(name: item.bankName,
                                        muscles: ex.map(\.involvement).flatMap { $0.isEmpty ? nil : $0 } ?? defaults?.muscles ?? [],
                                        equipment: ex?.equipment ?? defaults?.equipment ?? .pesoCorporal))
    }
}

extension GuidedRoutine.Item {
    init(preset ex: PresetRoutine.Exercise, zone: String?) {
        let range: ClosedRange<Int>
        let method: GuidedRoutine.Method
        switch ex.target {
        case .reps(let r): range = r; method = ex.ladder ? .ladder : .sets
        case .seconds(let r): range = r; method = .time
        }
        let load: GuidedRoutine.Load = ex.usesWeight ? (ex.oneHand ? .oneHand : .dumbbells) : ex.weighted != nil ? .extra : .none
        self.init(bankName: ex.bank.name, name: ex.name, zone: zone, method: method,
                  rounds: method == .ladder ? max(1, ex.sets / SetMethods.ladderPattern.count) : ex.sets,
                  low: range.lowerBound, high: range.upperBound, perSide: ex.perSide, sideName: ex.sideName,
                  load: load, loadHow: ex.weighted?.how, startWeighted: ex.startWeighted, maxKg: ex.weighted?.maxKg,
                  restSeconds: method == .ladder ? nil : ex.restSeconds,
                  ladderNoRest: ex.ladder && ex.ladderNoRest ? true : nil, why: ex.why, swap: ex.swap)
    }

    /// Nuevo desde el banco: series con el peso que pide su equipo.
    init(bank ex: GymExercise) {
        let load: GuidedRoutine.Load = switch ex.equipment {
        case .mancuernas: .dumbbells
        case .kettlebell, .balonMedicinal: .oneHand
        case .pesoCorporal, .barraDominadas, .paralelas, .anillas, .trx, .ruedaAbdominal: .extra
        default: .dumbbells
        }
        self.init(bankName: ex.name, name: ex.name, zone: ex.involvement.first?.muscle.label,
                  method: .sets, rounds: 3, low: 10, high: 12, load: load)
    }
}
