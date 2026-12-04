import Foundation

@main
struct ExerciseTaxonomyRegression {
    static func main() {
        var checks = 0
        func require(_ condition: @autoclosure () -> Bool, _ message: String) {
            guard condition() else {
                fputs("FAIL: \(message)\n", stderr)
                exit(1)
            }
            checks += 1
        }

        // Tempo: notaciones aceptadas.
        let classic = Tempo(notation: "3-1-1-0")
        require(classic == Tempo(eccentric: 3, pauseBottom: 1, concentric: 1, pauseTop: 0), "3-1-1-0 se parsea")
        require(Tempo(notation: "3110") == classic, "3110 compacto equivale a 3-1-1-0")
        require(Tempo(notation: "3/1/1/0") == classic, "separador / aceptado")
        require(Tempo(notation: "4-0-x-1")?.concentric == 0, "X en la subida = explosiva")
        require(Tempo(notation: "X-1-1-0") == nil, "X solo es válida en la subida")
        require(Tempo(notation: "3-1-1") == nil, "3 valores se rechazan")
        require(Tempo(notation: "") == nil, "vacío se rechaza")
        require(Tempo(notation: "99-0-1-0") == nil, "valores absurdos se rechazan")

        // Tempo: formato y tiempo bajo tensión.
        require(Tempo(notation: "3-1-X-0")?.notation == "3-1-X-0", "ida y vuelta de la notación")
        require(classic?.secondsPerRep == 5, "3-1-1-0 son 5 s por repetición")
        require(Tempo(notation: "3-0-X-0")?.secondsPerRep == 4, "subida explosiva cuenta 1 s")
        require(classic?.timeUnderTension(reps: 8) == 40, "8 reps a 3-1-1-0 = 40 s")

        // Tempo: guion automático al escribir.
        require(Tempo.typing("3") == "3", "un dígito sin guion")
        require(Tempo.typing("31") == "3-1", "guion automático")
        require(Tempo.typing("3110") == "3-1-1-0", "cuatro dígitos completos")
        require(Tempo.typing("3-1-") == "3-1", "borrar deja sin guion colgando")
        require(Tempo.typing("311099") == "3-1-1-0", "máximo cuatro fases")
        require(Tempo.typing("31x0") == "3-1-X-0", "X solo en la subida")
        require(Tempo.typing("x310") == "3-1-0", "X fuera de la subida se ignora")
        require(Tempo(notation: Tempo.typing("3100"))?.editingText == "3-1-0-0", "ida y vuelta editable")

        // Descanso escrito a mano.
        require(RestInput.typing("1") == "0:01", "un dígito = segundos")
        require(RestInput.typing("130") == "1:30", "130 = 1:30")
        require(RestInput.typing("0:45") == "0:45", "reformatear no cambia")
        require(RestInput.typing("200") == "2:00", "200 = 2:00")
        require(RestInput.typing("") == "", "vacío")
        require(RestInput.seconds("1:30") == 90, "1:30 = 90 s")
        require(RestInput.seconds("0:90") == 90, "0:90 = 90 s")
        require(RestInput.seconds("0:00") == nil, "cero = sin dato")
        require(RestInput.text(75) == "1:15", "75 s = 1:15")

        // Implicación: normalización a 100.
        let raw = [MuscleShare(muscle: .triceps, pct: 20), MuscleShare(muscle: .pechoMedio, pct: 50),
                   MuscleShare(muscle: .deltoideAnterior, pct: 20), MuscleShare(muscle: .pechoMedio, pct: 10),
                   MuscleShare(muscle: .biceps, pct: 0)]
        let norm = raw.normalized()
        require(norm.reduce(0) { $0 + $1.pct } == 100, "suma 100 tras normalizar")
        require(norm.first?.muscle == .pechoMedio && norm.first?.pct == 60, "duplicados se suman y ordenan")
        require(!norm.contains { $0.muscle == .biceps }, "ceros se descartan")
        let thirds = [MuscleShare(muscle: .cuadriceps, pct: 1), MuscleShare(muscle: .gluteoMayor, pct: 1),
                      MuscleShare(muscle: .aductores, pct: 1)].normalized()
        require(thirds.reduce(0) { $0 + $1.pct } == 100, "redondeo de tercios suma 100")
        require([MuscleShare]().normalized().isEmpty, "vacío sigue vacío")

        // Principales vs secundarios.
        require(norm.primary == [.pechoMedio], "solo ≥25 % es principal")
        require(Set(norm.secondary) == [.triceps, .deltoideAnterior], "resto son secundarios")
        let flat = [MuscleShare(muscle: .isquios, pct: 20), MuscleShare(muscle: .gluteoMayor, pct: 20),
                    MuscleShare(muscle: .erectores, pct: 20), MuscleShare(muscle: .cuadriceps, pct: 20),
                    MuscleShare(muscle: .antebrazo, pct: 20)].normalized()
        require(flat.primary.count == 1, "sin nadie ≥25 % el mayor es principal")

        // Tokens sueltos de la IA.
        require(Muscle.fromLoose("pechoSuperior") == .pechoSuperior, "token exacto")
        require(Muscle.fromLoose("hombros") == .deltoideAnterior, "grupo antiguo mapea a fino")
        require(Muscle.fromLoose("DORSAL") == .dorsal, "mayúsculas toleradas")
        require(Muscle.fromLoose("pantorrilla") == nil, "token desconocido se descarta")

        // Cada grupo tiene al menos un músculo; cada músculo un lado del mapa.
        require(MuscleGroup.allCases.allSatisfy { !$0.muscles.isEmpty }, "ningún grupo vacío")
        require(Muscle.deltoidePosterior.side == .back && Muscle.deltoideAnterior.side == .front, "deltoides por vista")

        // Banco precargado: válido y con cobertura mínima de cada grupo.
        let bankURL = URL(filePath: CommandLine.arguments.count > 1
                          ? CommandLine.arguments[1] : "TrackApp-IOS/Resources/ExerciseBank.json")
        guard let data = try? Data(contentsOf: bankURL), let bank = try? SeedExercise.decode(data) else {
            fputs("FAIL: no se pudo leer \(bankURL.path)\n", stderr)
            exit(1)
        }
        let problems = SeedExercise.problems(in: bank)
        for p in problems { fputs("  \(p)\n", stderr) }
        require(problems.isEmpty, "banco precargado sin problemas (\(problems.count))")
        require(bank.count >= 120, "banco con al menos 120 ejercicios (\(bank.count))")
        let covered = Set(bank.flatMap { $0.involvement.filter(\.isPrimary).map(\.muscle) })
        let uncovered = Muscle.allCases.filter { !covered.contains($0) && $0 != .cuello }
        require(uncovered.isEmpty, "cada músculo es principal en algún ejercicio (faltan: \(uncovered.map(\.rawValue)))")

        // Búsqueda: distancia de edición.
        require(ExerciseSearch.distance("pecho", "pexho") == 1, "sustitución = 1")
        require(ExerciseSearch.distance("jalon", "jaoln") == 1, "trasposición = 1")
        require(ExerciseSearch.distance("", "abc") == 3, "vacío = longitud")

        // Búsqueda sobre el banco real: la primera coincidencia es la esperada.
        let entries = bank.map { ExerciseSearch.Entry(id: $0.seedID, name: $0.name, aliases: $0.aliases) }
        func top(_ q: String, _ n: Int = 1) -> [String] {
            Array(ExerciseSearch.rank(q, in: entries).prefix(n).map(\.id))
        }
        let expectations: [(String, String)] = [
            ("lat pulldown", "jalon-pecho"),
            ("jalon pexho", "jalon-pecho"),
            ("Jalón al pecho", "jalon-pecho"),
            ("press banca", "press-banca-barra"),
            ("sentadiya bulgara", "sentadilla-bulgara"),
            ("fondos anillas", "fondos-anillas"),
            ("hip trust", "hip-thrust-barra"),
            ("curl martiyo", "curl-martillo"),
            ("rueda", "rueda-abdominal"),
            ("push up", "flexiones"),
            ("pushup", "flexiones"),
            ("OHP", "press-militar-barra"),
            ("remo con mancuerna", "remo-mancuerna-una-mano"),
            ("face pul", "face-pull"),
            ("peso muerto", "peso-muerto-convencional"),
            ("chin ups", "dominadas-supinas"),
            ("squat", "sentadilla-barra"),
            ("lunges", "zancadas-mancuernas"),
            ("gemelos", "gemelos-de-pie"),
            ("shoulder press", "press-hombro-mancuernas"),
            ("biceps curl", "curl-barra"),
        ]
        for (q, expected) in expectations {
            let got = top(q, 1)
            require(got == [expected], "«\(q)» debe dar \(expected) primero (dio \(got))")
        }
        require(Set(top("dominadas", 3)).isSubset(of: ["dominadas-pronas", "dominadas-supinas", "dominadas-neutras",
                                                       "dominadas-asistidas-maquina", "dominadas-asistidas-banda"]),
                "«dominadas» devuelve primero la familia de dominadas (\(top("dominadas", 3)))")
        // Los cinco tipos de dominada salen con cualquiera de sus nombres.
        let pullUps: Set = ["dominadas-pronas", "dominadas-supinas", "dominadas-neutras",
                            "dominadas-asistidas-maquina", "dominadas-asistidas-banda"]
        for q in ["dominada", "dominadas", "pull up", "pull ups", "pull-ups", "pullups", "Pull-Up"] {
            let found = ExerciseSearch.rank(q, in: entries).map(\.id)
            require(found.first == "dominadas-pronas", "«\(q)» da primero las pronas (\(found.prefix(3)))")
            require(pullUps.isSubset(of: found), "«\(q)» encuentra las cinco dominadas (faltan \(pullUps.subtracting(found)))")
        }
        // Todo el banco se encuentra por su nombre y por cada alias.
        for e in bank {
            for term in [e.name] + e.aliases {
                require(top(term, 3).contains(e.seedID), "«\(term)» encuentra \(e.seedID) (dio \(top(term, 3)))")
            }
        }
        require(Set(top("peso muerto rumano", 2)) == ["peso-muerto-rumano-barra", "peso-muerto-rumano-mancuernas"],
                "rumano: las 2 variantes arriba")
        require(Set(top("elevaciones laterales", 2)) == ["elevaciones-laterales-mancuernas", "elevaciones-laterales-polea"],
                "laterales: las 2 variantes arriba")
        require(top("xyzqwk").isEmpty, "consulta sin sentido no devuelve nada")
        require(top("   ").isEmpty, "consulta vacía no devuelve nada")
        let strong = ExerciseSearch.rank("lat pulldown", in: entries).first?.score ?? 0
        require(strong >= ExerciseSearch.Score.strong, "alias exacto es coincidencia fuerte")
        require(top("sissy squat") == ["sentadilla-sissy"], "«sissy squat» da la sentadilla sissy")
        require(top("v sit up") == ["v-up"], "«v sit up» da el V-up")

        // Volumen semanal por músculo.
        let cal = Calendar.isoWeek
        let friday = cal.date(from: DateComponents(year: 2026, month: 9, day: 25, hour: 18))!
        let week = WeeklyMuscleVolume.week(containing: friday, calendar: cal)
        require(cal.component(.weekday, from: week.start) == 2, "la semana empieza en lunes")
        require(week.duration == 7 * 86_400, "la semana dura 7 días")
        let prev = WeeklyMuscleVolume.week(containing: friday, offset: -1, calendar: cal)
        require(prev.end == week.start, "la semana anterior acaba donde empieza esta")
        let curlID = UUID(), pullupID = UUID(), unknownID = UUID()
        let shares: [UUID: [MuscleShare]] = [
            curlID: [MuscleShare(muscle: .biceps, pct: 60), MuscleShare(muscle: .braquial, pct: 40)],
            pullupID: [MuscleShare(muscle: .dorsal, pct: 70), MuscleShare(muscle: .biceps, pct: 30)],
        ]
        func set(_ id: UUID, _ kg: Double?, _ reps: Int, warm: Bool = false, day: Int = 25) -> WeeklyMuscleVolume.SetInput {
            .init(exerciseID: id, exerciseName: id == unknownID ? "Raro" : "x", weightKg: kg, reps: reps,
                  holdSeconds: nil, isWarmup: warm,
                  date: cal.date(from: DateComponents(year: 2026, month: 9, day: day, hour: 10))!)
        }
        let vol = WeeklyMuscleVolume.summarize([
            set(curlID, 10, 10), set(curlID, 10, 10),   // 200 kg de curl
            set(curlID, 5, 10, warm: true),               // calentamiento: no cuenta
            set(pullupID, nil, 8),                        // corporal: series sí, kg no
            set(curlID, 10, 10, day: 20),                 // domingo anterior: fuera
            set(unknownID, 20, 5),                        // sin músculos
        ], in: week) { id, _ in shares[id] ?? [] }
        let biceps = vol.rows.first { $0.muscle == .biceps }
        require(vol.workSets == 4, "4 series de trabajo en la semana (\(vol.workSets))")
        require(biceps?.tonnageKg == 120, "bíceps = 200 kg × 60 % (\(biceps?.tonnageKg ?? -1))")
        require(abs((biceps?.effectiveSets ?? 0) - 1.5) < 1e-9, "bíceps = 2 × 0,6 + 1 × 0,3 series")
        require(vol.rows.first?.muscle == .biceps, "ordenado por kg")
        require(vol.rows.first { $0.muscle == .dorsal }?.tonnageKg == 0, "dominada corporal sin kg")
        require(vol.unmappedExercises == ["Raro"], "ejercicio sin músculos se avisa")
        require(vol.totalTonnageKg == 200, "total solo con ejercicios mapeados")
        require(vol.untrained.contains(.cuadriceps) && !vol.untrained.contains(.biceps), "músculos sin trabajar")

        // Preferencias de entrenamiento.
        let plates = PlateCalculator.perSide(totalKg: 60, barKg: 20, plates: [25, 20, 15, 10, 5, 2.5, 1.25])
        require(plates?.plates == [20], "60 kg con barra de 20 = 20 por lado (\(plates?.plates ?? []))")
        let odd = PlateCalculator.perSide(totalKg: 77.5, barKg: 20, plates: [25, 20, 10, 5, 2.5, 1.25])
        require(odd?.plates == [25, 2.5, 1.25] && odd?.remainderKg == 0, "77,5 kg = 25 + 2,5 + 1,25 por lado")
        let short = PlateCalculator.perSide(totalKg: 23, barKg: 20, plates: [2.5])
        require(short?.plates == [] && short?.remainderKg == 3, "23 kg sin discos de 1,5: faltan 3 kg")
        require(PlateCalculator.perSide(totalKg: 20, barKg: 20, plates: [5]) == nil, "solo barra = sin discos")
        var prefs = TrainingPreferences()
        let bench = [MuscleShare(muscle: .pechoMedio, pct: 60), MuscleShare(muscle: .triceps, pct: 25),
                     MuscleShare(muscle: .deltoideAnterior, pct: 15)]
        require(prefs.warning(for: bench) == nil, "sin lesiones no hay aviso")
        prefs.injuries = [.hombro]
        require(prefs.warning(for: bench) == nil, "deltoides al 15 % no avisa")
        prefs.injuries = [.codo]
        require(prefs.warning(for: bench)?.contains("codo") == true, "tríceps al 25 % avisa por codo")
        prefs.injuries = []
        prefs.excludedMuscles = [.pechoMedio]
        require(prefs.warning(for: bench)?.contains("pecho") == true, "músculo excluido avisa")
        let partial = try! JSONDecoder().decode(TrainingPreferences.self, from: Data(#"{"weeklySessions":6,"routine":"nuevo"}"#.utf8))
        require(partial.weeklySessions == 6 && partial.routine == .recovery && partial.setsPerExercise == 3,
                "JSON parcial o con valores desconocidos conserva lo demás")
        let roundTrip = try! JSONDecoder().decode(TrainingPreferences.self, from: JSONEncoder().encode(prefs))
        require(roundTrip == prefs, "ida y vuelta JSON")
        let weak = ExerciseSearch.rank("press", in: entries).first?.score ?? 0
        require(weak < ExerciseSearch.Score.exact, "«press» no es coincidencia exacta de nada")

        print("ExerciseTaxonomyRegression: \(checks) comprobaciones superadas")
    }
}
