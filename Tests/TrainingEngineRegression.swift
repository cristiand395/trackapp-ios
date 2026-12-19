import Foundation

/// Regresión del motor de entreno: sitios y rejillas de carga, progresión,
/// récords, métodos de serie, sustitutos, descarga, fuerza y rangos semanales.
/// Datos sintéticos (nunca datos reales).
@main
struct TrainingEngineRegression {
    static func main() {
        var checks = 0
        func require(_ condition: @autoclosure () -> Bool, _ message: String) {
            guard condition() else {
                fputs("FAIL: \(message)\n", stderr)
                exit(1)
            }
            checks += 1
        }
        let day = 86_400.0
        let t0 = Date(timeIntervalSince1970: 1_790_000_000)
        func session(_ i: Int, _ sets: [(Double?, Int?)], style: SetStyle = .normal) -> ExerciseProgression.Session {
            .init(date: t0.addingTimeInterval(Double(i) * 3 * day),
                  sets: sets.map { .init(weightKg: $0.0, reps: $0.1, style: style) })
        }
        typealias P = ExerciseProgression

        // MARK: Rejillas de carga
        let home = GymPlace.home()
        let gym = GymPlace.gym()
        require(LoadGrid.weights(equipment: .mancuernas, exerciseID: nil, isBodyweight: false, at: home) == [5, 10],
                "casa: mancuernas de 5 y 10 kg")
        let bar = LoadGrid.barbell(bar: 20, plates: [2.5])
        require(bar.prefix(3) == [20, 25, 30], "barra de 20 con discos de 2,5: de 5 en 5")
        require(LoadGrid.next(above: 60, in: LoadGrid.barbell(bar: 20, plates: [20, 10, 5, 2.5, 1.25])) == 62.5,
                "con discos de 1,25 se sube de 2,5 en 2,5")
        require(LoadGrid.barbell(bar: 20, plates: [20]).prefix(2) == [20, 60], "solo discos de 20: 20, 60…")
        let machineID = UUID()
        var withMachine = gym
        withMachine.machines = [MachineStack(exerciseID: machineID, name: "Prensa", minKg: 10, stepKg: 7.5, maxKg: 40)]
        require(LoadGrid.weights(equipment: .maquina, exerciseID: machineID, isBodyweight: false, at: withMachine) == [10, 17.5, 25, 32.5, 40],
                "la pila de la máquina manda")
        require(LoadGrid.weights(equipment: .maquina, exerciseID: UUID(), isBodyweight: false, at: gym) == nil,
                "máquina sin pila: sin rejilla")
        require(LoadGrid.step(10, up: true, grid: nil, increment: 2.5) == 12.5, "sin rejilla suma el incremento")
        require(LoadGrid.step(10, up: true, grid: [5, 10], increment: 2.5) == nil, "en la rejilla no hay más")
        require(home.allows(.mancuernas) && !home.allows(.maquina) && home.allows(.pesoCorporal), "qué se puede en casa")

        // MARK: Progresión: mancuernas de casa (salto de 5 a 10 kg)
        let rule = P.Rule(repMin: 8, repMax: 12, sets: 3)
        let homeGrid = [5.0, 10]
        let first = P.next(history: [], rule: rule, grid: homeGrid, increment: 2.5)
        require(first.kind == .first && first.weightKg == nil, "sin historial: primera vez")

        let topped = P.next(history: [session(0, [(5, 12), (5, 12), (5, 12)])], rule: rule, grid: homeGrid, increment: 2.5)
        require(topped.kind == .addHeavySet && topped.weightKg == 10 && topped.lightWeightKg == 5 && topped.heavySets == 1,
                "3×12 con 5 kg y salto del 100 %: una serie con 10 kg")
        require(topped.weight(forSet: 0) == 10 && topped.weight(forSet: 1) == 5, "peso por serie en el salto")

        let oneHeavy = P.next(history: [session(0, [(10, 8), (5, 12), (5, 12)])], rule: rule, grid: homeGrid, increment: 2.5)
        require(oneHeavy.kind == .addHeavySet && oneHeavy.heavySets == 2, "1 pesada aguantada: hoy 2")
        let heavyFail = P.next(history: [session(0, [(10, 6), (5, 12), (5, 12)])], rule: rule, grid: homeGrid, increment: 2.5)
        require(heavyFail.kind == .hold && heavyFail.heavySets == 1, "pesada por debajo del mínimo: repite el reparto")
        let twoHeavy = P.next(history: [session(0, [(10, 9), (10, 8), (5, 12)])], rule: rule, grid: homeGrid, increment: 2.5)
        require(twoHeavy.kind == .increase && twoHeavy.weightKg == 10 && twoHeavy.heavySets == nil,
                "2 de 3 pesadas: hoy todas con 10")

        // MARK: Progresión: gimnasio
        let gymGrid = LoadGrid.weights(equipment: .mancuernas, exerciseID: nil, isBodyweight: false, at: gym)
        let inc = P.next(history: [session(0, [(10, 12), (10, 12), (10, 13)])], rule: rule, grid: gymGrid, increment: 2.5)
        require(inc.kind == .increase && inc.weightKg == 12 && inc.reps == 8...12, "10 → 12 kg (20 %): sube todas")
        let hold = P.next(history: [session(0, [(10, 12), (10, 10), (10, 9)])], rule: rule, grid: gymGrid, increment: 2.5)
        require(hold.kind == .hold && hold.weightKg == 10 && hold.reason.contains("10, 9"), "en rango: mismo peso, +1 rep")
        let miss = P.next(history: [session(0, [(10, 9), (10, 7), (10, 6)])], rule: rule, grid: gymGrid, increment: 2.5)
        require(miss.kind == .hold && miss.weightKg == 10, "un fallo nunca sube")
        let stall = P.next(history: [session(0, [(10, 10), (10, 9), (10, 8)]),
                                      session(1, [(10, 10), (10, 8), (10, 7)]),
                                      session(2, [(10, 9), (10, 8), (10, 7)])],
                           rule: rule, grid: gymGrid, increment: 2.5)
        require(stall.kind == .deload && stall.weightKg == 8, "3 sesiones sin mejorar y fallo: baja a 8")
        let barbellInc = P.next(history: [session(0, [(60, 12), (60, 12), (60, 12)])], rule: rule,
                                grid: LoadGrid.barbell(bar: 20, plates: [20, 10, 5, 2.5, 1.25]), increment: 2.5)
        require(barbellInc.kind == .increase && barbellInc.weightKg == 62.5, "barra: +2,5 kg")
        let maxed = P.next(history: [session(0, [(10, 12), (10, 12), (10, 12)])], rule: rule, grid: homeGrid, increment: 2.5)
        require(maxed.kind == .harder && maxed.reps == 12...16, "sin más peso en casa: más reps o variante")
        let deloadWeek = P.next(history: [session(0, [(10, 12), (10, 12), (10, 12)])], rule: rule, grid: gymGrid,
                                increment: 2.5, deloadWeek: true)
        require(deloadWeek.kind == .deloadWeek && deloadWeek.sets == 2 && deloadWeek.weightKg == 10,
                "semana de descarga: mismo peso, mitad de series")

        // Corporal e isométricos.
        let bw = P.next(history: [session(0, [(nil, 12), (nil, 13), (nil, 12)])], rule: rule, grid: nil, increment: 2.5)
        require(bw.kind == .harder && bw.weightKg == nil, "corporal al tope: versión con peso")
        let bwHold = P.next(history: [session(0, [(nil, 10), (nil, 9), (nil, 8)])], rule: rule, grid: nil, increment: 2.5)
        require(bwHold.kind == .hold && bwHold.reps?.lowerBound == 9, "corporal: +1 sobre la peor serie")
        let holdSession = P.Session(date: t0, sets: [.init(holdSeconds: 30), .init(holdSeconds: 30), .init(holdSeconds: 25)])
        let iso = P.next(history: [holdSession], rule: P.Rule(repMin: 20, repMax: 45, sets: 3), grid: nil, increment: 2.5)
        require(iso.holdSeconds == 30, "isométrico: +5 s sobre la más corta")

        // Métodos.
        let ladderRows = SetMethods.ladder(weightKg: 10)
        require(ladderRows.map(\.reps) == [3, 4, 5, 6, 7, 3, 4, 5, 6, 7], "escalera 3-7 dos veces")
        require(ladderRows.map(\.restAfter) == [15, 15, 15, 15, 150, 15, 15, 15, 15, nil], "15 s y 2:30 entre escaleras")
        let ladderDone = P.next(history: [P.Session(date: t0, sets: ladderRows.map { .init(weightKg: 10, reps: $0.reps, style: .escalera) })],
                                rule: rule, grid: gymGrid, increment: 2.5)
        require(ladderDone.kind == .increase && ladderDone.weightKg == 12 && ladderDone.method == .escalera,
                "escaleras completas: sube")
        var failed = ladderRows.map { P.SetRecord(weightKg: 10, reps: $0.reps, style: .escalera) }
        failed[9].reps = 5
        let ladderFail = P.next(history: [P.Session(date: t0, sets: failed)], rule: rule, grid: gymGrid, increment: 2.5)
        require(ladderFail.kind == .hold && ladderFail.method == .escalera, "escalera incompleta: repite")

        require(SetMethods.pyramid(topWeightKg: 10, grid: gymGrid, increment: 2.5).map(\.weightKg) == [6, 8, 10],
                "pirámide 12-10-8 subiendo peso")
        require(SetMethods.pyramid(topWeightKg: 10, grid: homeGrid, increment: 2.5).map(\.weightKg) == [5, 5, 10],
                "pirámide en casa con solo 5 y 10")
        let pyrDone = P.next(history: [P.Session(date: t0, sets: [.init(weightKg: 6, reps: 12, style: .piramide),
                                                                     .init(weightKg: 8, reps: 10, style: .piramide),
                                                                     .init(weightKg: 10, reps: 9, style: .piramide)])],
                             rule: rule, grid: gymGrid, increment: 2.5)
        require(pyrDone.kind == .increase && pyrDone.weightKg == 12 && pyrDone.method == .piramide, "pirámide: sube la cima")
        require(SetMethods.dropSet(weightKg: 20, grid: gymGrid, increment: 2.5).map(\.weightKg) == [20, 16, 12],
                "drop set: −20 % redondeado a lo que hay")
        let rp = SetMethods.restPause(weightKg: 10)
        require(rp.count == 4 && rp[0].style == .normal && rp[1].style == .restPause, "rest-pause: activación + 3")
        let rpNext = P.next(history: [P.Session(date: t0, sets: [.init(weightKg: 10, reps: 12),
                                                                    .init(weightKg: 10, reps: 4, style: .restPause),
                                                                    .init(weightKg: 10, reps: 3, style: .restPause)])],
                            rule: rule, grid: gymGrid, increment: 2.5)
        require(rpNext.kind == .increase && rpNext.weightKg == 12 && rpNext.method == .restPause,
                "rest-pause: manda la serie principal")

        // MARK: Récords
        require(abs((ExerciseRecords.e1rm(weightKg: 100, reps: 5) ?? 0) - 117.46) < 0.01, "Lombardi 100×5")
        require(ExerciseRecords.e1rm(weightKg: 100, reps: 15) == nil, "más de 12 reps: sin estimación")
        typealias Pt = ExerciseRecords.Point
        require(ExerciseRecords.records(Pt(weightKg: 10, reps: 10), against: []).isEmpty, "primera vez: sin récords")
        require(ExerciseRecords.records(Pt(weightKg: 10, reps: 11), against: [Pt(weightKg: 10, reps: 10)]) == [.reps, .e1rm, .volume],
                "una rep más con el mismo peso")
        require(ExerciseRecords.records(Pt(weightKg: 12, reps: 5), against: [Pt(weightKg: 10, reps: 10)]) == [.weight, .e1rm] ,
                "más peso, menos reps: peso y 1RM (12×5=60 < 100)")
        require(ExerciseRecords.records(Pt(weightKg: 8, reps: 12), against: [Pt(weightKg: 10, reps: 10)]) == [.reps],
                "nadie hizo 12 con 8 kg o más: récord de reps")
        require(ExerciseRecords.records(Pt(weightKg: 8, reps: 9), against: [Pt(weightKg: 10, reps: 10)]).isEmpty,
                "más ligero y menos reps: nada")
        require(ExerciseRecords.records(Pt(weightKg: 0, reps: 15), against: [Pt(weightKg: 0, reps: 12)]) == [.reps],
                "corporal: récord de reps")

        // MARK: Sustitutos
        func cand(_ name: String, _ shares: [(Muscle, Int)], family: String?, _ eq: Equipment) -> ExerciseSubstitutes.Candidate {
            .init(id: UUID(), name: name, involvement: shares.map { MuscleShare(muscle: $0.0, pct: $0.1) }, family: family, equipment: eq)
        }
        let pec = cand("Contractora", [(.pechoMedio, 70), (.deltoideAnterior, 30)], family: "Aperturas", .maquina)
        let flyDB = cand("Aperturas con mancuernas", [(.pechoMedio, 65), (.deltoideAnterior, 25), (.biceps, 10)], family: "Aperturas", .mancuernas)
        let cable = cand("Cruce de poleas", [(.pechoMedio, 70), (.deltoideAnterior, 30)], family: "Aperturas", .polea)
        let curl = cand("Curl", [(.biceps, 70), (.braquial, 30)], family: "Curl", .mancuernas)
        require(abs(ExerciseSubstitutes.similarity(pec.involvement, cable.involvement) - 1) < 0.0001, "mismo reparto: 1")
        let atGym = ExerciseSubstitutes.rank(for: pec, among: [pec, flyDB, cable, curl], place: gym)
        require(atGym.first?.candidate.name == "Cruce de poleas" && !atGym.contains { $0.candidate.name == "Curl" },
                "gimnasio: polea primero, curl fuera")
        let atHome = ExerciseSubstitutes.rank(for: pec, among: [pec, flyDB, cable, curl], place: home)
        require(atHome.map(\.candidate.name) == ["Aperturas con mancuernas"], "casa: solo lo que hay")

        // MARK: Descarga
        let now = t0.addingTimeInterval(60 * day)
        let falling: [[DeloadAdvisor.Point]] = [
            [.init(date: now.addingTimeInterval(-20 * day), value: 100), .init(date: now.addingTimeInterval(-3 * day), value: 95)],
            [.init(date: now.addingTimeInterval(-20 * day), value: 50), .init(date: now.addingTimeInterval(-3 * day), value: 47)],
            [.init(date: now.addingTimeInterval(-20 * day), value: 40), .init(date: now.addingTimeInterval(-3 * day), value: 41)],
        ]
        let hrvLow = (1...30).map { DeloadAdvisor.Point(date: now.addingTimeInterval(-Double($0) * day), value: $0 <= 6 ? 40 : 55) }
        let adv = DeloadAdvisor.advice(now: now, everyWeeks: nil, lastDeloadStart: nil, firstWorkout: t0,
                                       dismissedWeek: nil, e1rm: falling, hrv: hrvLow)
        require(adv?.reasons.count == 2, "1RM bajando y HRV baja: propone descarga")
        let hrvOK = (1...30).map { DeloadAdvisor.Point(date: now.addingTimeInterval(-Double($0) * day), value: 55) }
        require(DeloadAdvisor.advice(now: now, everyWeeks: nil, lastDeloadStart: nil, firstWorkout: t0,
                                     dismissedWeek: nil, e1rm: falling, hrv: hrvOK) == nil,
                "1RM bajando con HRV normal: no")
        require(DeloadAdvisor.advice(now: now, everyWeeks: 6, lastDeloadStart: nil, firstWorkout: t0,
                                     dismissedWeek: nil, e1rm: [], hrv: [])?.reasons.first?.contains("8 semanas") == true,
                "por calendario: 8 semanas ≥ 6")
        require(DeloadAdvisor.advice(now: now, everyWeeks: 6, lastDeloadStart: nil, firstWorkout: t0,
                                     dismissedWeek: now, e1rm: [], hrv: []) == nil, "descartada esta semana: no vuelve")
        require(DeloadAdvisor.advice(now: now, everyWeeks: 6, lastDeloadStart: now.addingTimeInterval(-10 * day), firstWorkout: t0,
                                     dismissedWeek: nil, e1rm: falling, hrv: hrvLow) == nil, "descarga hace 10 días: no")

        // MARK: Fuerza
        let squat = StrengthStandards.lifts.first { $0.id == "squat" }!
        let g = StrengthStandards.grade(oneRM: 120, bodyweight: 80, lift: squat)
        require(g?.level == .intermedio && g?.nextLevelKg == 60, "sentadilla 120 con 80 kg: intermedio, faltan 60")
        require(StrengthStandards.grade(oneRM: 50, bodyweight: 80, lift: squat)?.level == nil, "por debajo de principiante")
        let bal = StrengthStandards.balance(best1RM: ["press-banca-agarre-cerrado": 100, "press-inclinado-barra": 85,
                                                      "fondos-paralelas": 33, "sentadilla-barra": 100,
                                                      "peso-muerto-convencional": 130], bodyweight: 80)
        require(bal.first { $0.roleID == "incline" }?.status == .weak, "inclinado al 85 % de 91: flojo")
        require(bal.first { $0.roleID == "dips" }?.status == .borderline, "fondos 80+33 = 113 % de 117: casi")
        require(bal.first { $0.roleID == "deadlift" }?.status == .balanced, "peso muerto 130 % de 125: bien")
        require(bal.first { $0.roleID == "frontSquat" }?.status == .noData, "sin sentadilla frontal: sin datos")

        // MARK: Rangos semanales
        let weekStart = t0
        let interval = DateInterval(start: weekStart, duration: 7 * day)
        let curlID = UUID(), benchID = UUID()
        let inputs = (0..<3).map { _ in WeeklyMuscleVolume.SetInput(exerciseID: curlID, exerciseName: "Curl", weightKg: 10, reps: 10,
                                                                    holdSeconds: nil, isWarmup: false, date: weekStart.addingTimeInterval(day)) }
            + (0..<3).map { _ in WeeklyMuscleVolume.SetInput(exerciseID: benchID, exerciseName: "Press", weightKg: 60, reps: 8,
                                                             holdSeconds: nil, isWarmup: false, date: weekStart.addingTimeInterval(day)) }
        let groups = WeeklyMuscleVolume.groupSets(inputs, in: interval) { id, _ in
            id == curlID ? [MuscleShare(muscle: .biceps, pct: 60), MuscleShare(muscle: .braquial, pct: 25), MuscleShare(muscle: .antebrazo, pct: 15)]
                : [MuscleShare(muscle: .pechoMedio, pct: 45), MuscleShare(muscle: .pechoSuperior, pct: 15),
                   MuscleShare(muscle: .triceps, pct: 20), MuscleShare(muscle: .deltoideAnterior, pct: 20)]
        }
        require(groups.first { $0.id == "biceps" }?.sets == 3, "curl: 3 series de bíceps")
        require(abs((groups.first { $0.id == "triceps" }?.sets ?? 0) - 1.2) < 0.001, "press: 0,4 por serie al tríceps")
        require(groups.first { $0.id == "pecho" }?.status == .below, "3 series de pecho: por debajo de 10")

        // MARK: Preferencias antiguas
        let legacy = #"{"barKg":15,"platesKg":[10,5],"restSeconds":120}"#.data(using: .utf8)!
        let prefs = try! JSONDecoder().decode(TrainingPreferences.self, from: legacy)
        require(prefs.places.count == 2 && prefs.places[1].barKg == 15 && prefs.places[1].platesKg == [10, 5],
                "la barra y los discos antiguos pasan al gimnasio")
        require(prefs.activePlace?.name == "Casa" && prefs.restSeconds == 120, "sitio activo por defecto: casa")
        let roundTrip = try! JSONDecoder().decode(TrainingPreferences.self, from: try! JSONEncoder().encode(prefs))
        require(roundTrip == prefs, "ida y vuelta de las preferencias")

        // MARK: Autoajuste por RIR
        func rated(_ i: Int, _ sets: [(Double?, Int, Int?)]) -> ExerciseProgression.Session {
            .init(date: t0.addingTimeInterval(Double(i) * 3 * day),
                  sets: sets.map { .init(weightKg: $0.0, reps: $0.1, rir: $0.2) })
        }
        let fine = LoadGrid.barbell(bar: 20, plates: [20, 10, 5, 2.5, 1.25])
        let twoUp = P.next(history: [rated(0, [(60, 12, 3), (60, 12, 4), (60, 12, 3)])], rule: rule, grid: fine, increment: 2.5)
        require(twoUp.kind == .increase && twoUp.weightKg == 65, "tope con RIR 3+ en todas: dos escalones (60 a 65)")
        let oneUp = P.next(history: [rated(0, [(60, 12, 3), (60, 12, 1), (60, 12, 3)])], rule: rule, grid: fine, increment: 2.5)
        require(oneUp.kind == .increase && oneUp.weightKg == 62.5, "tope con alguna serie dura: un escalón")
        let unrated = P.next(history: [rated(0, [(60, 12, nil), (60, 12, 4), (60, 12, 4)])], rule: rule, grid: fine, increment: 2.5)
        require(unrated.weightKg == 62.5, "sin RIR en todas no hay doble salto")
        let room = P.next(history: [rated(0, [(60, 10, 4), (60, 10, 4), (60, 11, 3)])], rule: rule, grid: fine, increment: 2.5)
        require(room.kind == .increase && room.weightKg == 62.5, "10 + 4 en reserva superan el tope por 2: sube ya")
        let noRoom = P.next(history: [rated(0, [(60, 10, 3), (60, 10, 4), (60, 10, 4)])], rule: rule, grid: fine, increment: 2.5)
        require(noRoom.kind == .hold && noRoom.weightKg == 60, "10 + 3 no basta: mismo peso")
        let roomHome = P.next(history: [rated(0, [(5, 10, 4), (5, 10, 4), (5, 10, 4)])], rule: rule, grid: homeGrid, increment: 2.5)
        require(roomHome.kind == .addHeavySet && roomHome.weightKg == 10 && roomHome.heavySets == 1,
                "reps de sobra con salto grande: serie a serie")
        let tooHeavy = P.next(history: [rated(0, [(60, 5, 0), (60, 4, 0), (60, 4, 0)])], rule: rule, grid: fine, increment: 2.5)
        require(tooHeavy.kind == .deload && tooHeavy.weightKg == 57.5, "5 reps al fallo con mínimo 8: baja ya")
        let closeMiss = P.next(history: [rated(0, [(60, 7, 0), (60, 6, 0), (60, 6, 0)])], rule: rule, grid: fine, increment: 2.5)
        require(closeMiss.kind == .hold && closeMiss.weightKg == 60, "7 al fallo con mínimo 8: repite, no baja")
        let easyHeavy = P.next(history: [rated(0, [(10, 9, 3), (5, 12, 2), (5, 12, 2)])], rule: rule, grid: homeGrid, increment: 2.5)
        require(easyHeavy.kind == .increase && easyHeavy.weightKg == 10, "pesada con RIR 3: dos pesadas más, todas con 10 kg")
        let bodyRoom = P.next(history: [rated(0, [(nil, 10, 4), (nil, 10, 4), (nil, 11, 4)])], rule: rule, grid: nil, increment: 2.5)
        require(bodyRoom.kind == .harder, "sin peso y reps de sobra: variante más difícil")
        require(P.repsAndRIR([.init(reps: 10, rir: 4), .init(reps: 9, rir: 2)]) == "10, 9 con RIR 4+, 2", "texto de reps y RIR")

        // MARK: Escaleras de habilidad
        require(SkillLadder.nextStep(after: "flexiones") == ["flexiones-declinadas", "flexiones-diamante"],
                "tras flexiones: declinadas o diamante")
        require(SkillLadder.nextStep(after: "dominadas-asistidas-banda") == ["dominadas-supinas", "dominadas-neutras"],
                "tras asistidas: supinas o neutras")
        require(SkillLadder.nextStep(after: "dominadas-pronas").isEmpty, "último escalón: nada")
        require(SkillLadder.nextStep(after: "curl-martillo").isEmpty, "fuera de las escaleras: nada")
        require(Set(SkillLadder.allSeeds).count == SkillLadder.allSeeds.count, "cada ejercicio en un solo escalón")
        if let data = FileManager.default.contents(atPath: "TrackApp-IOS/Resources/ExerciseBank.json"),
           let bank = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
            let seeds = Set(bank.compactMap { $0["seedID"] as? String })
            let missing = SkillLadder.allSeeds.filter { !seeds.contains($0) }
            require(missing.isEmpty, "las escaleras usan seeds del banco (faltan: \(missing))")
        } else {
            require(false, "no se pudo leer el banco de ejercicios")
        }

        // MARK: Mancuernas de barra y discos
        var discHome = GymPlace.home()
        discHome.dumbbellHandleKg = 0.5
        discHome.dumbbellDiscKg = 2.5
        discHome.dumbbellDiscCount = 8
        require(discHome.dumbbellWeights == [0.5, 2.5, 3, 5.5, 8, 10.5], "barra de 0,5 y 8 discos de 2,5: de disco en disco, o un disco en cada mano")
        require(LoadGrid.weights(equipment: .mancuernas, exerciseID: nil, isBodyweight: false, at: discHome) == [0.5, 2.5, 3, 5.5, 8, 10.5],
                "la rejilla usa las mancuernas de discos")
        require(discHome.singleHandWeights == [0.5, 2.5, 3, 5.5, 8, 10.5, 13, 15.5, 18, 20, 20.5],
                "a una mano: la mancuerna con 0 a 8 discos (hasta 20,5) o un disco suelto de 20")
        let lastre = LoadGrid.weights(equipment: .pesoCorporal, exerciseID: nil, isBodyweight: true, at: discHome) ?? []
        require(Array(lastre.prefix(6)) == [0.5, 2.5, 3, 5, 5.5, 7.5], "lastre: discos sumados o una mancuerna, no pasos de 0,5 kg")
        discHome.dumbbellDiscCount = 6
        require(discHome.dumbbellWeights == [0.5, 2.5, 3, 5.5, 8], "6 discos: hasta 3 por mancuerna con las dos iguales")
        let discStep = P.next(history: [session(0, [(5.5, 12), (5.5, 12), (5.5, 12)])], rule: rule,
                              grid: [0.5, 5.5, 10.5], increment: 2.5)
        require(discStep.kind == .addHeavySet && discStep.weightKg == 10.5, "tope con 5,5: serie a serie a 10,5")
        let oldPlace = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","name":"Casa","equipment":["mancuernas"],"dumbbellsKg":[5,10],"kettlebellsKg":[],"barKg":5,"platesKg":[],"machines":[]}"#
        let decodedPlace = try! JSONDecoder().decode(GymPlace.self, from: oldPlace.data(using: .utf8)!)
        require(!decodedPlace.hasDiscDumbbells && decodedPlace.dumbbellWeights == [5, 10], "sitio guardado antes: mancuernas fijas")

        // MARK: Marcas de clase
        let amrap = ClassResult(format: .amrap, name: "Cindy", minutes: 20, rounds: 7, reps: 5)
        require(amrap.score == "7 rondas + 5", "AMRAP: rondas + reps")
        require(ClassResult(format: .amrap, rounds: 1).score == "1 ronda", "AMRAP: una ronda sin reps")
        require(amrap.isBetter(than: ClassResult(format: .amrap, rounds: 7, reps: 2)) == true, "7+5 mejor que 7+2")
        require(amrap.isBetter(than: ClassResult(format: .amrap, rounds: 8)) == false, "7+5 peor que 8")
        let fran = ClassResult(format: .forTime, name: "Fran", timeSeconds: 754)
        require(fran.score == "12:34", "por tiempo: mm:ss")
        require(fran.isBetter(than: ClassResult(format: .forTime, timeSeconds: 800)) == true, "menos tiempo, mejor")
        let capped = ClassResult(format: .forTime, reps: 85, capped: true)
        require(capped.score == "Límite + 85 reps", "por tiempo con límite")
        require(fran.isBetter(than: capped) == true && capped.isBetter(than: fran) == false, "acabar gana al límite")
        require(ClassResult(format: .emom, minutes: 10, rounds: 9).score == "9/10 min", "EMOM: minutos completados")
        require(ClassResult(format: .tabata, reps: 87).score == "87 reps", "Tabata: reps totales")
        require(amrap.isBetter(than: fran) == nil, "formatos distintos no se comparan")
        require(amrap.isSameWorkout(as: ClassResult(format: .amrap, name: " cindy ")), "mismo entreno sin mayúsculas")
        require(!amrap.isSameWorkout(as: ClassResult(format: .amrap)), "sin nombre no se empareja")
        require(ClassResult.seconds("12:34") == 754 && ClassResult.seconds("90") == 90 && ClassResult.seconds("1:75") == nil,
                "leer mm:ss")
        require(ClassResult.decode(ClassResult.encode([amrap, fran])) == [amrap, fran], "ida y vuelta en JSON")
        require(ClassResult.encode([]) == nil && ClassResult.decode(nil).isEmpty, "sin marcas: nil")

        // MARK: Rutinas guardadas y recorrido en el reloj
        let ssA = UUID()
        let goblet = SavedRoutine.Item(exerciseID: UUID(), name: "Sentadilla goblet", sets: 3, group: ssA, restSeconds: 90,
                                      plan: .init(weights: [20, 20, 20], repMin: 8, repMax: 12, grid: [10, 15, 20, 22.5],
                                                  lastBest: .init(kg: 17.5, reps: 12)))
        let pull = SavedRoutine.Item(exerciseID: UUID(), name: "Dominadas", sets: 2, group: ssA,
                                     plan: .init(repMin: 6, repMax: 10, usesWeight: false))
        let rdl = SavedRoutine.Item(exerciseID: UUID(), name: "Peso muerto rumano", sets: 2, warmup: true, restSeconds: 60,
                                    plan: .init(weights: [40, 40], repMin: 8, repMax: 12, step: 5))
        let routine = SavedRoutine(name: "Piernas y espalda", items: [goblet, pull, rdl])
        let blocks = routine.blocks
        require(blocks.count == 2 && blocks[0].isSuperset && blocks[0].letter == "A" && blocks[1].letter == "B",
                "superserie A y ejercicio suelto B")
        require(blocks[0].tag(1) == "A2" && blocks[1].tag(0) == "B", "etiquetas A2 y B")
        require(blocks[0].rounds == 3 && blocks[1].rounds == 3 && routine.workSets == 7, "rondas y series de trabajo")
        let ssSteps = RoutineRun.steps(blocks[0], defaultRest: 120)
        typealias Step = RoutineRun.Step
        let expected: [Step] = [.set(item: 0, round: 0), .set(item: 1, round: 0), .rest(seconds: 90),
                                .set(item: 0, round: 1), .set(item: 1, round: 1), .rest(seconds: 90),
                                .set(item: 0, round: 2)]
        require(ssSteps == expected,
                "superserie: A1, A2 y descanso al acabar la ronda; la tercera ronda solo A1")
        let singleSteps = RoutineRun.steps(blocks[1], defaultRest: 120)
        require(singleSteps.count == 5 && singleSteps.last == Step.set(item: 0, round: 2) && singleSteps[1] == Step.rest(seconds: 60),
                "suelto: descanso entre series, sin descanso al final")
        require(RoutineRun.steps(SavedRoutine(name: "x", items: [.init(name: "y", sets: 2)]).blocks[0], defaultRest: 75)[1]
                == Step.rest(seconds: 75), "sin descanso propio: el de Ajustes")
        require(SavedRoutine.Plan(weights: [10, 8], repMin: 8, repMax: 12).weight(forSet: 5) == 8, "peso de una serie de más: el último")
        // Escalera en el reloj: 15 s entre tramos, 150 s entre escaleras, sin descanso al final.
        let ladderItem = SavedRoutine.Item(name: "Pullover", sets: 10, restSeconds: 90,
                                           plan: .init(repMin: 3, repMax: 7, reps: [3, 4, 5, 6, 7, 3, 4, 5, 6, 7],
                                                       rests: [15, 15, 15, 15, 150, 15, 15, 15, 15, 150]))
        let ladderRests = RoutineRun.steps(SavedRoutine(name: "x", items: [ladderItem]).blocks[0], defaultRest: 90)
            .compactMap { if case let .rest(s) = $0 { s } else { nil } }
        require(ladderRests == [15, 15, 15, 15, 150, 15, 15, 15, 15], "escalera: tramos de 15 s y 150 s entre escaleras")
        // Escalera seguida: una serie por escalera, apuntada tramo a tramo.
        require(LadderSplit.split(25, into: [3, 4, 5, 6, 7]) == [3, 4, 5, 6, 7], "escalera seguida entera: cada tramo con sus reps")
        require(LadderSplit.split(20, into: [3, 4, 5, 6, 7]) == [3, 4, 5, 6, 2], "escalera seguida a medias: fallan los últimos tramos")
        require(LadderSplit.split(27, into: [3, 4, 5, 6, 7]) == [3, 4, 5, 6, 9] && LadderSplit.split(5, into: []).isEmpty,
                "reps de más: al último tramo")
        let nonStopItem = SavedRoutine.Item(name: "Crunch inverso", sets: 2, restSeconds: 15,
                                            plan: .init(repMin: 10, repMax: 12, usesWeight: false, reps: [25, 25],
                                                        rests: [150, 150], tramos: [3, 4, 5, 6, 7]))
        let nonStopSteps = RoutineRun.steps(SavedRoutine(name: "x", items: [nonStopItem]).blocks[0], defaultRest: 90)
        require(nonStopSteps == [.set(item: 0, round: 0), .rest(seconds: 150), .set(item: 0, round: 1)],
                "escalera seguida: un toque por escalera y 2:30 entre ellas")
        let nonStopRun = RunModel(routine: SavedRoutine(name: "Abdomen", items: [nonStopItem]), defaultRest: 90)
        require(nonStopRun.reps == 25, "escalera seguida: parte de las 25 reps")
        nonStopRun.completeSet()
        require(nonStopRun.results.map(\.reps) == [3, 4, 5, 6, 7] && nonStopRun.results.allSatisfy { $0.ladder == true }
                && nonStopRun.results.dropLast().allSatisfy { $0.restSeconds == 0 } && nonStopRun.pendingRIR == [4],
                "escalera seguida: cinco tramos sin descanso y un solo RIR")
        nonStopRun.endRest()
        nonStopRun.reps = 20
        nonStopRun.completeSet()
        require(nonStopRun.results.suffix(5).map(\.reps) == [3, 4, 5, 6, 2] && nonStopRun.phase == .finished,
                "escalera seguida a medias: se apunta lo que salió")

        let warmItem = SavedRoutine.Item(name: "Pullover ligero", sets: 1, warmupOnly: true)
        require(warmItem.isWarmup(round: 0) && warmItem.totalSets == 1, "calentamiento guiado: todas sus series son de calentamiento")
        let wire = WatchMessage.encode([routine])
        require(WatchMessage.decode([SavedRoutine].self, from: wire) == [routine], "rutinas: ida y vuelta en JSON")
        require(WatchMessage.decode([SavedRoutine].self, from: wire)?.first?.oneOff == nil, "rutinas guardadas antes: no son de un día")
        var today = routine
        today.oneOff = true
        require(WatchMessage.decode(SavedRoutine.self, from: WatchMessage.encode(today))?.oneOff == true, "sesión del día: ida y vuelta")

        let run = RunModel(routine: routine, defaultRest: 120)
        require(run.current?.item.name == "Sentadilla goblet" && run.weight == 20 && run.reps == 12,
                "A1 empieza con el peso de hoy y el tope de reps")
        require(run.repsDelta == nil && run.weightDelta == nil, "primera serie de hoy: sin +/−")
        run.reps = 11
        run.weightIndex = 3   // 22,5 kg en la rejilla
        run.completeSet()
        require(run.current?.item.name == "Dominadas" && run.weight == nil, "A2 sin descanso y sin peso")
        run.completeSet()
        guard case let .rest(_, total) = run.phase else { fputs("FAIL: descanso tras la ronda\n", stderr); exit(1) }
        require(total == 90 && run.nextSet?.tag == "A1", "descanso de 90 s y luego A1")
        run.addRest(30)
        if case let .rest(_, t) = run.phase { require(t == 120, "+30 s de descanso") }
        run.endRest()
        require(run.weight == 22.5 && run.reps == 11, "ronda 2: se queda el peso y las reps que cambiaste")
        require(run.repsDelta == 0 && run.weightDelta == 0, "ronda 2: igual que la serie anterior")
        run.reps = 9
        run.weightIndex = 2
        require(run.repsDelta == -2 && run.weightDelta == -2.5, "ronda 2: −2 reps y −2,5 kg frente a la anterior")
        run.reps = 11
        run.weightIndex = 3
        run.setRIR(0, 2)
        require(run.results[0].rir == 2 && run.pendingRIR == [1], "RIR apuntado sale de pendientes")
        run.completeSet(); run.completeSet(); run.endRest(); run.completeSet()
        require(run.phase == .blockDone && run.remaining == [1], "fin de la superserie: queda B")
        require(run.results.count == 5 && run.results.allSatisfy { $0.group == ssA } && run.results[1].restSeconds != nil,
                "series de la superserie con su grupo y el descanso real")
        run.start(block: 1)
        require(run.current?.round == 0 && run.results.count == 5 && run.weight == 20, "calentamiento de B a la mitad del peso")
        run.completeSet()
        require(run.results.last?.isWarmup == true && !run.pendingRIR.contains(5), "el calentamiento no pide RIR")
        run.finishEarly()
        require(run.phase == .finished && run.canResume, "terminar antes se puede deshacer")
        run.resume()
        require(run.phase != .finished, "seguir entrenando vuelve a donde estaba")
        run.skipBlock()
        require(run.phase == .finished && run.workSetsDone == 5, "saltar el último bloque termina")
        let res = run.result(start: t0, end: t0.addingTimeInterval(44 * 60), healthKitID: nil, kcal: 210, avgHR: 120, maxHR: 160)
        require(res.durationMin == 44 && res.sets.count == 6 && res.routineID == routine.id, "resultado de la sesión")
        require(WatchMessage.decode(WatchSessionResult.self, from: WatchMessage.encode(res)) == res, "sesión: ida y vuelta en JSON")
        let byEx = res.byExercise
        require(byEx.map(\.name) == ["Sentadilla goblet", "Dominadas", "Peso muerto rumano"]
                && byEx.map(\.sets.count) == [3, 2, 1], "series del reloj agrupadas por ejercicio, en orden")
        require(byEx[0].group == ssA && byEx[1].group == ssA && byEx[2].group == nil, "la superserie conserva su grupo")
        require(byEx[0].sets.map(\.reps) == [11, 11, 11] && byEx[1].sets[0].restSeconds != nil,
                "reps y descanso real de cada serie")
        require(res.groupRest == [ssA: 90], "descanso de la superserie")
        var twice = res
        twice.sets.append(.init(exerciseID: goblet.exerciseID, name: goblet.name, reps: 5))
        require(twice.byExercise.count == 4, "el mismo ejercicio fuera de la superserie va aparte")

        // MARK: Pesos por % del RM (mismos números que WodBuster)
        func near(_ a: Double?, _ b: Double) -> Bool { a.map { abs($0 - b) < 0.01 } ?? false }
        require(near(RepMax.oneRM(weightKg: 80, reps: 5), 93.97) && near(RepMax.oneRM(weightKg: 70, reps: 8), 86.18)
                && near(RepMax.oneRM(weightKg: 45, reps: 40), 65.08), "1RM como WodBuster (80×5, 70×8, 45×40)")
        require(near(RepMax.weight(reps: 3, oneRM: 90), 80.64) && near(RepMax.weight(reps: 20, oneRM: 90), 66.70),
                "3RM y 20RM desde 90 kg")
        require(RepMax.nearest(76.5, grid: [70, 72.5, 75, 77.5, 80]) == 77.5 && RepMax.nearest(76.4, grid: nil) == 76.5,
                "peso montable más cercano")
        require(RepMax.percent(of: 76.5, oneRM: 90) == 85, "76,5 de 90 = 85 %")
        require(RepMax.percents == [100, 95, 90, 85, 80, 75, 70, 65, 60, 55, 50, 45, 40], "Tabla del 100 al 40 % de 5 en 5")
        let rmNow = t0.addingTimeInterval(100 * day)
        func s(_ d: Double, _ sets: [(Double, Int)], test: Bool = false) -> P.Session {
            .init(date: t0.addingTimeInterval(d * day), sets: sets.map { .init(weightKg: $0.0, reps: $0.1) }, isTest: test)
        }
        let rmHist = [s(50, [(80, 5)], test: true), s(90, [(90, 1)]), s(95, [(60, 10)])]
        require(ExerciseRecords.referenceRM(rmHist, now: rmNow)?.fromTest == true
                && near(ExerciseRecords.referenceRM(rmHist, now: rmNow)?.kg, 93.97), "con toma de marcas: la última toma")
        let rmFree = [s(10, [(100, 1)]), s(80, [(90, 1)]), s(95, [(60, 10)])]
        require(near(ExerciseRecords.referenceRM(rmFree, now: rmNow)?.kg, 90), "sin toma: el mejor de 8 semanas, no el día suave")
        require(ExerciseRecords.referenceRM([s(10, [(100, 1)])], now: rmNow) == nil, "nada reciente: sin RM")
        require(near(ExerciseRecords.tableRM([s(10, [(100, 1)]), s(20, [(90, 1)])], now: rmNow)?.kg, 90),
                "ficha sin nada reciente: el último resultado")
        let rows = ExerciseRecords.rmHistory([s(10, [(100, 1)]), s(20, [(0, 10)]), s(30, [(60, 10), (70, 8)], test: true)])
        require(rows.count == 2 && rows[0].reps == 8 && rows[0].isTest && near(rows[0].oneRM, 86.18) && rows[0].session == 2
                && rows[1].weightKg == 100, "historial de RM: mejor serie de cada sesión, la más reciente primero, sin las de sin peso")

        // MARK: Rutina a medias guardada en disco
        let suite = "routine-backup-test"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var half = RoutineBackup(logs: ["Press": [SetLog(reps: 12, weightKg: 5.5, rir: 2), SetLog(reps: 10, weightKg: 5.5)],
                                        "Plancha": [SetLog(seconds: 30)], "Curl": []],
                                 pickedWeight: ["Press": 5.5], weightedOn: ["Plancha"],
                                 startedAt: t0, lastSetAt: t0.addingTimeInterval(1200))
        half.save("hombros", to: defaults)
        let back = RoutineBackup.load("hombros", exercises: ["Press", "Plancha", "Curl"], from: defaults)
        require(back?.logs["Press"] == half.logs["Press"] && back?.logs["Plancha"] == half.logs["Plancha"]
                && back?.startedAt == t0 && back?.weightedOn == ["Plancha"], "la rutina a medias vuelve igual")
        require(RoutineBackup.load("core", exercises: ["Press"], from: defaults) == nil, "cada rutina tiene su copia")
        require(RoutineBackup.load("hombros", exercises: ["Press"], from: defaults)?.logs.keys.sorted() == ["Press"],
                "un ejercicio que ya no está en la rutina no vuelve")
        require(RoutineBackup.load("hombros", exercises: ["Otro"], from: defaults) == nil, "sin ejercicios conocidos, nada a medias")
        half.logs = [:]
        half.save("hombros", to: defaults)
        require(defaults.data(forKey: "routine.inProgress.hombros") == nil, "al reiniciar o guardar se borra la copia")
        require(RoutineBackup.minutes(start: t0, lastSet: t0.addingTimeInterval(1200), now: t0.addingTimeInterval(1260)) == 21
                && RoutineBackup.minutes(start: t0, lastSet: t0.addingTimeInterval(1200), now: t0.addingTimeInterval(86_400)) == 20,
                "recuperada al día siguiente: dura hasta la última serie")


        // MARK: Rutina guiada editable
        var gPull = GuidedRoutine.Item(bankName: "Pullover con mancuerna", name: "Pullover", method: .ladder, rounds: 2)
        require(gPull.sets == 10 && gPull.rest(warmup: false) == 15 && gPull.dose == "2 escaleras: 3-4-5-6-7 reps",
                "escalera: 5 tramos por escalera, 15 s entre tramos")
        require(gPull.seconds(warmup: false) == 480, "2 escaleras: unos 8 minutos con el cambio")
        gPull.perSide = true
        gPull.sideName = "brazo"
        require(gPull.dose == "2 escaleras: 3-4-5-6-7 por brazo" && gPull.seconds(warmup: false) == 630,
                "por lado: el doble de trabajo, mismos descansos")
        var gNonStop = GuidedRoutine.Item(bankName: "Crunch inverso", name: "Crunch inverso", method: .ladder, rounds: 2)
        gNonStop.ladderNoRest = true
        require(gNonStop.isNonStopLadder && gNonStop.sets == 10 && gNonStop.dose == "2 escaleras seguidas: 3-4-5-6-7 reps"
                && gNonStop.seconds(warmup: false) == 360, "escalera seguida: sin los 15 s entre tramos")
        require(WatchMessage.decode(GuidedRoutine.Item.self, from: Data(#"{"id":"\#(UUID().uuidString)","bankName":"X","name":"X","method":"ladder","rounds":2,"low":10,"high":12,"perSide":false,"sideName":"lado","load":"none","startWeighted":false}"#.utf8))?.ladderNoRest == nil,
                "rutinas guardadas antes: escalera con descanso")
        let gCarry = GuidedRoutine.Item(bankName: "Suitcase gCarry", name: "Suitcase gCarry", method: .time, rounds: 2,
                                       low: 30, high: 40, perSide: true)
        require(gCarry.dose == "2 × 30-40 s por lado" && gCarry.sets == 2 && gCarry.rest(warmup: false) == 30,
                "tiempo: segundos por lado y 30 s de descanso")
        let gLight = GuidedRoutine.Item(bankName: "X", name: "X", rounds: 1, low: 12, high: 12)
        require(gLight.dose == "1 × 12" && gLight.rest(warmup: true) == 0, "calentamiento: sin descanso")
        let gBack = GuidedRoutine(name: "Espalda", warmup: [gLight], items: [gPull])
        require(gBack.minutes == 13 && gBack.hasLadder && gBack.subtitle == "13 min · 1 ejercicio · Pullover",
                "minutos de la rutina con el calentamiento")

        // MARK: Versión del reloj
        require(!WatchMessage.watchIsOutdated(expected: "86511390", reported: "86511390"), "misma huella: al día")
        require(WatchMessage.watchIsOutdated(expected: "86511390", reported: "12345"), "otra huella: desactualizado")
        require(WatchMessage.watchIsOutdated(expected: "86511390", reported: "1"), "reloj sin huella: de antes, avisa")
        require(!WatchMessage.watchIsOutdated(expected: "1", reported: "12345"), "iPhone desde Xcode: no se sabe")
        require(!WatchMessage.watchIsOutdated(expected: "86511390", reported: nil), "el reloj aún no ha dicho nada")

        print("OK: \(checks) comprobaciones del motor de entreno")
    }
}
