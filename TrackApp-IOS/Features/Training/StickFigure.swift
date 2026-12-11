//
//  StickFigure.swift
//  TrackApp-IOS
//
//  Monigote vectorial que explica un ejercicio: dos posturas (inicio y final)
//  y una animación que va y vuelve entre ellas. Se dibuja con Canvas, así
//  sigue el modo claro/oscuro sin assets.
//

import SwiftUI

/// Una postura en un lienzo de 200 × 120 puntos con el suelo en y = 110.
/// "near" es el lado que mira a la cámara; "far", el del fondo (más tenue).
/// Con `farShoulder`/`farHip` es una vista de frente: dos hombros, dos caderas
/// y los dos lados con el mismo tono.
struct Pose {
    var head: CGPoint
    var shoulder: CGPoint
    /// Punto de control de la columna: permite dibujar espalda curvada (cat-camel).
    var spine: CGPoint? = nil
    var hip: CGPoint
    var nearArm: [CGPoint]   // codo, mano
    var farArm: [CGPoint]
    var nearLeg: [CGPoint]   // rodilla, pie
    var farLeg: [CGPoint]
    var farShoulder: CGPoint? = nil
    var farHip: CGPoint? = nil

    func lerp(_ to: Pose, _ t: CGFloat) -> Pose {
        func p(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
            CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
        }
        func ps(_ a: [CGPoint], _ b: [CGPoint]) -> [CGPoint] { zip(a, b).map(p) }
        let mid = { (q: Pose) in q.spine ?? CGPoint(x: (q.shoulder.x + q.hip.x) / 2, y: (q.shoulder.y + q.hip.y) / 2) }
        return Pose(head: p(head, to.head), shoulder: p(shoulder, to.shoulder),
                    spine: (spine == nil && to.spine == nil) ? nil : p(mid(self), mid(to)),
                    hip: p(hip, to.hip),
                    nearArm: ps(nearArm, to.nearArm), farArm: ps(farArm, to.farArm),
                    nearLeg: ps(nearLeg, to.nearLeg), farLeg: ps(farLeg, to.farLeg),
                    farShoulder: farShoulder.map { p($0, to.farShoulder ?? $0) },
                    farHip: farHip.map { p($0, to.farHip ?? $0) })
    }
}

/// Material de la figura: en la mano cercana, salvo el disco, que va sobre el tronco.
enum FigureProp {
    case wheel, dumbbell, dumbbellUpright
    /// Disco apoyado en el tronco, a esa fracción del camino de la cadera al hombro.
    case plate(CGFloat)
    /// Barra o mancuerna vista desde un extremo (vista lateral): el disco, con ese radio.
    case endOn(CGFloat)
    /// Barra vista de frente entre las dos manos, con un disco en cada lado.
    case barbellFront
    /// Disco abrazado contra el pecho (delante del tronco), a esa fracción de la cadera al hombro.
    case chestPlate(CGFloat)
    /// Disco tumbado sobre el muslo cercano (fondos en banco con peso).
    case lapPlate
    /// Cinturón de lastre: disco de ese radio colgando de una cadena bajo la cadera.
    case belt(CGFloat)
}

/// Ilustración de un ejercicio: inicio, final y material.
struct ExerciseFigure {
    var start: Pose
    /// Postura intermedia opcional: hace que un giro (curl) describa un arco y no una recta.
    var mid: Pose? = nil
    var end: Pose
    var prop: FigureProp? = nil
    /// El material va en las dos manos (elevaciones con dos mancuernas).
    var propOnBothHands = false
    /// Muebles de fondo (silla, pared) como polilíneas, en gris.
    var scenery: [[CGPoint]] = []
    /// Segundos de un ciclo completo (ida y vuelta).
    var period: Double = 3
    /// Flecha de color con la dirección del movimiento (inicio, punta).
    var arrow: (from: CGPoint, to: CGPoint)? = nil
    /// Se queda más rato en la postura final (aguantes).
    var holdsAtEnd = false
    /// La columna es una articulación (tramo recto + tramo recto), no una curva.
    var spineIsJoint = false
    /// El material va en el pie cercano (mancuerna entre los pies), no en la mano.
    var propAtFeet = false
}

private func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

extension ExerciseFigure {
    // Cuadrupedia común a cat-camel y bird dog: cabeza a la derecha.
    private static let quadruped = Pose(
        head: pt(146, 62), shoulder: pt(130, 70), hip: pt(80, 70),
        nearArm: [pt(131, 90), pt(132, 110)], farArm: [pt(127, 90), pt(126, 110)],
        nearLeg: [pt(82, 110), pt(50, 110)], farLeg: [pt(78, 110), pt(46, 110)])

    static let catCamel: ExerciseFigure = {
        var cat = quadruped
        cat.spine = pt(105, 48)
        cat.head = pt(144, 78)
        var camel = quadruped
        camel.spine = pt(105, 86)
        camel.head = pt(148, 56)
        return ExerciseFigure(start: cat, end: camel, period: 4)
    }()

    static let birdDog: ExerciseFigure = {
        var reach = quadruped
        reach.nearArm = [pt(152, 67), pt(174, 64)]
        reach.farLeg = [pt(55, 70), pt(28, 68)]
        return ExerciseFigure(start: quadruped, end: reach, period: 4)
    }()

    static let abWheel = ExerciseFigure(
        start: Pose(head: pt(118, 42), shoulder: pt(110, 54), hip: pt(84, 76),
                    nearArm: [pt(114, 78), pt(118, 103)], farArm: [pt(112, 78), pt(115, 103)],
                    nearLeg: [pt(74, 110), pt(44, 110)], farLeg: [pt(70, 110), pt(40, 110)]),
        end: Pose(head: pt(152, 82), shoulder: pt(140, 88), hip: pt(100, 96),
                  nearArm: [pt(158, 95), pt(176, 103)], farArm: [pt(156, 95), pt(173, 103)],
                  nearLeg: [pt(74, 110), pt(44, 110)], farLeg: [pt(70, 110), pt(40, 110)]),
        prop: .wheel, period: 4)

    static let rkcPlank: ExerciseFigure = {
        let plank = Pose(head: pt(154, 79), shoulder: pt(140, 84), hip: pt(90, 90),
                         nearArm: [pt(140, 108), pt(164, 108)], farArm: [pt(136, 108), pt(160, 108)],
                         nearLeg: [pt(62, 99), pt(34, 108)], farLeg: [pt(62, 100), pt(32, 108)])
        var squeeze = plank
        squeeze.hip = pt(90, 87)   // pelvis metida: la cadera sube un pelo
        return ExerciseFigure(start: plank, end: squeeze, period: 2)
    }()

    // Vista frontal: el brazo de apoyo es el cercano y la mano libre va a la cadera.
    static let sidePlank = ExerciseFigure(
        start: Pose(head: pt(150, 66), shoulder: pt(140, 78), hip: pt(90, 100),
                    nearArm: [pt(140, 108), pt(162, 108)], farArm: [pt(124, 72), pt(100, 92)],
                    nearLeg: [pt(62, 105), pt(34, 108)], farLeg: [pt(62, 103), pt(34, 104)]),
        end: Pose(head: pt(150, 64), shoulder: pt(140, 76), hip: pt(90, 88),
                  nearArm: [pt(140, 108), pt(162, 108)], farArm: [pt(124, 68), pt(100, 82)],
                  nearLeg: [pt(62, 98), pt(34, 108)], farLeg: [pt(62, 96), pt(34, 104)]),
        period: 4)

    // Solo suben cabeza y hombros: la zona lumbar (spine) se queda pegada al suelo,
    // con las manos debajo. Una rodilla doblada y la otra pierna estirada.
    static let curlUp = ExerciseFigure(
        start: Pose(head: pt(146, 101), shoulder: pt(130, 104), spine: pt(107, 104), hip: pt(85, 104),
                    nearArm: [pt(116, 100), pt(100, 107)], farArm: [pt(114, 100), pt(97, 107)],
                    nearLeg: [pt(66, 78), pt(48, 108)], farLeg: [pt(58, 105), pt(30, 106)]),
        end: Pose(head: pt(141, 80), shoulder: pt(127, 90), spine: pt(106, 104), hip: pt(85, 104),
                  nearArm: [pt(115, 97), pt(100, 107)], farArm: [pt(113, 97), pt(97, 107)],
                  nearLeg: [pt(66, 78), pt(48, 108)], farLeg: [pt(58, 105), pt(30, 106)]),
        period: 5, arrow: (pt(160, 100), pt(160, 76)), holdsAtEnd: true, spineIsJoint: true)

    static let deadBug = ExerciseFigure(
        start: Pose(head: pt(146, 101), shoulder: pt(130, 104), hip: pt(85, 104),
                    nearArm: [pt(131, 84), pt(132, 64)], farArm: [pt(128, 84), pt(128, 64)],
                    nearLeg: [pt(86, 76), pt(60, 76)], farLeg: [pt(83, 76), pt(57, 76)]),
        end: Pose(head: pt(146, 101), shoulder: pt(130, 104), hip: pt(85, 104),
                  nearArm: [pt(150, 96), pt(170, 100)], farArm: [pt(128, 84), pt(128, 64)],
                  nearLeg: [pt(86, 76), pt(60, 76)], farLeg: [pt(60, 100), pt(32, 104)]),
        period: 4)

    static let suitcaseCarry: ExerciseFigure = {
        let stepA = Pose(head: pt(103, 20), shoulder: pt(100, 34), hip: pt(100, 72),
                         nearArm: [pt(100, 54), pt(100, 74)], farArm: [pt(104, 54), pt(110, 72)],
                         nearLeg: [pt(108, 90), pt(114, 110)], farLeg: [pt(94, 92), pt(86, 110)])
        var stepB = stepA
        stepB.nearLeg = [pt(94, 92), pt(86, 110)]
        stepB.farLeg = [pt(108, 90), pt(114, 110)]
        stepB.farArm = [pt(97, 54), pt(92, 72)]
        return ExerciseFigure(start: stepA, end: stepB, prop: .dumbbell, period: 1.4)
    }()
}

extension ExerciseFigure {
    // De pie con la espalda en la pared (x = 93), mirando a la derecha. El codo
    // no se mueve; el antebrazo sube por delante: abajo, horizontal, arriba.
    private static func wallCurl(_ prop: FigureProp) -> ExerciseFigure {
        func stand(near: CGPoint, far: CGPoint) -> Pose {
            Pose(head: pt(103, 20), shoulder: pt(100, 34), hip: pt(100, 72),
                 nearArm: [pt(101, 54), near], farArm: [pt(98, 54), far],
                 nearLeg: [pt(102, 92), pt(104, 110)], farLeg: [pt(99, 92), pt(98, 110)])
        }
        return ExerciseFigure(start: stand(near: pt(102, 74), far: pt(99, 74)),
                              mid: stand(near: pt(121, 56), far: pt(118, 56)),
                              end: stand(near: pt(109, 36), far: pt(106, 36)),
                              prop: prop, scenery: [[pt(93, 8), pt(93, 112)]], period: 3.5)
    }

    static let standingCurl = wallCurl(.dumbbell)
    static let hammerCurl = wallCurl(.dumbbellUpright)

    // Sentado en una silla, inclinado, con el codo apoyado en el muslo.
    static let concentrationCurl: ExerciseFigure = {
        func seated(hand: CGPoint) -> Pose {
            Pose(head: pt(119, 36), shoulder: pt(108, 46), hip: pt(88, 77),
                 nearArm: [pt(113, 74), hand], farArm: [pt(114, 62), pt(117, 75)],
                 nearLeg: [pt(118, 77), pt(120, 110)], farLeg: [pt(115, 74), pt(126, 110)])
        }
        return ExerciseFigure(start: seated(hand: pt(114, 95)),
                              mid: seated(hand: pt(133, 76)),
                              end: seated(hand: pt(118, 55)),
                              prop: .dumbbell,
                              scenery: [[pt(70, 50), pt(72, 81), pt(98, 81)],
                                        [pt(74, 81), pt(74, 112)], [pt(96, 81), pt(96, 112)]],
                              period: 3.5)
    }()
}

extension ExerciseFigure {
    /// La misma figura con otro material (variantes con peso).
    func with(_ prop: FigureProp) -> ExerciseFigure {
        var copy = self
        copy.prop = prop
        return copy
    }

    // Variantes con peso de los ejercicios corporales del core.
    static let birdDogWeighted = birdDog.with(.dumbbell)
    static let deadBugWeighted = deadBug.with(.dumbbell)
    static let rkcPlankWeighted = rkcPlank.with(.plate(0.7))
    static let sidePlankWeighted = sidePlank.with(.plate(0.25))

    // Hombro. Vistas de frente: dos hombros y dos caderas.
    private static func seatedFront(arms: (near: [CGPoint], far: [CGPoint])) -> Pose {
        Pose(head: pt(100, 24), shoulder: pt(88, 38), hip: pt(93, 78),
             nearArm: arms.near, farArm: arms.far,
             nearLeg: [pt(90, 84), pt(90, 110)], farLeg: [pt(110, 84), pt(110, 110)],
             farShoulder: pt(112, 38), farHip: pt(107, 78))
    }
    private static let chairFront: [[CGPoint]] = [[pt(82, 82), pt(118, 82)],
                                                  [pt(84, 82), pt(84, 112)], [pt(116, 82), pt(116, 112)]]

    static let lateralRaiseSeated = ExerciseFigure(
        start: seatedFront(arms: ([pt(86, 58), pt(85, 76)], [pt(114, 58), pt(115, 76)])),
        mid: seatedFront(arms: ([pt(74, 52), pt(61, 65)], [pt(126, 52), pt(139, 65)])),
        end: seatedFront(arms: ([pt(72, 42), pt(55, 44)], [pt(128, 42), pt(145, 44)])),
        prop: .dumbbell, propOnBothHands: true, scenery: chairFront, period: 3.5)

    // De pie, inclinado hacia fuera, sujeto al marco de una puerta con la otra mano.
    static let leanAwayLateral: ExerciseFigure = {
        func lean(_ near: [CGPoint]) -> Pose {
            Pose(head: pt(97, 20), shoulder: pt(90, 36), hip: pt(100, 72),
                 nearArm: near, farArm: [pt(128, 33), pt(146, 32)],
                 nearLeg: [pt(108, 92), pt(114, 110)], farLeg: [pt(118, 91), pt(122, 110)],
                 farShoulder: pt(110, 33), farHip: pt(112, 70))
        }
        return ExerciseFigure(start: lean([pt(87, 56), pt(86, 76)]),
                              mid: lean([pt(76, 52), pt(64, 65)]),
                              end: lean([pt(72, 40), pt(54, 41)]),
                              prop: .dumbbell, scenery: [[pt(149, 6), pt(149, 112)]], period: 3.5)
    }()

    // Sentado, pecho sobre los muslos, visto de frente: los brazos se abren como alas.
    static let rearDeltSeated: ExerciseFigure = {
        func bent(_ near: [CGPoint], _ far: [CGPoint]) -> Pose {
            Pose(head: pt(100, 74), shoulder: pt(88, 64), hip: pt(94, 80),
                 nearArm: near, farArm: far,
                 nearLeg: [pt(88, 86), pt(88, 110)], farLeg: [pt(112, 86), pt(112, 110)],
                 farShoulder: pt(112, 64), farHip: pt(106, 80))
        }
        return ExerciseFigure(start: bent([pt(86, 82), pt(86, 100)], [pt(114, 82), pt(114, 100)]),
                              mid: bent([pt(76, 74), pt(64, 84)], [pt(124, 74), pt(136, 84)]),
                              end: bent([pt(72, 60), pt(55, 58)], [pt(128, 60), pt(145, 58)]),
                              prop: .dumbbell, propOnBothHands: true,
                              scenery: [[pt(80, 86), pt(120, 86)], [pt(82, 86), pt(82, 112)], [pt(118, 86), pt(118, 112)]],
                              period: 3.5)
    }()

    // Tumbado de lado, codo pegado a la cintura: el antebrazo sube del suelo al techo.
    static let externalRotationSideLying: ExerciseFigure = {
        func lying(_ hand: CGPoint) -> Pose {
            Pose(head: pt(150, 96), shoulder: pt(134, 100), hip: pt(86, 100),
                 nearArm: [pt(114, 99), hand], farArm: [pt(146, 106), pt(160, 104)],
                 nearLeg: [pt(62, 96), pt(40, 104)], farLeg: [pt(62, 104), pt(40, 108)])
        }
        return ExerciseFigure(start: lying(pt(118, 108)), mid: lying(pt(131, 92)), end: lying(pt(116, 79)),
                              prop: .dumbbell, period: 3.5)
    }()
}

extension ExerciseFigure {
    // Rutinas en escalera de casa. Mismas proporciones que el peso muerto: muslo 25,
    // espinilla 24, tronco 27, brazo 17 + 17.

    /// De pie, de frente: las elevaciones laterales de la rutina de hombro.
    private static func standFront(arms: (near: [CGPoint], far: [CGPoint])) -> Pose {
        Pose(head: pt(100, 20), shoulder: pt(88, 34), hip: pt(93, 61),
             nearArm: arms.near, farArm: arms.far,
             nearLeg: [pt(92, 86), pt(91, 110)], farLeg: [pt(108, 86), pt(109, 110)],
             farShoulder: pt(112, 34), farHip: pt(107, 61))
    }

    static let lateralRaiseStanding = ExerciseFigure(
        start: standFront(arms: ([pt(86, 51), pt(85, 68)], [pt(114, 51), pt(115, 68)])),
        mid: standFront(arms: ([pt(74, 46), pt(61, 57)], [pt(126, 46), pt(139, 57)])),
        end: standFront(arms: ([pt(72, 36), pt(55, 38)], [pt(128, 36), pt(145, 38)])),
        prop: .dumbbell, propOnBothHands: true, period: 3.5)

    /// De lado: el brazo estirado sube por delante hasta la altura del hombro.
    static let frontRaise: ExerciseFigure = {
        func stand(_ near: [CGPoint]) -> Pose {
            Pose(head: pt(101, 20), shoulder: pt(100, 34), hip: pt(100, 61),
                 nearArm: near, farArm: [pt(99.5, 51), pt(100, 68)],
                 nearLeg: [pt(101, 86), pt(100, 110)], farLeg: [pt(99, 86), pt(97, 110)])
        }
        return ExerciseFigure(start: stand([pt(102, 51), pt(104, 68)]),
                              mid: stand([pt(112, 46), pt(124, 58)]),
                              end: stand([pt(117, 34), pt(134, 34)]),
                              prop: .dumbbell, period: 3.5)
    }()

    /// Remo a una mano: la otra mano apoyada en una silla, tronco casi horizontal y
    /// el codo sube pegado al cuerpo hasta pasar la espalda.
    static let oneArmRow: ExerciseFigure = {
        func bent(_ near: [CGPoint]) -> Pose {
            Pose(head: pt(120, 66), shoulder: pt(107, 72), hip: pt(82, 62),
                 nearArm: near, farArm: [pt(120.5, 82), pt(134, 92)],
                 nearLeg: [pt(70, 86), pt(62, 110)], farLeg: [pt(96, 85), pt(98, 110)])
        }
        return ExerciseFigure(start: bent([pt(107, 89), pt(107, 106)]),
                              mid: bent([pt(92.3, 80.5), pt(93, 97.5)]),
                              end: bent([pt(93, 64), pt(95, 81)]),
                              prop: .dumbbell,
                              scenery: [[pt(126, 92), pt(152, 92), pt(152, 66)], [pt(128, 92), pt(128, 112)], [pt(150, 92), pt(150, 112)]],
                              period: 3.5)
    }()

    /// Flexiones, de lado: cuerpo recto de los talones a la cabeza; abajo, el pecho
    /// casi toca el suelo y los codos van atrás, no abiertos.
    static let pushUp = ExerciseFigure(
        start: Pose(head: pt(143, 74.5), shoulder: pt(130, 80), hip: pt(105.2, 90.5),
                    nearArm: [pt(130.5, 94), pt(131, 108)], farArm: [pt(129.5, 94), pt(130, 108)],
                    nearLeg: [pt(82.2, 100.3), pt(60, 110)], farLeg: [pt(82.2, 100.3), pt(58, 110)]),
        end: Pose(head: pt(148.7, 94.6), shoulder: pt(134.9, 97), hip: pt(108.3, 101.6),
                  nearArm: [pt(120, 92), pt(131, 108)], farArm: [pt(119, 92), pt(130, 108)],
                  nearLeg: [pt(83.7, 105.9), pt(60, 110)], farLeg: [pt(83.7, 105.9), pt(58, 110)]),
        period: 3)
    static let pushUpWeighted = pushUp.with(.plate(0.7))

    /// Flexiones con los pies en una silla: carga más la parte alta del pecho.
    static let declinePushUp = ExerciseFigure(
        start: Pose(head: pt(139, 72), shoulder: pt(125.3, 78), hip: pt(98.5, 81.6),
                    nearArm: [pt(125.6, 93), pt(126, 108)], farArm: [pt(124.6, 93), pt(125, 108)],
                    nearLeg: [pt(73.8, 84.9), pt(50, 88)], farLeg: [pt(73.8, 84.9), pt(48, 88)]),
        end: Pose(head: pt(139, 93), shoulder: pt(125.6, 96), hip: pt(98.7, 93.2),
                  nearArm: [pt(113, 90), pt(126, 108)], farArm: [pt(112, 90), pt(125, 108)],
                  nearLeg: [pt(73.8, 90.6), pt(50, 88)], farLeg: [pt(73.8, 90.6), pt(48, 88)]),
        scenery: [[pt(28, 90), pt(58, 90)], [pt(30, 90), pt(30, 112)], [pt(56, 90), pt(56, 112)]],
        period: 3)

    /// Sentadilla búlgara: empeine de atrás sobre una silla; baja en vertical hasta
    /// que la rodilla de atrás casi toca el suelo.
    static let bulgarianSplitSquat: ExerciseFigure = {
        func body(hip: CGPoint, shoulder: CGPoint, head: CGPoint, front: CGPoint, back: CGPoint) -> Pose {
            Pose(head: head, shoulder: shoulder, hip: hip,
                 nearArm: [pt(shoulder.x, shoulder.y + 17), pt(shoulder.x, shoulder.y + 34)],
                 farArm: [pt(shoulder.x - 1, shoulder.y + 17), pt(shoulder.x - 1, shoulder.y + 34)],
                 nearLeg: [front, pt(112, 110)], farLeg: [back, pt(50, 88)])
        }
        return ExerciseFigure(
            start: body(hip: pt(92, 63), shoulder: pt(95, 36), head: pt(97, 22), front: pt(104, 86), back: pt(74, 84)),
            end: body(hip: pt(88, 84), shoulder: pt(93, 57), head: pt(97, 44), front: pt(114, 86), back: pt(68, 99)),
            prop: .dumbbell,
            scenery: [[pt(36, 90), pt(62, 90)], [pt(38, 90), pt(38, 112)], [pt(60, 90), pt(60, 112)]],
            period: 4)
    }()

    /// Curl femoral con toalla: boca arriba, talones sobre una toalla y cadera arriba;
    /// los talones vienen hacia el culo sin dejar caer la cadera.
    static let sliderLegCurl = ExerciseFigure(
        start: Pose(head: pt(146, 101), shoulder: pt(130, 104), hip: pt(104, 96),
                    nearArm: [pt(114, 107), pt(97, 109)], farArm: [pt(113, 107), pt(96, 109)],
                    nearLeg: [pt(79.5, 101), pt(55, 107)], farLeg: [pt(79.5, 102), pt(55, 108)]),
        end: Pose(head: pt(146, 101), shoulder: pt(130, 104), hip: pt(106, 88),
                  nearArm: [pt(114, 107), pt(97, 109)], farArm: [pt(113, 107), pt(96, 109)],
                  nearLeg: [pt(81.9, 83.6), pt(84, 108)], farLeg: [pt(80.9, 84.6), pt(83, 108)]),
        period: 3.5)

    /// Elevación de gemelos a una pierna, de lado, con la otra mano en la pared.
    static let calfRaise: ExerciseFigure = {
        func stand(_ y: CGFloat) -> Pose {
            Pose(head: pt(101, 22 + y), shoulder: pt(100, 36 + y), hip: pt(100, 63 + y),
                 nearArm: [pt(100, 53 + y), pt(100, 70 + y)], farArm: [pt(110, 48 + y), pt(122, 40 + y)],
                 nearLeg: [pt(101, 87 + y), pt(100, 110 + y)], farLeg: [pt(97, 87 + y), pt(82, 97 + y)])
        }
        return ExerciseFigure(start: stand(0), end: stand(-5), prop: .dumbbell,
                              scenery: [[pt(124, 8), pt(124, 112)]], period: 2.5)
    }()

    /// Puente de glúteo a una pierna: boca arriba, un pie en el suelo y la otra
    /// pierna estirada; la cadera sube hasta quedar en línea con el muslo.
    static let singleLegBridge = ExerciseFigure(
        start: Pose(head: pt(146, 101), shoulder: pt(130, 104), hip: pt(106, 104),
                    nearArm: [pt(116, 108), pt(99, 109)], farArm: [pt(115, 108), pt(98, 109)],
                    nearLeg: [pt(88.4, 87), pt(80, 110)], farLeg: [pt(84, 96), pt(61, 88)]),
        end: Pose(head: pt(146, 101), shoulder: pt(130, 104), hip: pt(104, 88),
                  nearArm: [pt(116, 108), pt(99, 109)], farArm: [pt(115, 108), pt(98, 109)],
                  nearLeg: [pt(79.7, 85.5), pt(80, 110)], farLeg: [pt(84, 76), pt(63, 64)]),
        period: 3)
    static let singleLegBridgeWeighted = singleLegBridge.with(.plate(0.05))

    /// Abducción tumbado de lado: la pierna de arriba sube recta, un poco hacia atrás.
    static let sideLyingAbduction: ExerciseFigure = {
        func lying(_ top: [CGPoint]) -> Pose {
            Pose(head: pt(150, 96), shoulder: pt(134, 100), hip: pt(88, 100),
                 nearArm: [pt(118, 95), pt(101, 97)], farArm: [pt(146, 106), pt(160, 104)],
                 nearLeg: top, farLeg: [pt(64, 104), pt(40, 108)])
        }
        return ExerciseFigure(start: lying([pt(64, 101), pt(40, 103)]),
                              end: lying([pt(66, 89), pt(44, 77)]), period: 3)
    }()
    static let sideLyingAbductionWeighted: ExerciseFigure = {
        var copy = sideLyingAbduction.with(.endOn(4))
        copy.propAtFeet = true
        return copy
    }()

    /// Pullover tumbado en el suelo, rodillas dobladas: la mancuerna va de detrás de la
    /// cabeza (casi tocando el suelo) a encima del pecho con los brazos casi estirados.
    static let floorPullover: ExerciseFigure = {
        func lying(_ arm: [CGPoint]) -> Pose {
            Pose(head: pt(144, 101), shoulder: pt(130, 104), hip: pt(103, 104),
                 nearArm: arm, farArm: arm.map { pt($0.x - 1, $0.y + 1) },
                 nearLeg: [pt(88, 84), pt(78, 110)], farLeg: [pt(87, 85), pt(76, 110)])
        }
        return ExerciseFigure(start: lying([pt(146.5, 100), pt(163, 97)]),
                              mid: lying([pt(142, 92), pt(154, 80)]),
                              end: lying([pt(131, 87), pt(132, 70)]),
                              prop: .dumbbellUpright, period: 4)
    }()

    /// Superman: boca abajo con los brazos al frente; pecho, brazos y piernas se
    /// despegan unos centímetros del suelo.
    static let superman = ExerciseFigure(
        start: Pose(head: pt(146, 102), shoulder: pt(130, 105), hip: pt(100, 106),
                    nearArm: [pt(152, 106), pt(172, 107)], farArm: [pt(151, 107), pt(171, 108)],
                    nearLeg: [pt(74, 107), pt(48, 108)], farLeg: [pt(73, 108), pt(47, 109)]),
        end: Pose(head: pt(146, 94), shoulder: pt(130, 99), hip: pt(100, 104),
                  nearArm: [pt(151, 95), pt(170, 91)], farArm: [pt(150, 96), pt(169, 92)],
                  nearLeg: [pt(74, 103), pt(49, 98)], farLeg: [pt(73, 104), pt(48, 99)]),
        period: 3)

    /// Crunch inverso: boca arriba, rodillas dobladas; las rodillas van al pecho y el
    /// culo se despega del suelo enrollando la pelvis.
    static let reverseCrunch = ExerciseFigure(
        start: Pose(head: pt(146, 101), shoulder: pt(130, 104), hip: pt(104, 104),
                    nearArm: [pt(114, 108), pt(97, 109)], farArm: [pt(113, 108), pt(96, 109)],
                    nearLeg: [pt(104, 79), pt(80, 79)], farLeg: [pt(103, 80), pt(79, 80)]),
        end: Pose(head: pt(146, 101), shoulder: pt(130, 104), hip: pt(101, 98),
                  nearArm: [pt(114, 108), pt(97, 109)], farArm: [pt(113, 108), pt(96, 109)],
                  nearLeg: [pt(118, 82), pt(96, 76)], farLeg: [pt(117, 83), pt(95, 77)]),
        period: 3)
    static let reverseCrunchWeighted: ExerciseFigure = {
        var copy = reverseCrunch.with(.dumbbell)
        copy.propAtFeet = true
        return copy
    }()

    /// Colgado de la barra: las rodillas suben al pecho y la pelvis se enrolla.
    static let hangingKneeRaise: ExerciseFigure = {
        func hang(_ hip: CGPoint, near: [CGPoint], far: [CGPoint]) -> Pose {
            Pose(head: pt(108, 30), shoulder: pt(100, 40), hip: hip,
                 nearArm: [pt(99, 26), pt(98, 12)], farArm: [pt(97, 26), pt(96, 12)],
                 nearLeg: near, farLeg: far)
        }
        return ExerciseFigure(
            start: hang(pt(100, 67), near: [pt(101, 89), pt(101, 109)], far: [pt(99, 89), pt(98, 109)]),
            mid: hang(pt(100, 66), near: [pt(116.7, 82.7), pt(114, 104)], far: [pt(115.7, 83.7), pt(113, 105)]),
            end: hang(pt(103, 62), near: [pt(126, 56), pt(122, 78)], far: [pt(125, 58), pt(121, 80)]),
            scenery: [[pt(86, 12), pt(112, 12)]], period: 3)
    }()
}

extension ExerciseFigure {
    // Peso muerto, vista lateral mirando a la derecha. Proporciones reales (las
    // piernas importan aquí): muslo 25, espinilla 24, tronco 27, brazo 34. La barra
    // sube en vertical sobre el medio del pie (x = 103); un disco de 45 cm mide r = 12.
    private static let deadliftLockout = Pose(
        head: pt(101, 20), shoulder: pt(100, 34), hip: pt(100, 61),
        nearArm: [pt(101.5, 51), pt(103, 68)], farArm: [pt(100.5, 51), pt(102, 68)],
        nearLeg: [pt(101, 86), pt(100, 110)], farLeg: [pt(99, 86), pt(97, 110)])

    /// Desde el suelo: cadera y hombros suben a la vez hasta pasar la rodilla y luego
    /// la cadera va hacia delante. Espalda recta todo el recorrido.
    static let deadlift = ExerciseFigure(
        start: Pose(head: pt(118, 59), shoulder: pt(106, 66), hip: pt(82, 79),
                    nearArm: [pt(104.5, 83), pt(103, 100)], farArm: [pt(103, 83), pt(102, 100)],
                    nearLeg: [pt(106, 87), pt(100, 110)], farLeg: [pt(104, 88), pt(97, 110)]),
        mid: Pose(head: pt(114, 41), shoulder: pt(104, 50), hip: pt(84, 68),
                  nearArm: [pt(103.5, 67), pt(103, 84)], farArm: [pt(102.5, 67), pt(102, 84)],
                  nearLeg: [pt(101, 86), pt(100, 110)], farLeg: [pt(99, 86), pt(97, 110)]),
        end: deadliftLockout,
        prop: .endOn(12), period: 4)

    /// Rumano: empieza arriba, la cadera va atrás con las rodillas casi quietas y la
    /// barra baja rozando las piernas hasta debajo de la rodilla.
    private static func romanian(_ prop: FigureProp) -> ExerciseFigure {
        ExerciseFigure(
            start: deadliftLockout,
            mid: Pose(head: pt(113, 35), shoulder: pt(104, 46), hip: pt(86.7, 66.7),
                      nearArm: [pt(103.5, 63), pt(103, 80)], farArm: [pt(102.5, 63), pt(102, 80)],
                      nearLeg: [pt(102, 86.5), pt(100, 110)], farLeg: [pt(100, 86.5), pt(97, 110)]),
            end: Pose(head: pt(117, 55), shoulder: pt(105, 62), hip: pt(81, 75),
                      nearArm: [pt(104, 79), pt(103, 96)], farArm: [pt(103, 79), pt(102, 96)],
                      nearLeg: [pt(103, 87), pt(100, 110)], farLeg: [pt(101, 87), pt(97, 110)]),
            prop: prop, period: 4.5)
    }
    static let romanianDeadlift = romanian(.endOn(12))
    static let romanianDeadliftDumbbells = romanian(.endOn(5))

    /// Sumo, de frente: pies muy abiertos, rodillas hacia fuera y manos por dentro.
    static let sumoDeadlift = ExerciseFigure(
        start: Pose(head: pt(100, 53), shoulder: pt(88, 66), hip: pt(92, 84),
                    nearArm: [pt(89, 83), pt(90, 100)], farArm: [pt(111, 83), pt(110, 100)],
                    nearLeg: [pt(74, 86), pt(72, 110)], farLeg: [pt(126, 86), pt(128, 110)],
                    farShoulder: pt(112, 66), farHip: pt(108, 84)),
        end: Pose(head: pt(100, 24), shoulder: pt(88, 38), hip: pt(92, 65.5),
                  nearArm: [pt(89, 55), pt(90, 72)], farArm: [pt(111, 55), pt(110, 72)],
                  nearLeg: [pt(82, 88), pt(72, 110)], farLeg: [pt(118, 88), pt(128, 110)],
                  farShoulder: pt(112, 38), farHip: pt(108, 65.5)),
        prop: .barbellFront, period: 4)

    /// Zancada de lado, mirando a la derecha. Al frente: el pie cercano da el paso
    /// adelante. Inversa: el pie del fondo da el paso atrás. Abajo, la espinilla de
    /// delante queda vertical y la rodilla de atrás, a un palmo del suelo.
    private static func lunge(forward: Bool, prop: FigureProp? = nil) -> ExerciseFigure {
        // Tronco recto con los brazos colgando sobre la cadera dada.
        func body(_ hip: CGPoint, near: [CGPoint], far: [CGPoint]) -> Pose {
            let x = hip.x, y = hip.y - 27
            return Pose(head: pt(x + 1, y - 14), shoulder: pt(x, y), hip: hip,
                        nearArm: [pt(x, y + 17), pt(x, y + 34)], farArm: [pt(x - 1, y + 17), pt(x - 1, y + 34)],
                        nearLeg: near, farLeg: far)
        }
        let x0: CGFloat = forward ? 82 : 130
        let stand = body(pt(x0, 61), near: [pt(x0 + 1, 86), pt(x0, 110)], far: [pt(x0 - 1, 86), pt(x0 - 2, 110)])
        let bottom = body(pt(105, 84), near: [pt(130, 86), pt(130, 110)], far: [pt(106, 109), pt(82, 107)])
        // A medio paso, con el pie que se mueve en el aire.
        let step = forward
            ? body(pt(93.5, 72.5), near: [pt(114, 85), pt(112, 105)], far: [pt(101.6, 96.2), pt(81, 108.5)])
            : body(pt(117.5, 72.5), near: [pt(137.7, 87.3), pt(130, 110)], far: [pt(110, 96), pt(89, 105)])
        return ExerciseFigure(start: stand, mid: step, end: bottom, prop: prop, period: 3.5)
    }
    static let lungeDumbbells = lunge(forward: true, prop: .dumbbell)
    static let reverseLunge = lunge(forward: false)
    static let reverseLungeWeighted = lunge(forward: false, prop: .dumbbell)

    /// Sentadilla sissy: de puntillas, las rodillas van adelante y abajo mientras
    /// rodilla, cadera, hombros y cabeza siguen en una línea recta que se inclina atrás.
    private static func sissy(weighted: Bool) -> ExerciseFigure {
        // `dir`: unidad de la rodilla hacia la cabeza.
        func pose(knee: CGPoint, dir: CGPoint) -> Pose {
            func along(_ p: CGPoint, _ d: CGFloat) -> CGPoint { pt(p.x + d * dir.x, p.y + d * dir.y) }
            let hip = along(knee, 25), shoulder = along(hip, 27)
            let front = pt(-dir.y, dir.x)   // hacia el pecho
            let arm: [CGPoint]
            if weighted {
                // Manos sobre el disco, en el pecho; codo por debajo.
                let chest = along(hip, 27 * 0.75)
                arm = [pt(shoulder.x + 17 * (0.5 * front.x - 0.866 * dir.x), shoulder.y + 17 * (0.5 * front.y - 0.866 * dir.y)),
                       pt(chest.x + 5.5 * front.x, chest.y + 5.5 * front.y)]
            } else {
                arm = [pt(shoulder.x + 17, shoulder.y), pt(shoulder.x + 34, shoulder.y)]   // al frente, para equilibrarse
            }
            return Pose(head: along(shoulder, 14), shoulder: shoulder, hip: hip,
                        nearArm: arm, farArm: arm.map { pt($0.x - 1, $0.y) },
                        nearLeg: [knee, pt(100, 110)], farLeg: [pt(knee.x - 2, knee.y), pt(98, 110)])
        }
        return ExerciseFigure(start: pose(knee: pt(101, 86), dir: pt(-0.04, -1)),
                              mid: pose(knee: pt(110.1, 88.3), dir: pt(-0.469, -0.883)),
                              end: pose(knee: pt(118, 94.6), dir: pt(-0.819, -0.574)),
                              prop: weighted ? .chestPlate(0.75) : nil, period: 4)
    }
    static let sissySquat = sissy(weighted: false)
    static let sissySquatWeighted = sissy(weighted: true)

    /// L-sit colgado: colgado con los brazos estirados, sube las piernas rectas hasta
    /// la horizontal y aguanta. Brazos y piernas algo más cortos para caber colgado.
    private static func hanging(weighted: Bool) -> ExerciseFigure {
        func hang(_ hip: CGPoint, near: [CGPoint], far: [CGPoint]) -> Pose {
            Pose(head: pt(108, 30), shoulder: pt(100, 40), hip: hip,
                 nearArm: [pt(99, 26), pt(98, 12)], farArm: [pt(97, 26), pt(96, 12)],
                 nearLeg: near, farLeg: far)
        }
        return ExerciseFigure(
            start: hang(pt(100, 67), near: [pt(101, 89), pt(101, 109)], far: [pt(99, 89), pt(98, 109)]),
            mid: hang(pt(99, 67), near: [pt(114.6, 82.6), pt(128.7, 96.7)], far: [pt(113.6, 84.6), pt(127.7, 98.7)]),
            end: hang(pt(98, 67), near: [pt(122, 68), pt(142, 67)], far: [pt(121, 70), pt(141, 69)]),
            prop: weighted ? .endOn(5) : nil, scenery: [[pt(86, 12), pt(112, 12)]],
            period: 4, holdsAtEnd: true, propAtFeet: true)
    }
    static let hangingLSit = hanging(weighted: false)
    static let hangingLSitWeighted = hanging(weighted: true)

    /// Sentadilla con barra, de lado. La barra va en los trapecios y baja en vertical
    /// sobre el medio del pie; abajo, la cadera llega a la altura de la rodilla.
    static let backSquat = ExerciseFigure(
        start: Pose(head: pt(100, 20), shoulder: pt(100, 34), hip: pt(100, 61),
                    nearArm: [pt(91, 44), pt(97, 36)], farArm: [pt(90, 44), pt(96, 36)],
                    nearLeg: [pt(100.8, 86), pt(100, 110)], farLeg: [pt(99.8, 86), pt(97, 110)]),
        mid: Pose(head: pt(105.8, 36.9), shoulder: pt(102.6, 50.6), hip: pt(87.7, 73.1),
                  nearArm: [pt(89.6, 54), pt(99, 50.6)], farArm: [pt(88.6, 54), pt(98, 50.6)],
                  nearLeg: [pt(108.2, 87.4), pt(100, 110)], farLeg: [pt(107.2, 87.4), pt(97, 110)]),
        end: Pose(head: pt(105.5, 55.6), shoulder: pt(102.6, 69.3), hip: pt(89.2, 92.8),
                  nearArm: [pt(89.8, 73.5), pt(99, 69.6)], farArm: [pt(88.8, 73.5), pt(98, 69.6)],
                  nearLeg: [pt(114.1, 90.6), pt(100, 110)], farLeg: [pt(113.1, 90.6), pt(97, 110)]),
        prop: .endOn(12), period: 4)

    /// Dominadas, de lado: de colgado con los brazos rectos hasta pasar la barbilla por
    /// encima de la barra, con las piernas recogidas. Brazos y piernas cortos, como el L-sit.
    private static func pullUp(_ prop: FigureProp?) -> ExerciseFigure {
        ExerciseFigure(
            start: Pose(head: pt(100.4, 40.1), shoulder: pt(98, 53.9), hip: pt(97.1, 80.9),
                        nearArm: [pt(99, 40), pt(100, 26)], farArm: [pt(98, 40), pt(99, 26)],
                        nearLeg: [pt(104.6, 101.6), pt(84.7, 99.9)], farLeg: [pt(103.6, 101.6), pt(85.7, 99.9)]),
            mid: Pose(head: pt(94, 30), shoulder: pt(94, 44), hip: pt(95.4, 71),
                      nearArm: [pt(106.8, 38.3), pt(100, 26)], farArm: [pt(105.8, 38.3), pt(99, 26)],
                      nearLeg: [pt(102.9, 91.6), pt(83, 89.9)], farLeg: [pt(101.9, 91.6), pt(84, 89.9)]),
            end: Pose(head: pt(89.1, 20.1), shoulder: pt(91, 34), hip: pt(94.8, 60.7),
                      nearArm: [pt(103.9, 39.4), pt(100, 26)], farArm: [pt(102.9, 39.4), pt(99, 26)],
                      nearLeg: [pt(102.3, 81.4), pt(82.4, 79.7)], farLeg: [pt(101.3, 81.4), pt(83.4, 79.7)]),
            prop: prop, scenery: [[pt(88, 26), pt(114, 26)]], period: 4)
    }
    static let pullUps = pullUp(nil)
    static let pullUpsWeighted = pullUp(.belt(8))

    /// Fondos, de lado: arriba con los brazos rectos; abajo el hombro baja hasta la
    /// altura del codo y el tronco se inclina hacia delante. Piernas recogidas atrás.
    private static func dip(_ prop: FigureProp?, scenery: [[CGPoint]]) -> ExerciseFigure {
        ExerciseFigure(
            start: Pose(head: pt(100.9, 20.4), shoulder: pt(98, 34.1), hip: pt(94.2, 60.8),
                        nearArm: [pt(99, 48), pt(100, 62)], farArm: [pt(98, 48), pt(99, 62)],
                        nearLeg: [pt(99.9, 82.1), pt(80, 80.4)], farLeg: [pt(98.9, 82.1), pt(81, 80.4)]),
            mid: Pose(head: pt(109.2, 29), shoulder: pt(104, 42), hip: pt(93.9, 67),
                      nearArm: [pt(92.6, 50.1), pt(100, 62)], farArm: [pt(91.6, 50.1), pt(99, 62)],
                      nearLeg: [pt(95.8, 89), pt(75.9, 87.3)], farLeg: [pt(94.8, 89), pt(76.9, 87.3)]),
            end: Pose(head: pt(116, 38.4), shoulder: pt(109, 50.5), hip: pt(93.5, 72.6),
                      nearArm: [pt(95.1, 48.9), pt(100, 62)], farArm: [pt(94.1, 48.9), pt(99, 62)],
                      nearLeg: [pt(91.6, 94.5), pt(71.7, 92.8)], farLeg: [pt(90.6, 94.5), pt(72.7, 92.8)]),
            prop: prop, scenery: scenery, period: 3.5)
    }
    private static let parallelBars: [[CGPoint]] = [[pt(66, 64), pt(130, 64)], [pt(72, 64), pt(72, 112)], [pt(124, 64), pt(124, 112)]]
    // Cinta colgando del techo y la anilla bajo la mano.
    private static let ring: [[CGPoint]] = [[pt(100, 10), pt(100, 56)],
                                            (0...12).map { i in pt(100 + 5 * cos(CGFloat(i) * .pi / 6), 61 + 5 * sin(CGFloat(i) * .pi / 6)) }]
    static let parallelBarDips = dip(nil, scenery: parallelBars)
    static let parallelBarDipsWeighted = dip(.belt(8), scenery: parallelBars)
    static let ringDips = dip(nil, scenery: ring)

    /// Fondos en banco: manos en el borde, talones en el suelo. Los codos van atrás
    /// hasta unos 90 grados con la espalda pegada al banco.
    private static func benchDip(_ prop: FigureProp?) -> ExerciseFigure {
        ExerciseFigure(
            start: Pose(head: pt(98.9, 36.4), shoulder: pt(96.5, 50.2), hip: pt(101.2, 76.8),
                        nearArm: [pt(94.8, 67.1), pt(93, 84)], farArm: [pt(93.8, 67.1), pt(92, 84)],
                        nearLeg: [pt(123.8, 87.4), pt(132, 110)], farLeg: [pt(122.8, 87.4), pt(130, 110)]),
            mid: Pose(head: pt(100.4, 43.2), shoulder: pt(98, 57), hip: pt(102.2, 83.7),
                      nearArm: [pt(85.6, 68.7), pt(93, 84)], farArm: [pt(84.6, 68.7), pt(92, 84)],
                      nearLeg: [pt(127.1, 86.5), pt(132, 110)], farLeg: [pt(126.1, 86.5), pt(130, 110)]),
            end: Pose(head: pt(101.4, 49.7), shoulder: pt(99, 63.5), hip: pt(102.8, 90.2),
                      nearArm: [pt(83.3, 70), pt(93, 84)], farArm: [pt(82.3, 70), pt(92, 84)],
                      nearLeg: [pt(127.5, 86.4), pt(132, 110)], farLeg: [pt(126.5, 86.4), pt(130, 110)]),
            prop: prop, scenery: [[pt(50, 86), pt(95, 86)], [pt(56, 86), pt(56, 112)], [pt(89, 86), pt(89, 112)]],
            period: 3.5)
    }
    static let benchDips = benchDip(nil)
    static let benchDipsWeighted = benchDip(.lapPlate)

    /// Figura de un ejercicio del banco precargado, si ya tiene una.
    static func forSeed(_ seedID: String?) -> ExerciseFigure? {
        switch seedID {
        case "peso-muerto-convencional": deadlift
        case "peso-muerto-rumano-barra": romanianDeadlift
        case "peso-muerto-rumano-mancuernas": romanianDeadliftDumbbells
        case "peso-muerto-sumo": sumoDeadlift
        case "zancadas-mancuernas": lungeDumbbells
        case "zancada-inversa": reverseLunge
        case "sentadilla-sissy": sissySquat
        case "l-sit-colgado": hangingLSit
        case "sentadilla-barra": backSquat
        case "dominadas-pronas", "dominadas-supinas", "dominadas-neutras", "dominadas-asistidas-banda": pullUps
        case "fondos-paralelas": parallelBarDips
        case "fondos-anillas": ringDips
        case "fondos-banco": benchDips
        case "rueda-abdominal": abWheel
        case "plancha": rkcPlank
        case "plancha-lateral": sidePlank
        case "dead-bug": deadBug
        case "gato-camello": catCamel
        case "curl-mancuernas-alterno": standingCurl
        case "curl-martillo": hammerCurl
        case "curl-concentrado": concentrationCurl
        case "elevaciones-laterales-mancuernas": lateralRaiseSeated
        case "pajaros-mancuernas": rearDeltSeated
        case "elevaciones-frontales": frontRaise
        case "remo-mancuerna-una-mano": oneArmRow
        case "flexiones": pushUp
        case "flexiones-declinadas": declinePushUp
        case "sentadilla-bulgara": bulgarianSplitSquat
        case "gemelos-de-pie": calfRaise
        case "elevacion-rodillas-colgado": hangingKneeRaise
        case "pullover-mancuerna": floorPullover
        case "superman": superman
        default: nil
        }
    }

    /// Versión con peso de un ejercicio corporal del banco: dibujo y cómo poner la carga.
    static func weightedForSeed(_ seedID: String?) -> PresetRoutine.Weighted? {
        switch seedID {
        case "zancada-inversa":
            PresetRoutine.Weighted(how: "Una mancuerna en cada mano, colgando a los lados con los brazos estirados. Si pierdes el equilibrio, quita peso.",
                                   figure: reverseLungeWeighted)
        case "sentadilla-sissy":
            PresetRoutine.Weighted(how: "Abraza un disco o una mancuerna contra el pecho. Si necesitas apoyo, sujeta el peso con un brazo y agárrate con el otro. Empieza con 2,5-5 kg: la rodilla ya va muy cargada.",
                                   figure: sissySquatWeighted)
        case "l-sit-colgado":
            PresetRoutine.Weighted(how: "Coge una mancuerna ligera entre los pies antes de colgarte, o usa tobilleras lastradas. Empieza con 2,5 kg: las piernas estiradas hacen mucha palanca.",
                                   figure: hangingLSitWeighted)
        case "dominadas-pronas", "dominadas-supinas", "dominadas-neutras":
            PresetRoutine.Weighted(how: "Cinturón de lastre con un disco colgando entre las piernas, o una mancuerna sujeta entre los pies. Añade peso cuando hagas 3 series de 8 limpias, empezando con 2,5-5 kg.",
                                   figure: pullUpsWeighted)
        case "fondos-paralelas":
            PresetRoutine.Weighted(how: "Cinturón de lastre con un disco colgando entre las piernas, o una mancuerna sujeta entre los pies. Añade peso cuando hagas 3 series de 10 limpias, empezando con 2,5-5 kg.",
                                   figure: parallelBarDipsWeighted)
        case "fondos-banco":
            PresetRoutine.Weighted(how: "Pon un disco sobre los muslos, cerca de la cadera. Si pesa mucho, que alguien te lo coloque. Empieza con 5 kg cuando hagas 3 series de 15.",
                                   figure: benchDipsWeighted)
        default: nil
        }
    }
}

/// Dibuja la figura animada entre sus dos posturas.
struct StickFigureView: View {
    let figure: ExerciseFigure
    /// Quieto en la postura final (miniaturas de las listas).
    var still = false
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    private var reduceMotion: Bool { still || systemReduceMotion }
    // Recorta el lienzo a y = 10…115: la cabeza más alta (de pie) está en y = 20.
    private static let top: CGFloat = 10
    private static let visibleHeight: CGFloat = 105

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { ctx in
            let phase = ctx.date.timeIntervalSinceReferenceDate / figure.period
            // Coseno: arranca y frena suave en cada extremo.
            let wave = reduceMotion ? 1 : CGFloat((1 - cos(phase * 2 * .pi)) / 2)
            // Con aguante llega antes al final y se queda ahí casi la mitad del ciclo.
            let t = figure.holdsAtEnd ? min(1, wave * 1.8) : wave
            Canvas { gc, size in
                draw(pose(at: t), in: &gc, size: size)
            }
        }
        .aspectRatio(200 / Self.visibleHeight, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private func pose(at t: CGFloat) -> Pose {
        guard let mid = figure.mid else { return figure.start.lerp(figure.end, t) }
        return t < 0.5 ? figure.start.lerp(mid, t * 2) : mid.lerp(figure.end, (t - 0.5) * 2)
    }

    private func draw(_ pose: Pose, in gc: inout GraphicsContext, size: CGSize) {
        let s = min(size.width / 200, size.height / Self.visibleHeight)
        let dx = (size.width - 200 * s) / 2
        func m(_ p: CGPoint) -> CGPoint { CGPoint(x: dx + p.x * s, y: (p.y - Self.top) * s) }
        let body = GraphicsContext.Shading.color(.appForeground)
        let faded = GraphicsContext.Shading.color(.appForeground.opacity(0.35))
        let stroke = StrokeStyle(lineWidth: 5 * s, lineCap: .round, lineJoin: .round)

        // Suelo
        var floor = Path()
        floor.move(to: m(pt(10, 112)))
        floor.addLine(to: m(pt(190, 112)))
        gc.stroke(floor, with: .color(.hairline), style: StrokeStyle(lineWidth: 2 * s, lineCap: .round))

        for line in figure.scenery {
            var path = Path()
            path.addLines(line.map(m))
            gc.stroke(path, with: .color(.mutedForeground.opacity(0.45)),
                      style: StrokeStyle(lineWidth: 3 * s, lineCap: .round, lineJoin: .round))
        }

        func limb(_ from: CGPoint, _ joints: [CGPoint], _ shade: GraphicsContext.Shading) {
            var path = Path()
            path.move(to: m(from))
            joints.forEach { path.addLine(to: m($0)) }
            gc.stroke(path, with: shade, style: stroke)
        }

        // Lado del fondo primero, para que el cercano quede encima.
        let front = pose.farShoulder != nil
        let farShoulder = pose.farShoulder ?? pose.shoulder
        let farHip = pose.farHip ?? pose.hip
        limb(farHip, pose.farLeg, front ? body : faded)
        limb(farShoulder, pose.farArm, front ? body : faded)

        func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
        let neckBase = front ? mid(pose.shoulder, farShoulder) : pose.shoulder
        var torso = Path()
        if front {
            // Clavículas, pelvis y columna entre sus puntos medios.
            torso.move(to: m(pose.shoulder)); torso.addLine(to: m(farShoulder))
            torso.move(to: m(pose.hip)); torso.addLine(to: m(farHip))
            torso.move(to: m(mid(pose.hip, farHip))); torso.addLine(to: m(neckBase))
        } else if let spine = pose.spine, figure.spineIsJoint {
            torso.move(to: m(pose.hip))
            torso.addLine(to: m(spine))
            torso.addLine(to: m(pose.shoulder))
        } else if let spine = pose.spine {
            // El control se dobla al doble para que la curva pase por `spine`.
            let control = CGPoint(x: 2 * spine.x - mid(pose.hip, pose.shoulder).x,
                                  y: 2 * spine.y - mid(pose.hip, pose.shoulder).y)
            torso.move(to: m(pose.hip))
            torso.addQuadCurve(to: m(pose.shoulder), control: m(control))
        } else {
            torso.move(to: m(pose.hip))
            torso.addLine(to: m(pose.shoulder))
        }
        gc.stroke(torso, with: body, style: StrokeStyle(lineWidth: 6 * s, lineCap: .round, lineJoin: .round))

        // Cuello y cabeza
        var neck = Path()
        neck.move(to: m(neckBase))
        neck.addLine(to: m(pose.head))
        gc.stroke(neck, with: body, style: stroke)
        let r = 8 * s
        let h = m(pose.head)
        gc.fill(Path(ellipseIn: CGRect(x: h.x - r, y: h.y - r, width: 2 * r, height: 2 * r)), with: body)

        limb(pose.hip, pose.nearLeg, body)
        limb(pose.shoulder, pose.nearArm, body)

        if let arrow = figure.arrow {
            let a = m(arrow.from), b = m(arrow.to)
            let angle = atan2(b.y - a.y, b.x - a.x)
            let head = 6 * s
            var shaft = Path()
            shaft.move(to: a)
            shaft.addLine(to: b)
            for side in [-1.0, 1.0] {
                shaft.move(to: b)
                shaft.addLine(to: CGPoint(x: b.x - head * cos(angle + side * .pi / 6),
                                          y: b.y - head * sin(angle + side * .pi / 6)))
            }
            gc.stroke(shaft, with: .color(.brand), style: StrokeStyle(lineWidth: 2.5 * s, lineCap: .round, lineJoin: .round))
        }

        guard let prop = figure.prop else { return }
        let onSegment: (a: CGPoint, b: CGPoint, k: CGFloat, front: Bool)? = switch prop {
        case .plate(let k): (pose.hip, pose.shoulder, k, false)
        case .chestPlate(let k): (pose.hip, pose.shoulder, k, true)
        case .lapPlate: pose.nearLeg.first.map { (pose.hip, $0, 0.55, false) }
        default: nil
        }
        if let onSegment {
            // Disco plano pegado al tronco (por la espalda o por el pecho) o encima del
            // muslo, girado con él.
            let (a, b, k) = (onSegment.a, onSegment.b, onSegment.k)
            let at = CGPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k)
            var layer = gc
            layer.translateBy(x: m(at).x, y: m(at).y)
            layer.rotate(by: .radians(atan2(b.y - a.y, b.x - a.x)))
            layer.fill(Path(roundedRect: CGRect(x: -11 * s, y: (onSegment.front ? 3 : -8) * s, width: 22 * s, height: 5 * s),
                            cornerRadius: 2 * s), with: .color(.brand))
            return
        }
        if case .belt(let radius) = prop {
            // Cadena desde la cadera y el disco colgando debajo, entre las piernas.
            let c = pt(pose.hip.x, pose.hip.y + 6 + radius)
            var chain = Path()
            chain.move(to: m(pose.hip))
            chain.addLine(to: m(pt(c.x, c.y - radius)))
            gc.stroke(chain, with: .color(.brand), lineWidth: 2 * s)
            drawHandProp(.endOn(radius), at: m(c), s: s, in: &gc)
            return
        }
        if case .barbellFront = prop, let l = pose.nearArm.last, let r = pose.farArm.last {
            // Barra de 2,2 m vista de frente: discos a 38 del centro, radio 12.
            let c = CGPoint(x: (l.x + r.x) / 2, y: (l.y + r.y) / 2)
            var bar = Path()
            bar.move(to: m(pt(c.x - 52, c.y)))
            bar.addLine(to: m(pt(c.x + 52, c.y)))
            gc.stroke(bar, with: .color(.brand), style: StrokeStyle(lineWidth: 3 * s, lineCap: .round))
            for x in [c.x - 38, c.x + 38] {
                let o = m(pt(x - 2.5, c.y - 12))
                gc.fill(Path(roundedRect: CGRect(x: o.x, y: o.y, width: 5 * s, height: 24 * s),
                             cornerRadius: 2 * s), with: .color(.brand))
            }
            return
        }
        let anchors = figure.propAtFeet ? [pose.nearLeg.last]
            : figure.propOnBothHands ? [pose.nearArm.last, pose.farArm.last] : [pose.nearArm.last]
        for point in anchors.compactMap({ $0 }) { drawHandProp(prop, at: m(point), s: s, in: &gc) }
    }

    private func drawHandProp(_ prop: FigureProp, at c: CGPoint, s: CGFloat, in gc: inout GraphicsContext) {
        switch prop {
        case .plate, .chestPlate, .barbellFront, .lapPlate, .belt: break
        case .endOn(let radius):
            // Translúcido: deja ver las piernas que tapa.
            let r = radius * s
            let disc = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
            gc.fill(disc, with: .color(.brand.opacity(0.18)))
            gc.stroke(disc, with: .color(.brand), lineWidth: 3 * s)
            gc.fill(Path(ellipseIn: CGRect(x: c.x - 2 * s, y: c.y - 2 * s, width: 4 * s, height: 4 * s)),
                    with: .color(.brand))
        case .wheel:
            let wr = 7 * s
            let wheel = Path(ellipseIn: CGRect(x: c.x - wr, y: c.y - wr, width: 2 * wr, height: 2 * wr))
            gc.stroke(wheel, with: .color(.brand), lineWidth: 3 * s)
        case .dumbbell:
            var bar = Path()
            bar.move(to: CGPoint(x: c.x - 9 * s, y: c.y + 3 * s))
            bar.addLine(to: CGPoint(x: c.x + 9 * s, y: c.y + 3 * s))
            gc.stroke(bar, with: .color(.brand), lineWidth: 3 * s)
            for x in [c.x - 9 * s, c.x + 9 * s] {
                gc.fill(Path(roundedRect: CGRect(x: x - 3 * s, y: c.y - 3 * s, width: 6 * s, height: 12 * s),
                             cornerRadius: 2 * s), with: .color(.brand))
            }
        case .dumbbellUpright:
            // Agarre neutro (martillo): la mancuerna de pie en la mano.
            var bar = Path()
            bar.move(to: CGPoint(x: c.x, y: c.y - 9 * s))
            bar.addLine(to: CGPoint(x: c.x, y: c.y + 9 * s))
            gc.stroke(bar, with: .color(.brand), lineWidth: 3 * s)
            for y in [c.y - 9 * s, c.y + 9 * s] {
                gc.fill(Path(roundedRect: CGRect(x: c.x - 6 * s, y: y - 3 * s, width: 12 * s, height: 6 * s),
                             cornerRadius: 2 * s), with: .color(.brand))
            }
        }
    }
}

#Preview {
    VStack {
        StickFigureView(figure: .abWheel)
        StickFigureView(figure: .catCamel)
        StickFigureView(figure: .suitcaseCarry)
    }
    .padding()
}
