//
//  ExerciseMuscleMap.swift
//  TrackApp-IOS
//
//  Músculos que trabaja un ejercicio: cuerpo por delante y por detrás (dibujo de
//  MuscleMap, licencia MIT) con más color cuanto mayor es su %, y la lista al lado.
//

import MuscleMap
import SwiftUI

struct ExerciseMuscleMap: View {
    let shares: [MuscleShare]

    private static let base = Color.dynamic(light: Color(hex: 0xd1d1d6), dark: Color(hex: 0x48484a))

    private static func zone(_ muscle: Muscle) -> [MuscleMap.Muscle] {
        switch muscle {
        case .pechoSuperior: [.upperChest]
        case .pechoMedio: [.chest]
        case .pechoInferior: [.lowerChest]
        case .deltoideAnterior: [.frontDeltoid]
        case .deltoideLateral: [.deltoids]
        case .deltoidePosterior: [.rearDeltoid]
        case .trapecioSuperior: [.upperTrapezius]
        case .trapecioMedio: [.rhomboids, .lowerTrapezius]
        case .dorsal: [.upperBack]
        case .erectores: [.lowerBack]
        case .biceps, .braquial: [.biceps]   // el braquial queda debajo: no tiene zona propia
        case .triceps: [.triceps]
        case .antebrazo: [.forearm]
        case .rectoAbdominal: [.abs]
        case .oblicuos: [.obliques]
        case .gluteoMayor, .gluteoMedio: [.gluteal]
        case .aductores: [.adductors]
        case .cuadriceps: [.quadriceps]
        case .isquios: [.hamstring]
        case .gemelos: [.calves]
        case .tibial: [.tibialis]
        case .cuello: [.neck]
        }
    }

    /// Color opaco: con transparencia, las zonas superpuestas del dibujo brillan de más.
    private func color(_ pct: Int) -> Color {
        let top = Double(max(1, shares.map(\.pct).max() ?? 1))
        return Self.base.mix(with: .brand, by: 0.3 + 0.7 * Double(pct) / top)
    }

    private func body(_ side: MuscleMap.BodySide) -> some View {
        let style = BodyViewStyle(defaultFillColor: Self.base, headColor: Self.base, hairColor: .mutedForeground)
        // De menor a mayor: si dos músculos comparten zona, manda el que más trabaja.
        return shares.sorted { $0.pct < $1.pct }
            .reduce(BodyView(gender: .male, side: side, style: style)) { view, share in
                view.highlight(Self.zone(share.muscle), color: color(share.pct))
            }
            .showSubGroups()
    }

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 4) {
                body(.front)
                body(.back)
            }
            .frame(width: 150, height: 160)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 7) {
                ForEach(shares) { share in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Circle().fill(color(share.pct)).frame(width: 9, height: 9)
                        Text(share.muscle.label).font(.body(13)).foregroundStyle(Color.appForeground)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 2)
                        Text("\(share.pct) %").font(.body(13, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(Color.brandText).fixedSize()
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}
