//
//  WorkoutDraft.swift
//  TrackApp-IOS
//
//  Borrador editable de sesión de entreno: convergen el resumen por texto (IA),
//  el registro manual y "repetir último". Al guardar crea Workout + series y los
//  ejercicios nuevos del banco.
//

import Foundation
import Observation
import SwiftData

/// Se copia a disco con el entreno sin guardar (PendingWorkouts): campos nuevos, opcionales.
struct DraftSet: Identifiable, Equatable, Codable {
    var id = UUID()
    var reps: Int?
    var weightKg: Double?
    var holdSeconds: Int?
    var isWarmup = false
    var tempo: Tempo?
    var eccentricMode: EccentricMode = .normal
    /// Descanso real después de esta serie (s).
    var restSeconds: Int?
    /// Reps en reserva al acabar la serie.
    var rir: Int?
    /// Método (escalera, pirámide…) y descanso previsto tras la serie.
    var style: SetStyle = .normal
    var plannedRest: Int?
    /// Reps que pide el método en esta fila (pista; no se guarda hasta que las escribes).
    var plannedReps: Int?
}

struct DraftExercise: Identifiable, Equatable, Codable {
    var id = UUID()
    var name: String
    var kind: ExerciseKind
    var involvement: [MuscleShare]
    var equipment: Equipment = .otro
    /// Alias propuestos (solo relevantes si el ejercicio es nuevo).
    var aliases: [String] = []
    /// Datos propuestos por la IA para un ejercicio nuevo.
    var family: String?
    var isCompound = true
    var instructions: [String] = []
    var tips: [String] = []
    /// id del ejercicio del banco si ya existe; nil = se creará al guardar.
    var bankID: UUID?
    var sets: [DraftSet]
    /// Ejercicios del banco parecidos (para preguntar "¿es este?" antes de crear uno nuevo).
    var suggestions: [UUID] = []
    /// Nombre tal como lo dijo el usuario; se guarda como alias si confirma una sugerencia.
    var learnAlias: String?
    /// Superserie a la que pertenece (nil = ejercicio único).
    var supersetID: UUID?
    /// Series de trabajo que pide la rutina guardada (nil = las de Ajustes).
    var plannedSets: Int?
    /// Descanso entre series que pide la rutina guardada (ejercicio suelto).
    var routineRest: Int?
}

extension DraftExercise {
    /// Ejercicio nuevo a partir del reconocimiento IA. El nombre que escribió el
    /// usuario se guarda como alias si difiere del canónico.
    init(match: GeminiClient.ExerciseMatch, typedName: String) {
        var aliases = match.aliases ?? []
        let typed = typedName.trimmingCharacters(in: .whitespaces)
        if !typed.isEmpty, match.canonical.lowercased() != typed.lowercased(),
           !aliases.contains(where: { $0.lowercased() == typed.lowercased() }) {
            aliases.append(typed)
        }
        let equipment = Equipment(rawValue: match.equipment ?? "") ?? .otro
        self.init(name: match.canonical,
                  kind: ExerciseKind(rawValue: match.kind ?? "") ?? equipment.defaultKind,
                  involvement: GeminiClient.shares(from: match.muscles),
                  equipment: equipment,
                  aliases: aliases,
                  family: match.family,
                  isCompound: match.compound ?? true,
                  instructions: match.instructions ?? [],
                  tips: match.tips ?? [],
                  bankID: nil,
                  sets: [DraftSet()])
    }

    /// Borrador que apunta a un ejercicio existente del banco.
    init(bank ex: GymExercise) {
        self.init(name: ex.name, kind: ex.kind, involvement: ex.involvement,
                  equipment: ex.equipment, bankID: ex.id, sets: [DraftSet()])
    }

    /// Crea el ejercicio del banco correspondiente (no lo inserta).
    func makeBankExercise() -> GymExercise {
        GymExercise(name: name, aliases: aliases, kind: kind, involvement: involvement,
                    equipment: equipment, family: family, isCompound: isCompound,
                    instructions: instructions, tips: tips)
    }
}

@Observable
final class WorkoutDraft: Identifiable {
    let id: UUID
    var name: String
    var kind: WorkoutKind
    var date: Date
    var durationMin: Int?
    var intensity: String?
    var areas: [String]
    var notes: String = ""
    var entries: [DraftExercise]
    /// Descanso entre rondas de cada superserie (s), por `supersetID`.
    var restSeconds: [UUID: Int] = [:]
    /// Sesión guardada que se está corrigiendo (nil = sesión nueva).
    var editing: Workout?
    /// true = el borrador es una rutina guardada (plantilla), no una sesión.
    var isRoutine = false
    /// Rutina guardada que se edita o de la que sale la sesión.
    var routineID: UUID?

    static let defaultSupersetRest = 90

    /// Bloque de trabajo = una pantalla: un ejercicio único o una superserie.
    struct Block: Identifiable, Equatable {
        let id: UUID
        let entryIDs: [UUID]
        var isSuperset: Bool { entryIDs.count > 1 }
    }

    var blocks: [Block] {
        var out: [Block] = []
        for e in entries {
            if let sid = e.supersetID, let i = out.firstIndex(where: { $0.id == sid }) {
                out[i] = Block(id: sid, entryIDs: out[i].entryIDs + [e.id])
            } else {
                out.append(Block(id: e.supersetID ?? e.id, entryIDs: [e.id]))
            }
        }
        return out
    }

    func entry(_ id: UUID) -> DraftExercise? { entries.first { $0.id == id } }

    func mutateEntry(_ id: UUID, _ transform: (inout DraftExercise) -> Void) {
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
        transform(&entries[i])
    }

    func mutateSet(_ entryID: UUID, _ setID: UUID, _ transform: (inout DraftSet) -> Void) {
        mutateEntry(entryID) { e in
            if let j = e.sets.firstIndex(where: { $0.id == setID }) { transform(&e.sets[j]) }
        }
    }

    /// Añade una serie copiando la anterior (carga, reps, tempo, modo).
    func addSet(to entryID: UUID) {
        mutateEntry(entryID) { e in
            let last = e.sets.last
            e.sets.append(DraftSet(reps: last?.reps, weightKg: last?.weightKg, holdSeconds: last?.holdSeconds,
                                   tempo: last?.tempo, eccentricMode: last?.eccentricMode ?? .normal))
        }
    }

    /// Añade ejercicios sueltos o, si son 2+, como una superserie nueva. Un
    /// ejercicio recién elegido (una serie vacía) recibe las series por defecto
    /// de las preferencias y, si está activado, una de calentamiento en pesas.
    func append(_ picked: [DraftExercise], asSuperset: Bool,
                sets: Int = 1, warmupSet: Bool = false, rest: Int = WorkoutDraft.defaultSupersetRest) {
        let prepared = picked.map { e -> DraftExercise in
            var e = e
            guard e.sets.count == 1, e.sets[0] == DraftSet(id: e.sets[0].id) else { return e }
            var list = (0..<max(1, sets)).map { _ in DraftSet() }
            if warmupSet, e.kind == .pesas { list.insert(DraftSet(isWarmup: true), at: 0) }
            e.sets = list
            return e
        }
        guard asSuperset, prepared.count > 1 else { entries += prepared; return }
        let sid = UUID()
        entries += prepared.map { var e = $0; e.supersetID = sid; return e }
        restSeconds[sid] = rest
    }

    /// Une el bloque con el anterior en una superserie (o lo suma a la del anterior).
    func joinWithPrevious(_ block: Block) {
        let all = blocks
        guard let i = all.firstIndex(of: block), i > 0 else { return }
        let prev = all[i - 1]
        let sid = prev.isSuperset ? prev.id : UUID()
        if !prev.isSuperset { restSeconds[sid] = restSeconds[block.id] ?? Self.defaultSupersetRest }
        if block.isSuperset { restSeconds[block.id] = nil }
        for id in prev.entryIDs + block.entryIDs { mutateEntry(id) { $0.supersetID = sid } }
    }

    /// Saca un ejercicio de su superserie: queda suelto justo después de ella.
    /// Si en la superserie queda uno solo, también vuelve a ser suelto.
    func detach(_ entryID: UUID) {
        guard var e = entry(entryID), let sid = e.supersetID else { return }
        entries.removeAll { $0.id == entryID }
        e.supersetID = nil
        let last = entries.lastIndex { $0.supersetID == sid } ?? entries.count - 1
        entries.insert(e, at: last + 1)
        dissolveIfSingle(sid)
    }

    /// Quita un ejercicio (de una superserie, solo ese).
    func removeEntry(_ entryID: UUID) {
        let sid = entry(entryID)?.supersetID
        entries.removeAll { $0.id == entryID }
        if let sid { dissolveIfSingle(sid) }
    }

    private func dissolveIfSingle(_ sid: UUID) {
        let left = entries.filter { $0.supersetID == sid }
        guard left.count < 2 else { return }
        for e in left { mutateEntry(e.id) { $0.supersetID = nil } }
        restSeconds[sid] = nil
    }

    /// Sube (-1) o baja (+1) el bloque un puesto.
    func move(_ block: Block, by offset: Int) {
        var all = blocks
        guard let i = all.firstIndex(of: block), all.indices.contains(i + offset) else { return }
        all.swapAt(i, i + offset)
        entries = all.flatMap(\.entryIDs).compactMap(entry)
    }

    /// Nombre automático: los 2 grupos musculares con más trabajo ("Pecho y Tríceps").
    var autoName: String {
        let top = SessionSummary.groupShares(entries.map { ($0.involvement, $0.sets.filter { !$0.isWarmup }.count) })
            .prefix(2).map(\.group.label)
        switch top.count {
        case 0: return kind.label
        case 1: return top[0]
        default: return "\(top[0]) y \(top[1])"
        }
    }

    init(id: UUID = UUID(), name: String = "Entreno", kind: WorkoutKind = .fuerza, date: Date = .now,
         durationMin: Int? = nil, intensity: String? = nil, areas: [String] = [],
         entries: [DraftExercise] = []) {
        self.id = id
        self.name = name
        self.kind = kind
        self.date = date
        self.durationMin = durationMin
        self.intensity = intensity
        self.areas = areas
        self.entries = entries
    }

    /// Copia en disco de la sesión sin guardar (ver PendingWorkouts).
    struct Backup: Codable, Equatable, Identifiable {
        var id: UUID
        var name: String
        var kind: WorkoutKind
        var date: Date
        var durationMin: Int?
        var intensity: String?
        var areas: [String]
        var notes: String
        var entries: [DraftExercise]
        var restSeconds: [UUID: Int]
        var routineID: UUID?

        var setsDone: Int {
            entries.flatMap(\.sets).filter { ($0.reps ?? 0) > 0 || ($0.holdSeconds ?? 0) > 0 }.count
        }
    }

    var backup: Backup {
        Backup(id: id, name: name, kind: kind, date: date, durationMin: durationMin, intensity: intensity,
               areas: areas, notes: notes, entries: entries, restSeconds: restSeconds, routineID: routineID)
    }

    convenience init(_ b: Backup) {
        self.init(id: b.id, name: b.name, kind: b.kind, date: b.date, durationMin: b.durationMin,
                  intensity: b.intensity, areas: b.areas, entries: b.entries)
        notes = b.notes
        restSeconds = b.restSeconds
        routineID = b.routineID
    }

    var canSave: Bool {
        !entries.isEmpty || kind == .movilidad
    }

    /// Nº de ejercicios que se crearán en el banco al guardar.
    var newExerciseCount: Int { entries.filter { $0.bankID == nil }.count }

    // MARK: - Guardado

    /// Crea los ejercicios nuevos, la sesión y sus series. Devuelve el Workout.
    @MainActor
    @discardableResult
    func save(context: ModelContext, watchMergeWindow: TimeInterval? = nil) throws -> Workout {
        let workout: Workout
        // Series que ya tenía la sesión corregida: se actualizan en su sitio (mismo id,
        // misma fecha de alta) y las que ya no están se borran.
        var oldRows: [UUID: WorkoutSetEntry] = [:]
        if let editing {
            workout = editing
            workout.date = date
            workout.kind = kind
            workout.durationMin = durationMin
            workout.notes = notes.isEmpty ? nil : notes
            oldRows = Dictionary(editing.sets.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        } else if let watch = try Self.watchSessionToFill(near: date, kind: kind, context: context,
                                                   maxGap: watchMergeWindow) {
            // El Apple Watch ya registró esta sesión: las series van dentro de
            // ella (con su pulso y sus kcal) en vez de duplicarla.
            workout = watch
            workout.name = autoName
            workout.kind = kind
            if workout.durationMin == nil { workout.durationMin = durationMin }
            if workout.intensity == nil { workout.intensity = intensity }
            if workout.areas.isEmpty { workout.areas = areas }
            if !notes.isEmpty { workout.notes = notes }
        } else {
            workout = Workout(date: date, name: autoName, kind: kind,
                              durationMin: durationMin, intensity: intensity, areas: areas,
                              notes: notes.isEmpty ? nil : notes)
            context.insert(workout)
        }

        // 1) Resolver o crear el ejercicio del banco de cada entrada.
        let resolved = try resolveBank(context: context)

        // 2) Series en el orden real: una superserie se guarda intercalada por rondas.
        var order = 0
        func write(_ entry: DraftExercise, _ s: DraftSet) {
            guard let exercise = resolved[entry.id] else { return }
            let row: WorkoutSetEntry
            if let old = oldRows.removeValue(forKey: s.id) {
                row = old
                row.exerciseID = exercise.id
                row.exerciseName = exercise.name
                row.order = order
                row.weightKg = s.weightKg
                row.reps = s.reps
                row.holdSeconds = s.holdSeconds
                row.isWarmup = s.isWarmup
                row.tempo = s.tempo
                row.eccentricMode = s.eccentricMode
                row.supersetGroup = nil
            } else {
                row = WorkoutSetEntry(exerciseID: exercise.id, exerciseName: exercise.name,
                                      order: order, weightKg: s.weightKg, reps: s.reps,
                                      holdSeconds: s.holdSeconds, isWarmup: s.isWarmup,
                                      tempo: s.tempo, eccentricMode: s.eccentricMode)
                // En una sesión pasada, la serie nueva lleva su fecha (el historial ordena por alta).
                if editing != nil { row.createdAt = workout.date }
                context.insert(row)
            }
            row.restSeconds = s.restSeconds
            row.rir = s.rir
            row.setStyle = s.style
            row.plannedRestSeconds = s.plannedRest
            if let sid = entry.supersetID {
                row.supersetGroup = sid.uuidString
                row.plannedRestSeconds = restSeconds[sid]
            }
            row.workout = workout
            order += 1
        }
        for block in blocks {
            let group = block.entryIDs.compactMap(entry)
            let rounds = group.map(\.sets.count).max() ?? 0
            if block.isSuperset {
                for r in 0..<rounds { for e in group where r < e.sets.count { write(e, e.sets[r]) } }
            } else {
                for e in group { for s in e.sets { write(e, s) } }
            }
        }
        for gone in oldRows.values { context.delete(gone) }
        try context.save()
        return workout
    }

    /// Ejercicio del banco de cada entrada (por id de la entrada); crea los que faltan.
    @MainActor
    func resolveBank(context: ModelContext) throws -> [UUID: GymExercise] {
        var resolved: [UUID: GymExercise] = [:]
        for entry in entries {
            let exercise: GymExercise
            if let bankID = entry.bankID,
               let existing = try context.fetch(FetchDescriptor<GymExercise>(
                   predicate: #Predicate { $0.id == bankID })).first {
                exercise = existing
            } else if let byName = try Self.exactName(entry.name, context: context) {
                exercise = byName   // el nombre es único: nunca crear otro igual
            } else {
                let created = entry.makeBankExercise()
                context.insert(created)
                exercise = created
            }
            if let alias = entry.learnAlias { exercise.learnAlias(alias) }
            resolved[entry.id] = exercise
        }
        return resolved
    }

    /// La rutina guardada que describe este borrador: ejercicios, series y superseries
    /// (sin pesos ni reps: el objetivo de cada día lo pone el motor de progresión).
    @MainActor
    func asRoutine(context: ModelContext) throws -> SavedRoutine {
        let bank = try resolveBank(context: context)
        try context.save()
        var items: [SavedRoutine.Item] = []
        for block in blocks {
            for e in block.entryIDs.compactMap(entry) {
                let work = e.sets.filter { !$0.isWarmup }
                items.append(.init(exerciseID: bank[e.id]?.id, name: bank[e.id]?.name ?? e.name,
                                   sets: max(1, work.count), warmup: e.sets.contains(where: \.isWarmup),
                                   group: block.isSuperset ? block.id : nil,
                                   restSeconds: block.isSuperset ? restSeconds[block.id] : work.first?.plannedRest ?? e.routineRest))
            }
        }
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        return SavedRoutine(id: routineID ?? UUID(), name: trimmed.isEmpty ? autoName : trimmed, items: items)
    }

    /// Sesión de hoy a partir de una rutina guardada: series vacías que el objetivo
    /// de cada ejercicio rellena al abrir su bloque. `asTemplate` = para editar la rutina.
    @MainActor
    static func from(_ routine: SavedRoutine, context: ModelContext, asTemplate: Bool = false) -> WorkoutDraft {
        let bank = (try? context.fetch(FetchDescriptor<GymExercise>())) ?? []
        var rest: [UUID: Int] = [:]
        let entries: [DraftExercise] = routine.items.map { item in
            var e = bank.first { $0.id == item.exerciseID }.map(DraftExercise.init(bank:))
                ?? DraftExercise(name: item.name, kind: .pesas, involvement: [], sets: [])
            let single = item.group == nil
            e.sets = (item.warmup ? [DraftSet(isWarmup: true)] : [])
                + (0..<max(1, item.sets)).map { _ in DraftSet(plannedRest: single ? item.restSeconds : nil) }
            e.plannedSets = max(1, item.sets)
            e.routineRest = single ? item.restSeconds : nil
            e.supersetID = item.group
            if let g = item.group { rest[g] = item.restSeconds ?? rest[g] ?? defaultSupersetRest }
            return e
        }
        let draft = WorkoutDraft(name: asTemplate ? routine.name : "Entreno", kind: .fuerza, entries: entries)
        draft.restSeconds = rest
        draft.routineID = routine.id
        draft.isRoutine = asTemplate
        return draft
    }

    /// Sesión del Apple Watch del mismo día, aún sin series, la más cercana en
    /// hora a `date`. Movilidad solo con movilidad: el yoga de la mañana no absorbe el gym.
    /// `maxGap` limita la distancia en hora (nil = todo el día).
    @MainActor
    static func watchSessionToFill(near date: Date, kind: WorkoutKind, context: ModelContext,
                                   maxGap: TimeInterval? = nil) throws -> Workout? {
        let cal = Calendar.current
        let start = cal.startOfDay(for: date)
        guard let end = cal.date(byAdding: .day, value: 1, to: start) else { return nil }
        let sameDay = try context.fetch(FetchDescriptor<Workout>(
            predicate: #Predicate { $0.date >= start && $0.date < end }))
        return sameDay
            .filter { $0.isFromWatch && $0.sets.isEmpty && ($0.kind == .movilidad) == (kind == .movilidad) }
            .filter { w in maxGap.map { abs(w.date.timeIntervalSince(date)) <= $0 } ?? true }
            .min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
    }

    /// Busca por nombre canónico exacto (sin tildes ni mayúsculas).
    static func exactName(_ name: String, context: ModelContext) throws -> GymExercise? {
        let key = SeedExercise.key(name)
        return try context.fetch(FetchDescriptor<GymExercise>()).first { SeedExercise.key($0.name) == key }
    }

    // MARK: - Constructores

    /// Desde el parseo de Gemini, cruzando con el banco actual.
    @MainActor
    static func fromParse(_ parse: GeminiClient.WorkoutParse, context: ModelContext) -> WorkoutDraft {
        var entries: [DraftExercise] = []
        var supersets: [Int: UUID] = [:]
        var rest: [UUID: Int] = [:]
        let all = (try? context.fetch(FetchDescriptor<GymExercise>())) ?? []
        for ex in parse.exercises ?? [] {
            let bank = ex.matched.flatMap { m in all.first { SeedExercise.key($0.name) == SeedExercise.key(m) } }
                ?? GymExercise.strongMatch(ex.matched ?? ex.name, in: all)
                ?? GymExercise.strongMatch(ex.name, in: all)
            // Sin coincidencia fiable: parecidos para que el usuario confirme.
            var suggestions: [UUID] = []
            if bank == nil {
                for c in GymExercise.candidates(for: ex.name, in: all) + GymExercise.candidates(for: ex.matched ?? "", in: all)
                where !suggestions.contains(c.id) { suggestions.append(c.id) }
            }
            let sets = ex.sets.map { s in
                DraftSet(reps: s.reps, weightKg: s.weight_kg,
                         holdSeconds: s.hold_seconds, isWarmup: s.warmup ?? false,
                         tempo: s.tempo.flatMap(Tempo.init(notation:)),
                         eccentricMode: EccentricMode(rawValue: s.eccentric ?? "") ?? .normal)
            }
            let equipment = Equipment(rawValue: ex.equipment ?? "") ?? .otro
            let sid = ex.superset.map { n in supersets[n] ?? { let u = UUID(); supersets[n] = u; return u }() }
            if let sid { rest[sid] = ex.rest_seconds ?? rest[sid] ?? WorkoutDraft.defaultSupersetRest }
            entries.append(DraftExercise(
                name: bank?.name ?? ex.name.capitalizedFirst,
                kind: bank?.kind ?? ExerciseKind(rawValue: ex.kind ?? "") ?? equipment.defaultKind,
                involvement: bank?.involvement ?? GeminiClient.shares(from: ex.muscles),
                equipment: bank?.equipment ?? equipment,
                aliases: bank == nil ? (ex.aliases ?? []) : [],
                family: bank == nil ? ex.family : nil,
                isCompound: bank?.isCompound ?? (ex.compound ?? true),
                instructions: bank == nil ? (ex.instructions ?? []) : [],
                tips: bank == nil ? (ex.tips ?? []) : [],
                bankID: bank?.id,
                sets: sets.isEmpty ? [DraftSet()] : sets,
                suggestions: Array(suggestions.prefix(3)),
                supersetID: sid))
        }
        let draft = WorkoutDraft(
            name: parse.name ?? "Entreno",
            kind: WorkoutKind(rawValue: parse.kind ?? "") ?? (entries.isEmpty ? .movilidad : .fuerza),
            durationMin: parse.duration_min,
            intensity: parse.intensity,
            areas: parse.areas ?? [],
            entries: entries)
        draft.restSeconds = rest
        return draft
    }

    /// Copia de una sesión guardada, con fecha de hoy ("repetir último").
    @MainActor
    static func repeating(_ workout: Workout, context: ModelContext) -> WorkoutDraft {
        copy(of: workout, context: context, editing: false)
    }

    /// La sesión guardada tal cual (fecha, RIR, descansos y notas) para corregirla.
    @MainActor
    static func editing(_ workout: Workout, context: ModelContext) -> WorkoutDraft {
        copy(of: workout, context: context, editing: true)
    }

    @MainActor
    private static func copy(of workout: Workout, context: ModelContext, editing: Bool) -> WorkoutDraft {
        // Agrupar series por ejercicio conservando el orden.
        var groups: [(exerciseID: UUID, name: String, sets: [WorkoutSetEntry])] = []
        for s in workout.sets.sorted(by: { $0.order < $1.order }) {
            if let i = groups.firstIndex(where: { $0.exerciseID == s.exerciseID }) {
                groups[i].sets.append(s)
            } else {
                groups.append((s.exerciseID, s.exerciseName, [s]))
            }
        }
        var supersetIDs: [String: UUID] = [:]
        var rest: [UUID: Int] = [:]
        let entries: [DraftExercise] = groups.map { g in
            let bankID = g.exerciseID
            let groupKey = g.sets.first?.supersetGroup
            let sid = groupKey.map { key in supersetIDs[key] ?? { let u = UUID(); supersetIDs[key] = u; return u }() }
            if let sid, let r = g.sets.first?.plannedRestSeconds { rest[sid] = r }
            let bank = (try? context.fetch(FetchDescriptor<GymExercise>(
                predicate: #Predicate { $0.id == bankID })).first) ?? nil
            return DraftExercise(
                name: g.name,
                kind: bank?.kind ?? .pesas,
                involvement: bank?.involvement ?? [],
                equipment: bank?.equipment ?? .otro,
                bankID: bank?.id,
                sets: g.sets.map { s in
                    var d = DraftSet(reps: s.reps, weightKg: s.weightKg,
                                     holdSeconds: s.holdSeconds, isWarmup: s.isWarmup,
                                     tempo: s.tempo, eccentricMode: s.eccentricMode,
                                     style: s.setStyle,
                                     plannedRest: s.supersetGroup == nil ? s.plannedRestSeconds : nil)
                    if editing {
                        // Mismo id que la fila guardada: al guardar se actualiza en su sitio.
                        d.id = s.id
                        d.rir = s.rir
                        d.restSeconds = s.restSeconds
                    }
                    return d
                },
                supersetID: sid)
        }
        let draft = WorkoutDraft(name: workout.name, kind: workout.kind, date: editing ? workout.date : .now,
                                 durationMin: workout.durationMin, intensity: workout.intensity,
                                 areas: workout.areas, entries: entries)
        draft.restSeconds = rest
        if editing {
            draft.notes = workout.notes ?? ""
            draft.editing = workout
        }
        return draft
    }
}
