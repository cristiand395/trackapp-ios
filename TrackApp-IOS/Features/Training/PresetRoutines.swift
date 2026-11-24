//
//  PresetRoutines.swift
//  TrackApp-IOS
//
//  Rutinas predefinidas de solo lectura (calentamiento, bloques y reglas).
//  Viven en código, no en SwiftData: no hay nada que migrar. Lo que se guarda
//  es la sesión hecha (Workout + series), ver `RoutineSession`.
//  Para añadir otra, crea un `PresetRoutine` y súmalo a `all`.
//

import Foundation

struct PresetRoutine: Identifiable {
    let id: String
    let name: String
    let summary: String
    let minutes: Int
    let frequency: String
    let equipment: String
    let blocks: [Block]
    let rules: [String]

    struct Block: Identifiable {
        var id: String { title }
        let title: String
        var note: String? = nil
        /// Las series del calentamiento se guardan como calentamiento (no cuentan volumen).
        var isWarmup = false
        let exercises: [Exercise]
    }

    /// Qué se apunta en cada serie.
    enum Target {
        case reps(ClosedRange<Int>)
        /// Aguante cronometrado: la app cuenta el tiempo.
        case seconds(ClosedRange<Int>)
    }

    /// Ejercicio del banco donde se guardan las series. Si no existe se crea con estos músculos.
    struct BankRef {
        let name: String
        var muscles: [MuscleShare] = []
        var equipment: Equipment = .pesoCorporal
    }

    struct Exercise: Identifiable {
        var id: String { name }
        let name: String
        let dose: String
        let target: Target
        /// Series que se marcan como hechas una a una.
        var sets = 1
        /// Cuenta atrás tras cada serie; 0 = sin descanso.
        var restSeconds = 0
        /// Se hace a un lado y luego al otro (con 5 s para cambiar si es cronometrado).
        var perSide = false
        /// Opción por si molesta la espalda: no se anuncia como "siguiente".
        var isAlternative = false
        let cues: [String]
        let why: String
        var swap: String? = nil
        let figure: ExerciseFigure
        let bank: BankRef
    }

    static let all: [PresetRoutine] = [coreHome]

    var exercises: [Exercise] { blocks.flatMap(\.exercises) }

    func exercise(_ id: String) -> Exercise? { exercises.first { $0.id == id } }

    func isWarmup(_ id: String) -> Bool {
        blocks.contains { $0.isWarmup && $0.exercises.contains { $0.id == id } }
    }

    /// Siguiente ejercicio principal (sin alternativas) después de `id`.
    func next(after id: String) -> Exercise? {
        let all = exercises
        guard let i = all.firstIndex(where: { $0.id == id }) else { return nil }
        return all[(i + 1)...].first { !$0.isAlternative }
    }
}

private func m(_ pairs: (Muscle, Int)...) -> [MuscleShare] {
    pairs.map { MuscleShare(muscle: $0.0, pct: $0.1) }
}

extension PresetRoutine {
    static let coreHome = PresetRoutine(
        id: "core-casa-20",
        name: "Core en casa",
        summary: "Abdominales, oblicuos y lumbar fuertes sin castigar la espalda.",
        minutes: 20,
        frequency: "2 por semana",
        equipment: "Rueda abdominal, mancuerna o disco, suelo",
        blocks: [
            Block(title: "Calentamiento", note: "2 minutos. Solo movilizar, sin forzar.", isWarmup: true, exercises: [
                Exercise(name: "Cat-camel", dose: "6-8 repeticiones lentas", target: .reps(6...8),
                         cues: ["A cuatro patas, manos bajo hombros y rodillas bajo caderas.",
                                "Redondea la espalda y luego arquéala suave.",
                                "Movimiento corto: lubrica, no estira."],
                         why: "Reduce la rigidez de la columna antes de cargarla.",
                         figure: .catCamel,
                         bank: BankRef(name: "Cat-camel", muscles: m((.erectores, 60), (.rectoAbdominal, 40)))),
                Exercise(name: "Bird dog", dose: "5 por lado", target: .reps(5...5), perSide: true,
                         cues: ["Estira un brazo y la pierna contraria a la vez.",
                                "La cadera no gira: imagina un vaso de agua en la zona lumbar."],
                         why: "Activa glúteo y extensores sin carga.",
                         figure: .birdDog,
                         bank: BankRef(name: "Bird dog", muscles: m((.erectores, 45), (.gluteoMayor, 35), (.oblicuos, 20)))),
            ]),
            Block(title: "A · Antiextensión", note: "Unos 5 minutos. Haz uno de los tres.", exercises: [
                Exercise(name: "Rueda abdominal desde rodillas", dose: "3 × 6-12", target: .reps(6...12),
                         sets: 3, restSeconds: 60,
                         cues: ["Pelvis metida y glúteos apretados todo el recorrido.",
                                "Rueda solo hasta donde la zona lumbar no se arquee.",
                                "Vuelve tirando con el abdomen, no con la cadera."],
                         why: "De los ejercicios con más activación de recto abdominal y oblicuos.",
                         swap: "Si la lumbar molesta: plancha RKC o dead bug.",
                         figure: .abWheel,
                         bank: BankRef(name: "Rueda abdominal")),
                Exercise(name: "Plancha RKC (alternativa)", dose: "3 × 10-20 s", target: .seconds(10...20),
                         sets: 3, restSeconds: 60, isAlternative: true,
                         cues: ["Antebrazos en el suelo, codos bajo hombros.",
                                "Aprieta glúteos, abdomen y cuádriceps al máximo.",
                                "Tira de los codos hacia los pies sin moverlos."],
                         why: "Activa mucho más que la plancha normal.",
                         figure: .rkcPlank,
                         bank: BankRef(name: "Plancha")),
                Exercise(name: "Dead bug (alternativa)", dose: "3 × 6 por lado", target: .reps(6...6),
                         sets: 3, restSeconds: 45, perSide: true, isAlternative: true,
                         cues: ["Boca arriba, brazos al techo y rodillas a 90°.",
                                "Baja brazo y pierna contraria sin despegar la lumbar del suelo.",
                                "Cuando sea fácil, sujeta la mancuerna con los brazos arriba."],
                         why: "Antiextensión sin carga axial: la opción segura con dolor lumbar.",
                         figure: .deadBug,
                         bank: BankRef(name: "Dead bug (bicho muerto)")),
            ]),
            Block(title: "B · Superset", note: "3 rondas seguidas, unos 7 minutos.", exercises: [
                Exercise(name: "Plancha lateral", dose: "3 × 20-40 s por lado", target: .seconds(20...40),
                         sets: 3, restSeconds: 15, perSide: true,
                         cues: ["Codo bajo el hombro y cuerpo en línea recta.",
                                "Sube la cadera y no dejes que caiga.",
                                "Respira normal durante el aguante."],
                         why: "Oblicuos y cuadrado lumbar con poca compresión.",
                         figure: .sidePlank,
                         bank: BankRef(name: "Plancha lateral")),
                Exercise(name: "Bird dog con pausa", dose: "3 × 6 por lado, 8-10 s de pausa", target: .reps(6...6),
                         sets: 3, restSeconds: 45, perSide: true,
                         cues: ["Mismo gesto del calentamiento.",
                                "Aguanta arriba apretando el puño y empujando el talón."],
                         why: "Parte del «big 3» de McGill para estabilidad.",
                         figure: .birdDog,
                         bank: BankRef(name: "Bird dog", muscles: m((.erectores, 45), (.gluteoMayor, 35), (.oblicuos, 20)))),
            ]),
            Block(title: "C · Recto abdominal", note: "Unos 3 minutos.", exercises: [
                Exercise(name: "Curl-up de McGill", dose: "3 × 5 repeticiones · 10 s arriba cada una",
                         target: .reps(5...5), sets: 3, restSeconds: 20,
                         cues: ["Boca arriba. Una rodilla doblada y la otra pierna estirada.",
                                "Manos con las palmas abajo bajo la zona lumbar: mantienen su curva.",
                                "Despega cabeza y hombros solo 2-3 cm, en bloque, sin meter la barbilla.",
                                "Aguanta 10 s arriba respirando y baja: eso es una repetición.",
                                "Cambia la pierna doblada en cada serie."],
                         why: "Un mini-encogimiento: trabaja el recto abdominal sin despegar ni doblar la zona lumbar.",
                         figure: .curlUp,
                         bank: BankRef(name: "Curl-up de McGill", muscles: m((.rectoAbdominal, 80), (.oblicuos, 20)))),
            ]),
            Block(title: "D · Antiflexión lateral", note: "Unos 4 minutos.", exercises: [
                Exercise(name: "Suitcase carry", dose: "3 × 30-40 s por lado", target: .seconds(30...40),
                         sets: 3, restSeconds: 30, perSide: true,
                         cues: ["Peso pesado en una sola mano: disco de 20 kg por el borde o la mancuerna de 10 kg.",
                                "Camina erguido sin inclinarte hacia ningún lado.",
                                "Si no tienes espacio, marcha en el sitio."],
                         why: "Oblicuos y cuadrado lumbar contra la flexión lateral.",
                         figure: .suitcaseCarry,
                         bank: BankRef(name: "Suitcase carry (paseo con una mano)",
                                       muscles: m((.oblicuos, 45), (.antebrazo, 25), (.erectores, 15), (.trapecioSuperior, 15)),
                                       equipment: .mancuernas)),
            ]),
        ],
        rules: [
            "Progresa primero en segundos o repeticiones, luego en recorrido con la rueda y al final rueda de pie.",
            "Días no consecutivos. Nunca justo antes de una clase con peso muerto: un core cansado protege peor la espalda.",
            "Nada de flexión lumbar en la primera hora después de levantarte.",
            "Dolor máximo 3/10, y a la mañana siguiente igual o mejor. Si no, quita la rueda dos semanas.",
            "Unas 8-10 series duras por sesión. Con 2 sesiones por semana llegas a una dosis útil.",
            "El six-pack visible depende de la grasa corporal: entrenar el abdomen no quema la grasa de esa zona.",
        ])
}
