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

/// Dibuja la figura animada entre sus dos posturas.
struct StickFigureView: View {
    let figure: ExerciseFigure
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
        if case .plate(let k) = prop {
            // Disco plano sobre el tronco, girado con él y apoyado por encima.
            let a = pose.hip, b = pose.shoulder
            let at = CGPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k)
            var layer = gc
            layer.translateBy(x: m(at).x, y: m(at).y)
            layer.rotate(by: .radians(atan2(b.y - a.y, b.x - a.x)))
            layer.fill(Path(roundedRect: CGRect(x: -11 * s, y: -8 * s, width: 22 * s, height: 5 * s),
                            cornerRadius: 2 * s), with: .color(.brand))
            return
        }
        let hands = figure.propOnBothHands ? [pose.nearArm.last, pose.farArm.last] : [pose.nearArm.last]
        for hand in hands.compactMap({ $0 }) { drawHandProp(prop, at: m(hand), s: s, in: &gc) }
    }

    private func drawHandProp(_ prop: FigureProp, at c: CGPoint, s: CGFloat, in gc: inout GraphicsContext) {
        switch prop {
        case .plate: break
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
