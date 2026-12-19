//
//  PresetRoutines.swift
//  TrackApp-IOS
//
//  Rutina guiada lista para hacer (calentamiento, bloques y reglas) y las rutinas
//  de casa de serie. Las de serie solo sirven de punto de partida: se copian una
//  vez a las rutinas editables (`GuidedRoutine`) y de aquí salen también el dibujo,
//  los consejos y el porqué por defecto de sus ejercicios del banco.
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
        var figure: ExerciseFigure?
        /// Tope con sentido para este ejercicio. Un peso mayor en el historial es de otro
        /// ejercicio apuntado aquí por error y no se usa para proponer carga.
        var maxKg: Double = 60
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
        /// Se lleva en una sola mano: vale cualquier peso que quepa en una mano (ver GymPlace.singleHandWeights).
        var oneHand = false
        /// Escalera 3-4-5-6-7 (SetMethods.ladder): `sets` = tramos; 15 s entre tramos y 150 s entre escaleras.
        /// Por lado: cada tramo se hace con un lado y luego con el otro.
        var ladder = false
        /// Escalera seguida: sin descanso entre tramos; «Hecho» apunta la escalera entera.
        var ladderNoRest = false
        /// Opción por si molesta la espalda: no se anuncia como "siguiente".
        var isAlternative = false
        let cues: [String]
        let why: String
        var swap: String? = nil
        /// Opción de añadir peso a un ejercicio corporal.
        var weighted: Weighted? = nil
        /// La versión con peso viene activada al abrir la rutina.
        var startWeighted = false
        /// nil = el ejercicio del banco aún no tiene dibujo.
        var figure: ExerciseFigure?
        let bank: BankRef
    }

    static let all: [PresetRoutine] = [backHome, chestHome, shouldersHome, bicepsHome, legsHome, glutesHome, coreHome]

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
    figure: .birdDogWeighted, maxKg: 5.5)

/// Dos escaleras de 3-4-5-6-7: 50 repeticiones en unos 7 minutos (por lado, el doble).
private let ladderSets = 2 * SetMethods.ladderPattern.count

/// Cómo se hace una escalera, igual en todas las rutinas.
let ladderHow = "3 reps, 15 s de descanso, 4 reps, 15 s… hasta 7. Luego 2,5 min y otra escalera igual."
let ladderHowPerSide = "3 reps con un lado y 3 con el otro, 15 s, 4 y 4… hasta 7. Luego 2,5 min y otra escalera igual."
/// Escalera seguida: los mismos tramos sin parar entre ellos.
let ladderHowNonStop = "3 reps, 4, 5, 6 y 7 seguidas, sin parar entre tramos. Luego 2,5 min y otra escalera igual."
let ladderHowNonStopPerSide = "3 reps con un lado y 3 con el otro, 4 y 4… hasta 7, sin parar entre tramos. Luego 2,5 min y otra escalera igual."
private let ladderWhy = "El mismo estímulo que 3 × 10 cerca del fallo en menos tiempo: los descansos cortos te acercan al fallo en los últimos tramos (Stragier et al. 2019)."

extension PresetRoutine {
    /// Corta e intensa: un ejercicio por zona, dos en escalera.
    static let coreHome = PresetRoutine(
        id: "core-casa-20",
        name: "Core en casa",
        icon: "figure.core.training",
        summary: "Abdomen, abdomen inferior y oblicuos en unos 18 minutos, sin castigar la espalda.",
        minutes: 18,
        frequency: "2 por semana",
        equipment: "Rueda abdominal, disco de 20 kg o mancuerna, suelo",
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
            Block(title: "A · Abdomen: rueda en escalera", note: "Unos 7 minutos: 2 escaleras de 3-4-5-6-7.", exercises: [
                Exercise(name: "Rueda abdominal desde rodillas", dose: "2 escaleras: 3-4-5-6-7 reps",
                         target: .reps(10...12), sets: ladderSets, restSeconds: 15, ladder: true,
                         cues: ["Peso en la mochila con el que harías 10-12 repeticiones como máximo.",
                                ladderHow,
                                "Pelvis metida y glúteos apretados todo el recorrido.",
                                "Rueda solo hasta donde la zona lumbar no se arquee y vuelve tirando con el abdomen."],
                         why: "De los ejercicios con más activación de recto abdominal y oblicuos. " + ladderWhy,
                         swap: "Si la lumbar molesta: quita el peso y acorta el recorrido.",
                         weighted: Weighted(how: "Mete 1 o 2 discos de 2,5 kg en una mochila bien ajustada (o usa un chaleco lastrado). Si la zona lumbar se arquea, quita peso o acorta el recorrido.", figure: .abWheel, maxKg: 20),
                         startWeighted: true,
                         figure: .abWheel,
                         bank: BankRef(name: "Rueda abdominal")),
            ]),
            Block(title: "B · Abdomen inferior: crunch inverso en escalera", note: "Unos 6 minutos: 2 escaleras de 3-4-5-6-7.", exercises: [
                Exercise(name: "Crunch inverso", dose: "2 escaleras: 3-4-5-6-7 reps",
                         target: .reps(10...12), sets: ladderSets, restSeconds: 15, ladder: true,
                         cues: [ladderHow,
                                "Boca arriba, brazos en el suelo y rodillas dobladas por encima de la cadera.",
                                "Lleva las rodillas al pecho y despega el culo del suelo enrollando la pelvis: ahí trabaja el abdomen de abajo.",
                                "Baja en 2 segundos sin dar impulso con las piernas."],
                         why: "Enrollar la pelvis es lo que carga la parte baja del recto abdominal; subir solo las piernas lo hace la cadera.",
                         weighted: Weighted(how: "Tobilleras lastradas, o una mancuerna ligera sujeta entre los pies. Empieza con 2,5 kg.", figure: .reverseCrunchWeighted, maxKg: 10.5),
                         figure: .reverseCrunch,
                         bank: BankRef(name: "Crunch inverso", muscles: m((.rectoAbdominal, 80), (.oblicuos, 20)))),
            ]),
            Block(title: "C · Oblicuos: carga en una mano", note: "Unos 3 minutos.", exercises: [
                Exercise(name: "Suitcase carry", dose: "2 × 30-40 s por lado", target: .seconds(30...40),
                         sets: 2, restSeconds: 30, perSide: true, usesWeight: true, oneHand: true,
                         cues: ["Peso pesado en una sola mano: la mancuerna con todos los discos o un disco de 20 kg cogido por el borde.",
                                "Camina erguido sin inclinarte hacia ningún lado.",
                                "Si no tienes espacio, marcha en el sitio."],
                         why: "Oblicuos y cuadrado lumbar contra la flexión lateral, con la espalda recta.",
                         figure: .suitcaseCarry,
                         bank: BankRef(name: "Suitcase carry (paseo con una mano)",
                                       muscles: m((.oblicuos, 45), (.antebrazo, 25), (.erectores, 15), (.trapecioSuperior, 15)),
                                       equipment: .mancuernas)),
            ]),
        ],
        rules: [
            "Si sale la escalera entera las dos veces, la próxima sube peso (rueda) o baja más lento (crunch inverso).",
            "Días no consecutivos. Nunca justo antes de una clase con peso muerto: un core cansado protege peor la espalda.",
            "Nada de flexión lumbar en la primera hora después de levantarte.",
            "Dolor máximo 3/10, y a la mañana siguiente igual o mejor. Si no, quita la rueda dos semanas.",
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
            Block(title: "A · Curl de pie en escalera", note: "Unos 7 minutos: 2 escaleras de 3-4-5-6-7.", exercises: [
                // Rango 10-12: el peso con el que salen 10-12 como máximo (~70 % del 1RM), el del método.
                Exercise(name: "Curl de pie contra la pared", dose: "2 escaleras: 3-4-5-6-7 reps",
                         target: .reps(10...12),
                         sets: 2 * SetMethods.ladderPattern.count, restSeconds: 15, usesWeight: true, ladder: true,
                         cues: ["Peso con el que harías 10-12 repeticiones como máximo.",
                                "3 reps, 15 s de descanso, 4 reps, 15 s… hasta 7. Luego 2,5 min y otra escalera igual.",
                                "Espalda, glúteos y cabeza pegados a la pared: sin balanceo ni carga en la lumbar.",
                                "Gira la muñeca al subir y baja en 2-3 segundos hasta estirar el codo."],
                         why: "El mismo estímulo que 3 × 10 cerca del fallo en menos tiempo: los descansos cortos te acercan al fallo en los últimos tramos (Stragier et al. 2019).",
                         figure: .standingCurl,
                         bank: BankRef(name: "Curl de bíceps alterno con mancuernas")),
            ]),
            Block(title: "B · Curl concentrado", note: "Unos 4 minutos. Mientras un brazo trabaja, el otro descansa.", exercises: [
                // 2 series tras la escalera: mismo músculo, ya cansado; lo que aporta es el tramo estirado.
                Exercise(name: "Curl concentrado sentado", dose: "2 × 10-15 por brazo", target: .reps(10...15),
                         sets: 2, restSeconds: 30, perSide: true, sideName: "brazo", usesWeight: true,
                         cues: ["Más ligero que si fuera el primero: vienes de la escalera. Llega igual a 1-2 reps del fallo.",
                                "Sentado en una silla, piernas abiertas y codo apoyado en la cara interna del muslo.",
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
    /// El press ya lo hace en clase, pero aquí cada cabeza del hombro tiene su escalera.
    /// Todo de pie o sentado con el pecho apoyado, sin cargar la lumbar.
    static let shouldersHome = PresetRoutine(
        id: "hombros-casa-20",
        name: "Hombros en casa",
        icon: "figure.arms.open",
        summary: "Hombro lateral, posterior y frontal, una escalera por zona.",
        minutes: 24,
        frequency: "1-2 por semana",
        equipment: "Mancuernas con discos de 2,5 kg y una silla",
        blocks: [
            Block(title: "Calentamiento", note: "1-2 minutos.", isWarmup: true, exercises: [
                Exercise(name: "Elevación lateral ligera", dose: "1 × 15, muy ligero", target: .reps(12...15), usesWeight: true,
                         cues: ["Un disco de 2,5 kg en cada mano, o solo la barra de la mancuerna.",
                                "Antes, 10 círculos amplios con cada brazo."],
                         why: "Calienta el hombro antes de cargarlo.",
                         figure: .lateralRaiseStanding,
                         bank: BankRef(name: "Elevaciones laterales con mancuernas")),
            ]),
            Block(title: "A · Lateral: elevación de pie en escalera", note: "Unos 7 minutos: 2 escaleras de 3-4-5-6-7.", exercises: [
                Exercise(name: "Elevación lateral de pie", dose: "2 escaleras: 3-4-5-6-7 reps",
                         target: .reps(10...12), sets: ladderSets, restSeconds: 15, usesWeight: true, ladder: true,
                         cues: ["Peso con el que harías 10-12 repeticiones como máximo.",
                                ladderHow,
                                "De pie, rodillas un poco flojas y tronco un pelo inclinado hacia delante.",
                                "Sube con los codos por delante y un poco doblados, hasta la altura del hombro. Baja en 2 segundos."],
                         why: "El deltoide lateral da la anchura del hombro. " + ladderWhy,
                         figure: .lateralRaiseStanding,
                         bank: BankRef(name: "Elevaciones laterales con mancuernas")),
            ]),
            Block(title: "B · Posterior: pájaros sentado en escalera", note: "Unos 7 minutos: 2 escaleras de 3-4-5-6-7.", exercises: [
                Exercise(name: "Pájaros sentado", dose: "2 escaleras: 3-4-5-6-7 reps",
                         target: .reps(10...12), sets: ladderSets, restSeconds: 15, usesWeight: true, ladder: true,
                         cues: [ladderHow,
                                "Sentado en el borde de la silla, pecho apoyado sobre los muslos.",
                                "Brazos colgando y codos un poco doblados: ábrelos hacia los lados como alas.",
                                "No juntes los omóplatos del todo y baja despacio."],
                         why: "El deltoide posterior equilibra todo el empuje de tus clases, y con el pecho apoyado la espalda no trabaja.",
                         figure: .rearDeltSeated,
                         bank: BankRef(name: "Pájaros (elevaciones posteriores) con mancuernas")),
            ]),
            Block(title: "C · Frontal: elevación frontal en escalera", note: "Unos 7 minutos: 2 escaleras de 3-4-5-6-7.", exercises: [
                Exercise(name: "Elevación frontal de pie", dose: "2 escaleras: 3-4-5-6-7 reps",
                         target: .reps(10...12), sets: ladderSets, restSeconds: 15, usesWeight: true, ladder: true,
                         cues: [ladderHow,
                                "De pie, una mancuerna en cada mano delante de los muslos.",
                                "Sube los dos brazos casi estirados por delante hasta la altura del hombro, sin balancear el tronco.",
                                "Si el último tramo no sale, alterna brazos."],
                         why: "El deltoide anterior ya trabaja en los press de clase: aquí basta una escalera para completarlo.",
                         figure: .frontRaise,
                         bank: BankRef(name: "Elevaciones frontales con mancuernas",
                                       muscles: m((.deltoideAnterior, 80), (.pechoSuperior, 20)), equipment: .mancuernas)),
            ]),
        ],
        rules: [
            "Pesos ligeros: 2,5-5 kg por mancuerna en laterales y pájaros es normal. Si necesitas impulso, sobra peso.",
            "Sube hasta la altura del hombro, no más arriba. Si molesta la parte de delante del hombro, gira un poco el pulgar hacia arriba.",
            "Si sale la escalera entera las dos veces, la próxima sube un disco (en la app, el siguiente peso de tus mancuernas).",
            "Si falta tiempo, quita la frontal: es la que más trabaja ya en clase.",
        ])
}

extension PresetRoutine {
    /// Lo que la clase deja corto: dorsal y espalda media, una escalera para cada uno. Sin barra.
    static let backHome = PresetRoutine(
        id: "espalda-casa",
        name: "Espalda en casa",
        icon: "figure.strengthtraining.traditional",
        summary: "Dorsal con pullover y espalda media con remo, en escalera; espalda baja con bird dog y superman.",
        minutes: 27,
        frequency: "1-2 por semana",
        equipment: "Una mancuerna con discos y una silla",
        blocks: [
            Block(title: "Calentamiento", note: "1-2 minutos.", isWarmup: true, exercises: [
                Exercise(name: "Pullover ligero", dose: "1 × 12, muy ligero", target: .reps(10...12), usesWeight: true, oneHand: true,
                         cues: ["Una mancuerna ligera cogida con las dos manos.",
                                "Antes, 10 círculos amplios con cada brazo."],
                         why: "Calienta hombros y dorsal antes de cargarlos.",
                         figure: .floorPullover,
                         bank: BankRef(name: "Pullover con mancuerna")),
            ]),
            Block(title: "A · Dorsal: pullover en el suelo en escalera", note: "Unos 7 minutos: 2 escaleras de 3-4-5-6-7.", exercises: [
                Exercise(name: "Pullover en el suelo", dose: "2 escaleras: 3-4-5-6-7 reps",
                         target: .reps(10...12), sets: ladderSets, restSeconds: 15, usesWeight: true, oneHand: true, ladder: true,
                         cues: ["Una sola mancuerna cogida con las dos manos por un disco, con el peso que harías 10-12 veces como máximo.",
                                ladderHow,
                                "Tumbado boca arriba, rodillas dobladas y la zona lumbar pegada al suelo.",
                                "Brazos casi estirados: baja la mancuerna por detrás de la cabeza hasta casi tocar el suelo y súbela hasta encima del pecho tirando con los dorsales."],
                         why: "Sin barra para colgarte, es el ejercicio de casa que más trabaja el dorsal estirado. " + ladderWhy,
                         figure: .floorPullover,
                         bank: BankRef(name: "Pullover con mancuerna")),
            ]),
            Block(title: "B · Espalda media: remo a una mano en escalera", note: "Unos 10 minutos: 2 escaleras por brazo.", exercises: [
                Exercise(name: "Remo a una mano apoyado en la silla", dose: "2 escaleras: 3-4-5-6-7 por brazo",
                         target: .reps(10...12), sets: ladderSets, restSeconds: 15, perSide: true, sideName: "brazo",
                         usesWeight: true, oneHand: true, ladder: true,
                         cues: ["Una sola mancuerna con los discos que hagan falta: con todos, unos 20 kg.",
                                ladderHowPerSide,
                                "Mano libre en el asiento de la silla, espalda recta y casi horizontal.",
                                "Lleva el codo hacia la cadera, pegado al cuerpo, y aprieta un segundo arriba. Baja hasta estirar el brazo."],
                         why: "Carga el dorsal y la espalda media (romboides y trapecio) sin cargar la lumbar, porque la mano apoyada sujeta el tronco.",
                         figure: .oneArmRow,
                         bank: BankRef(name: "Remo con mancuerna a una mano")),
            ]),
            Block(title: "C · Espalda baja: bird dog y superman", note: "Unos 7 minutos, sin prisa y sin dolor.", exercises: [
                Exercise(name: "Bird dog con pausa", dose: "3 × 6-8 por lado, 5 s arriba",
                         target: .reps(6...8), sets: 3, restSeconds: 30, perSide: true,
                         cues: ["A cuatro patas, manos bajo los hombros y rodillas bajo la cadera.",
                                "Estira un brazo y la pierna contraria hasta la horizontal y aguanta 5 segundos.",
                                "La espalda no se mueve: ni se arquea ni gira la cadera."],
                         why: "Los erectores trabajan aguantando la espalda quieta, que es para lo que sirven. Es de lo más seguro con historial de lumbalgia.",
                         weighted: birdDogWeighted,
                         figure: .birdDog,
                         bank: BankRef(name: "Bird dog", muscles: m((.erectores, 45), (.gluteoMayor, 35), (.oblicuos, 20)))),
                Exercise(name: "Superman en el suelo", dose: "2 × 10-12, 2 s arriba",
                         target: .reps(10...12), sets: 2, restSeconds: 45,
                         cues: ["Boca abajo, brazos estirados al frente y la mirada al suelo.",
                                "Levanta a la vez pecho, brazos y piernas solo unos centímetros, aguanta 2 segundos y baja despacio.",
                                "Aprieta el glúteo; no eches la cabeza atrás ni fuerces el arco."],
                         why: "Fortalece la espalda baja en extensión con poca carga. Si molesta la lumbar, déjalo y haz solo el bird dog.",
                         figure: .superman,
                         bank: BankRef(name: "Superman en el suelo")),
            ]),
        ],
        rules: [
            "No la hagas el día antes de una clase con dominadas o remo: llegarías con la espalda cansada.",
            "Si sale la escalera entera las dos veces, la próxima sube peso: un disco más en la mancuerna.",
            "Dolor lumbar que pase de 3/10 en el remo: apoya también la rodilla en la silla.",
            "Espalda baja: si el superman molesta, quítalo y deja solo el bird dog.",
        ])
}

extension PresetRoutine {
    /// Sin banco: flexiones con lastre para el pecho medio y con los pies en alto para el superior.
    static let chestHome = PresetRoutine(
        id: "pecho-casa",
        name: "Pecho en casa",
        icon: "figure.strengthtraining.functional",
        summary: "Pecho medio y superior con flexiones en escalera.",
        minutes: 17,
        frequency: "1-2 por semana",
        equipment: "Agarraderas de flexiones, disco de 20 kg o discos de 2,5 kg y una silla",
        blocks: [
            Block(title: "Calentamiento", note: "1-2 minutos.", isWarmup: true, exercises: [
                Exercise(name: "Flexiones suaves", dose: "1 × 10, sin llegar al fallo", target: .reps(8...10),
                         cues: ["Flexiones normales, a medio ritmo.",
                                "Antes, 10 círculos amplios con cada brazo."],
                         why: "Calienta hombros, codos y pecho antes de cargarlos.",
                         figure: .pushUp,
                         bank: BankRef(name: "Flexiones")),
            ]),
            Block(title: "A · Pecho medio: flexiones con lastre en escalera", note: "Unos 7 minutos: 2 escaleras de 3-4-5-6-7.", exercises: [
                Exercise(name: "Flexiones con lastre", dose: "2 escaleras: 3-4-5-6-7 reps",
                         target: .reps(10...12), sets: ladderSets, restSeconds: 15, ladder: true,
                         cues: ["Peso en la espalda con el que harías 10-12 flexiones como máximo.",
                                ladderHow,
                                "Manos en las agarraderas, un poco más abiertas que los hombros: bajas más y el pecho estira más.",
                                "Cuerpo recto y codos a unos 45° del cuerpo, no abiertos en cruz."],
                         why: "Con peso, la flexión es como un press de banca: el pecho medio crece igual. " + ladderWhy,
                         weighted: Weighted(how: "Ponte en posición de flexión de rodillas y apoya el disco en la parte alta de la espalda, entre los omóplatos. Si tienes ayuda, que te lo coloquen. Luego estira las piernas.", figure: .pushUpWeighted, maxKg: 25),
                         startWeighted: true,
                         figure: .pushUp,
                         bank: BankRef(name: "Flexiones")),
            ]),
            Block(title: "B · Pecho superior: flexiones con los pies en la silla", note: "Unos 7 minutos: 2 escaleras de 3-4-5-6-7.", exercises: [
                Exercise(name: "Flexiones con los pies en la silla", dose: "2 escaleras: 3-4-5-6-7 reps",
                         target: .reps(10...12), sets: ladderSets, restSeconds: 15, ladder: true,
                         cues: [ladderHow,
                                "Empeines sobre la silla y manos en las agarraderas.",
                                "Baja hasta que la cabeza quede casi a la altura de las manos, con el cuerpo recto."],
                         why: "Con los pies en alto, el empuje va hacia arriba y carga la parte alta del pecho.",
                         weighted: Weighted(how: "Un disco de 2,5-5 kg en la parte alta de la espalda, como en las de antes.", figure: .declinePushUp.with(.plate(0.7)), maxKg: 20.5),
                         figure: .declinePushUp,
                         bank: BankRef(name: "Flexiones declinadas (pies elevados)")),
            ]),
        ],
        rules: [
            "No la hagas el día antes de una clase con press o fondos.",
            "Si sale la escalera entera las dos veces, la próxima sube 2,5 kg en la espalda.",
            "Molestia en el hombro: cierra un poco los codos y no bajes tanto.",
        ])
}

extension PresetRoutine {
    /// Cuádriceps, isquios y gemelos: lo que la clase no hace (flexión de rodilla y gemelo).
    static let legsHome = PresetRoutine(
        id: "piernas-casa",
        name: "Piernas en casa",
        icon: "figure.step.training",
        summary: "Cuádriceps, isquios y gemelos, una escalera por zona.",
        minutes: 24,
        frequency: "1 por semana",
        equipment: "Mancuernas con discos de 2,5 kg, una silla, una toalla y un escalón",
        blocks: [
            Block(title: "Calentamiento", note: "1-2 minutos.", isWarmup: true, exercises: [
                Exercise(name: "Zancada atrás sin peso", dose: "6 por pierna", target: .reps(6...6), perSide: true, sideName: "pierna",
                         cues: ["Paso atrás largo y baja hasta que la rodilla de atrás casi toque el suelo.",
                                "Tronco recto, sin prisa."],
                         why: "Calienta rodillas y cadera antes de la búlgara.",
                         figure: .reverseLunge,
                         bank: BankRef(name: "Zancada inversa")),
            ]),
            Block(title: "A · Cuádriceps: sentadilla búlgara en escalera", note: "Unos 10 minutos: 2 escaleras por pierna.", exercises: [
                Exercise(name: "Sentadilla búlgara", dose: "2 escaleras: 3-4-5-6-7 por pierna",
                         target: .reps(10...12), sets: ladderSets, restSeconds: 15, perSide: true, sideName: "pierna",
                         usesWeight: true, ladder: true,
                         cues: ["Una mancuerna en cada mano, con el peso que harías 10-12 veces como máximo.",
                                ladderHowPerSide,
                                "Empeine de atrás sobre la silla. Baja en vertical hasta que la rodilla de atrás casi toque el suelo.",
                                "Tronco recto: así trabaja más el cuádriceps. Inclinado hacia delante, más el glúteo."],
                         why: "A una pierna, con poco peso ya cuesta: es la forma de cargar el cuádriceps en casa sin barra.",
                         figure: .bulgarianSplitSquat,
                         bank: BankRef(name: "Sentadilla búlgara con mancuernas")),
            ]),
            Block(title: "B · Isquios: curl femoral con toalla en escalera", note: "Unos 6 minutos: 2 escaleras de 3-4-5-6-7.", exercises: [
                Exercise(name: "Curl femoral con toalla", dose: "2 escaleras: 3-4-5-6-7 reps",
                         target: .reps(10...12), sets: ladderSets, restSeconds: 15, ladder: true,
                         cues: [ladderHow,
                                "Boca arriba en un suelo liso, talones sobre una toalla y cadera arriba.",
                                "Trae los talones hacia el culo sin dejar caer la cadera, y estira despacio.",
                                "Si sale fácil, hazlo con una pierna y la otra en el aire."],
                         why: "Tus clases solo trabajan el isquio doblando la cadera (peso muerto); este lo trabaja doblando la rodilla.",
                         figure: .sliderLegCurl,
                         bank: BankRef(name: "Curl femoral con toalla", muscles: m((.isquios, 85), (.gluteoMayor, 15)))),
            ]),
            Block(title: "C · Gemelos: elevación a una pierna en escalera", note: "Unos 6 minutos: 2 escaleras por pierna.", exercises: [
                Exercise(name: "Elevación de gemelos a una pierna", dose: "2 escaleras: 3-4-5-6-7 por pierna",
                         target: .reps(10...12), sets: ladderSets, restSeconds: 15, perSide: true, sideName: "pierna",
                         usesWeight: true, oneHand: true, ladder: true,
                         cues: [ladderHowPerSide,
                                "Punta del pie en el borde de un escalón y la otra mano en la pared.",
                                "Baja el talón todo lo que puedas, para un segundo abajo y sube hasta ponerte de puntillas.",
                                "La mancuerna, en la mano del lado de la pierna que trabaja."],
                         why: "El gemelo crece sobre todo en la parte estirada: por eso el talón baja del escalón.",
                         figure: .calfRaise,
                         bank: BankRef(name: "Elevación de gemelos de pie")),
            ]),
        ],
        rules: [
            "No la hagas el día antes de una clase de pierna o de HIIT con saltos.",
            "Si sale la escalera entera las dos veces, la próxima sube peso (búlgara y gemelos) o hazlo a una pierna (toalla).",
            "Dolor de rodilla que no sea agujeta: acorta el recorrido de la búlgara.",
        ])
}

extension PresetRoutine {
    /// Glúteo mayor y medio, todo en el suelo: sin carga en la espalda.
    static let glutesHome = PresetRoutine(
        id: "gluteos-casa",
        name: "Glúteos en casa",
        icon: "figure.cooldown",
        summary: "Glúteo mayor y medio en el suelo, una escalera por zona.",
        minutes: 20,
        frequency: "1-2 por semana",
        equipment: "Disco de 20 kg o mancuerna, tobilleras lastradas y una esterilla",
        blocks: [
            Block(title: "Calentamiento", note: "1-2 minutos.", isWarmup: true, exercises: [
                Exercise(name: "Bird dog", dose: "5 por lado", target: .reps(5...5), perSide: true,
                         cues: ["Estira un brazo y la pierna contraria a la vez.",
                                "Aprieta el glúteo de la pierna que estiras."],
                         why: "Activa el glúteo sin carga.",
                         figure: .birdDog,
                         bank: BankRef(name: "Bird dog", muscles: m((.erectores, 45), (.gluteoMayor, 35), (.oblicuos, 20)))),
            ]),
            Block(title: "A · Glúteo mayor: puente a una pierna en escalera", note: "Unos 10 minutos: 2 escaleras por pierna.", exercises: [
                Exercise(name: "Puente de glúteo a una pierna", dose: "2 escaleras: 3-4-5-6-7 por pierna",
                         target: .reps(10...12), sets: ladderSets, restSeconds: 15, perSide: true, sideName: "pierna", ladder: true,
                         cues: ["Peso sobre la cadera con el que harías 10-12 como máximo.",
                                ladderHowPerSide,
                                "Boca arriba, un pie en el suelo cerca del culo y la otra pierna estirada.",
                                "Empuja con el talón hasta que cadera y muslo queden en línea, y aprieta un segundo arriba."],
                         why: "A una pierna, el disco que tienes en casa ya es peso de verdad para el glúteo. " + ladderWhy,
                         weighted: Weighted(how: "Apoya el disco (o una mancuerna) sobre la cadera y sujétalo con las dos manos.", figure: .singleLegBridgeWeighted, maxKg: 20.5),
                         startWeighted: true,
                         figure: .singleLegBridge,
                         bank: BankRef(name: "Puente de glúteo a una pierna",
                                       muscles: m((.gluteoMayor, 65), (.isquios, 20), (.gluteoMedio, 15)))),
            ]),
            Block(title: "B · Glúteo medio: abducción tumbado en escalera", note: "Unos 7 minutos: 2 escaleras por pierna.", exercises: [
                Exercise(name: "Abducción tumbado de lado", dose: "2 escaleras: 3-4-5-6-7 por pierna",
                         target: .reps(10...12), sets: ladderSets, restSeconds: 15, perSide: true, sideName: "pierna", ladder: true,
                         cues: [ladderHowPerSide,
                                "Tumbado de lado, la pierna de abajo un poco doblada.",
                                "Sube la de arriba recta y un pelo hacia atrás, con la punta del pie mirando al frente, no al techo.",
                                "Baja en 2 segundos sin apoyarla."],
                         why: "El glúteo medio da la parte alta y lateral del glúteo y estabiliza la rodilla; las clases casi no lo trabajan.",
                         weighted: Weighted(how: "Tobillera lastrada en el tobillo de la pierna que sube.", figure: .sideLyingAbductionWeighted, maxKg: 10),
                         startWeighted: true,
                         figure: .sideLyingAbduction,
                         bank: BankRef(name: "Abducción de cadera tumbado de lado",
                                       muscles: m((.gluteoMedio, 85), (.gluteoMayor, 15)))),
            ]),
        ],
        rules: [
            "Si sale la escalera entera las dos veces, la próxima sube peso.",
            "Puedes hacerla el mismo día que la de piernas, justo después, o en otro día.",
        ])
}
