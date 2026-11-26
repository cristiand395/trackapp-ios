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
    let icon: String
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

    /// Versión con carga de un ejercicio corporal: se activa en la tarjeta.
    struct Weighted {
        /// Cómo poner el peso, paso a paso.
        let how: String
        let figure: ExerciseFigure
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
        /// Cómo se llama cada lado en la app ("lado", "brazo").
        var sideName = "lado"
        /// Se apunta el peso de cada serie (kg por mancuerna).
        var usesWeight = false
        /// Opción por si molesta la espalda: no se anuncia como "siguiente".
        var isAlternative = false
        let cues: [String]
        let why: String
        var swap: String? = nil
        /// Opción de añadir peso a un ejercicio corporal.
        var weighted: Weighted? = nil
        let figure: ExerciseFigure
        let bank: BankRef
    }

    static let all: [PresetRoutine] = [coreHome, bicepsHome, shouldersHome]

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

private let birdDogWeighted = PresetRoutine.Weighted(
    how: "Sujeta una mancuerna ligera (2,5 kg) en la mano que estiras. Si la cadera gira o la espalda se arquea, quita peso.",
    figure: .birdDogWeighted)

extension PresetRoutine {
    static let coreHome = PresetRoutine(
        id: "core-casa-20",
        name: "Core en casa",
        icon: "figure.core.training",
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
                         weighted: birdDogWeighted,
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
                         weighted: Weighted(how: "Ponte primero de rodillas y apoya un disco de 2,5-5 kg en la parte alta de la espalda, entre los omóplatos, nunca en la zona lumbar. Luego estira las piernas. Si tienes ayuda, que te lo coloquen.", figure: .rkcPlankWeighted),
                         figure: .rkcPlank,
                         bank: BankRef(name: "Plancha")),
                Exercise(name: "Dead bug (alternativa)", dose: "3 × 6 por lado", target: .reps(6...6),
                         sets: 3, restSeconds: 45, perSide: true, isAlternative: true,
                         cues: ["Boca arriba, brazos al techo y rodillas a 90°.",
                                "Baja brazo y pierna contraria sin despegar la lumbar del suelo."],
                         why: "Antiextensión sin carga axial: la opción segura con dolor lumbar.",
                         weighted: Weighted(how: "Sujeta una mancuerna de 2,5-5 kg en la mano que baja. Si la zona lumbar se despega del suelo, quita peso.", figure: .deadBugWeighted),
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
                         weighted: Weighted(how: "Ya en la plancha, apoya un disco de 2,5-5 kg o la mancuerna sobre la cadera de arriba y sujétalo con la mano libre. Cambia el peso de lado al girarte.", figure: .sidePlankWeighted),
                         figure: .sidePlank,
                         bank: BankRef(name: "Plancha lateral")),
                Exercise(name: "Bird dog con pausa", dose: "3 × 6 por lado, 8-10 s de pausa", target: .reps(6...6),
                         sets: 3, restSeconds: 45, perSide: true,
                         cues: ["Mismo gesto del calentamiento.",
                                "Aguanta arriba apretando el puño y empujando el talón."],
                         why: "Parte del «big 3» de McGill para estabilidad.",
                         weighted: birdDogWeighted,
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
                         sets: 3, restSeconds: 30, perSide: true, usesWeight: true,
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

extension PresetRoutine {
    /// Sin banco: todo de pie contra la pared o sentado, para no cargar la zona lumbar.
    static let bicepsHome = PresetRoutine(
        id: "biceps-casa-20",
        name: "Bíceps en casa",
        icon: "dumbbell.fill",
        summary: "Bíceps y braquial con mancuernas, sin banco y sin cargar la espalda.",
        minutes: 20,
        frequency: "1-2 por semana",
        equipment: "Mancuernas con discos de 2,5 kg, una silla y una pared",
        blocks: [
            Block(title: "Calentamiento", note: "1-2 minutos.", isWarmup: true, exercises: [
                Exercise(name: "Curl ligero", dose: "1 × 15, muy ligero", target: .reps(12...15), usesWeight: true,
                         cues: ["Solo la barra de la mancuerna o un disco por lado.",
                                "Recorrido completo y sin llegar al fallo."],
                         why: "Calienta el codo y el bíceps antes de cargarlos.",
                         figure: .standingCurl,
                         bank: BankRef(name: "Curl de bíceps alterno con mancuernas")),
            ]),
            Block(title: "A · Curl de pie", note: "Unos 6 minutos.", exercises: [
                Exercise(name: "Curl de pie contra la pared", dose: "3 × 8-12", target: .reps(8...12),
                         sets: 3, restSeconds: 90, usesWeight: true,
                         cues: ["Espalda, glúteos y cabeza pegados a la pared: sin balanceo ni carga en la lumbar.",
                                "Gira la muñeca al subir: el meñique acaba más alto que el pulgar.",
                                "Baja en 3 segundos hasta estirar el codo del todo.",
                                "Para a 1-2 repeticiones del fallo."],
                         why: "El bíceps dobla el codo y gira la muñeca: con el giro trabaja entero. Llegar cerca del fallo importa más que el peso.",
                         figure: .standingCurl,
                         bank: BankRef(name: "Curl de bíceps alterno con mancuernas")),
            ]),
            Block(title: "B · Curl concentrado", note: "Unos 6 minutos. Mientras un brazo trabaja, el otro descansa.", exercises: [
                Exercise(name: "Curl concentrado sentado", dose: "3 × 10-15 por brazo", target: .reps(10...15),
                         sets: 3, restSeconds: 30, perSide: true, sideName: "brazo", usesWeight: true,
                         cues: ["Sentado en una silla, piernas abiertas y codo apoyado en la cara interna del muslo.",
                                "Baja hasta estirar el brazo del todo: el tramo estirado es el que más hace crecer.",
                                "Sube sin mover el codo y aprieta un segundo arriba.",
                                "En la última serie, al no poder más, sigue con medias repeticiones en la mitad de abajo."],
                         why: "Con el codo fijo no hay trampa, y trabajar el bíceps estirado da más crecimiento que el tramo corto.",
                         figure: .concentrationCurl,
                         bank: BankRef(name: "Curl concentrado")),
            ]),
            Block(title: "C · Curl martillo", note: "Unos 5 minutos.", exercises: [
                Exercise(name: "Curl martillo contra la pared", dose: "3 × 10-15", target: .reps(10...15),
                         sets: 3, restSeconds: 60, usesWeight: true,
                         cues: ["Palmas mirándose todo el recorrido, como si sujetaras un martillo.",
                                "Espalda contra la pared y codos pegados al cuerpo.",
                                "Baja en 2-3 segundos."],
                         why: "Carga el braquial y el braquiorradial, que dan grosor al brazo visto de lado.",
                         figure: .hammerCurl,
                         bank: BankRef(name: "Curl martillo")),
            ]),
        ],
        rules: [
            "Elige un peso con el que acabes a 1-2 repeticiones del fallo. Si te sobra, baja más lento o haz más repeticiones (hasta 20-25 también hace crecer).",
            "Progresión: primero llega al tope de repeticiones en todas las series, luego baja en 3 s con pausa arriba, y solo entonces sube un disco por lado.",
            "Las dominadas y remos de tus clases ya trabajan bíceps: 1-2 sesiones de esta rutina por semana bastan.",
            "No la hagas el día antes de una clase con dominadas o remo: llegarías con el bíceps cansado.",
            "Si necesitas balancearte para subir, el peso es demasiado.",
            "Dolor en el codo que no sea agujeta: baja el peso y sube repeticiones.",
        ])
}

extension PresetRoutine {
    /// El press ya lo hace en clase (press militar sentado): aquí, deltoide lateral y
    /// posterior, más el manguito rotador. Todo sentado o sujeto, sin cargar la lumbar.
    static let shouldersHome = PresetRoutine(
        id: "hombros-casa-20",
        name: "Hombros en casa",
        icon: "figure.arms.open",
        summary: "Hombro lateral y posterior con mancuernas: más anchura y hombros sanos.",
        minutes: 20,
        frequency: "2 por semana",
        equipment: "Mancuernas con discos de 2,5 kg, una silla y el marco de una puerta",
        blocks: [
            Block(title: "Calentamiento", note: "1-2 minutos.", isWarmup: true, exercises: [
                Exercise(name: "Elevación lateral ligera", dose: "1 × 15, muy ligero", target: .reps(12...15), usesWeight: true,
                         cues: ["Solo la barra de la mancuerna o un disco por lado.",
                                "Antes, 10 círculos amplios con cada brazo."],
                         why: "Calienta el hombro antes de cargarlo.",
                         figure: .lateralRaiseSeated,
                         bank: BankRef(name: "Elevaciones laterales con mancuernas")),
            ]),
            Block(title: "A · Elevación lateral sentado", note: "Unos 5 minutos.", exercises: [
                Exercise(name: "Elevación lateral sentado", dose: "3 × 12-20", target: .reps(12...20),
                         sets: 3, restSeconds: 60, usesWeight: true,
                         cues: ["Sentado en el borde de la silla, tronco un poco inclinado hacia delante.",
                                "Sube con los codos por delante y un poco doblados, hasta la altura del hombro.",
                                "Baja en 2-3 segundos sin dejar caer el peso.",
                                "Para a 1-2 repeticiones del fallo."],
                         why: "El deltoide lateral da la anchura del hombro y crece bien con pesos ligeros y muchas repeticiones.",
                         figure: .lateralRaiseSeated,
                         bank: BankRef(name: "Elevaciones laterales con mancuernas")),
            ]),
            Block(title: "B · Elevación lateral inclinado", note: "Unos 5 minutos. Mientras un brazo trabaja, el otro descansa.", exercises: [
                Exercise(name: "Elevación lateral inclinado en la puerta", dose: "3 × 12-20 por brazo", target: .reps(12...20),
                         sets: 3, restSeconds: 30, perSide: true, sideName: "brazo", usesWeight: true,
                         cues: ["De pie junto al marco de una puerta, agárralo con una mano y deja caer el cuerpo hacia fuera.",
                                "Con la otra mano sube la mancuerna hacia un lado hasta la altura del hombro.",
                                "Abajo, deja que el brazo cruce por delante del cuerpo: ahí el hombro está estirado.",
                                "En la última serie, al no poder más, sigue con medias repeticiones en la parte de abajo."],
                         why: "Al inclinarte, el hombro trabaja también en su tramo estirado, el que más hace crecer.",
                         figure: .leanAwayLateral,
                         bank: BankRef(name: "Elevaciones laterales con mancuernas")),
            ]),
            Block(title: "C · Pájaros sentado", note: "Unos 5 minutos.", exercises: [
                Exercise(name: "Pájaros sentado", dose: "3 × 15-25", target: .reps(15...25),
                         sets: 3, restSeconds: 45, usesWeight: true,
                         cues: ["Sentado en el borde de la silla, pecho apoyado sobre los muslos.",
                                "Brazos colgando y codos un poco doblados.",
                                "Abre los brazos hacia los lados como alas, sin juntar los omóplatos del todo.",
                                "Baja despacio. Con 2,5-5 kg basta."],
                         why: "El deltoide posterior equilibra todo el empuje de tus clases y con el pecho apoyado la espalda no trabaja.",
                         figure: .rearDeltSeated,
                         bank: BankRef(name: "Pájaros (elevaciones posteriores) con mancuernas")),
            ]),
            Block(title: "D · Manguito rotador", note: "Unos 3 minutos.", exercises: [
                Exercise(name: "Rotación externa tumbado de lado", dose: "2 × 12-15 por brazo", target: .reps(12...15),
                         sets: 2, restSeconds: 20, perSide: true, sideName: "brazo", usesWeight: true,
                         cues: ["Tumbado de lado, la cabeza sobre el brazo de abajo.",
                                "Codo de arriba doblado a 90° y pegado a la cintura (pon una toalla enrollada debajo).",
                                "Gira el antebrazo desde el suelo hasta el techo sin despegar el codo.",
                                "Peso muy ligero: 2,5 kg o solo la barra."],
                         why: "Fortalece los rotadores del hombro, que trabajan mucho con dominadas, fondos y press.",
                         figure: .externalRotationSideLying,
                         bank: BankRef(name: "Rotación externa tumbado de lado",
                                       muscles: m((.deltoidePosterior, 70), (.trapecioMedio, 30)),
                                       equipment: .mancuernas)),
            ]),
        ],
        rules: [
            "No hay press: ya lo haces en clase. Aquí se trabaja lo que la clase deja corto.",
            "Pesos ligeros: 2,5-5 kg en laterales y pájaros es normal. Si necesitas impulso, sobra peso.",
            "Sube hasta la altura del hombro, no más arriba.",
            "Si molesta la parte de delante del hombro, gira un poco el pulgar hacia arriba al subir.",
            "Progresión: repeticiones hasta el tope, luego bajada de 3 s, y solo entonces un disco más.",
            "Mejor 2 días por semana que todo en uno: al hombro le va bien la frecuencia.",
        ])
}
