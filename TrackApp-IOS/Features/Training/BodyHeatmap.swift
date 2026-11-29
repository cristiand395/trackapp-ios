//
//  BodyHeatmap.swift
//  TrackApp-IOS
//
//  Mapa corporal (delante y detrás) con las series de la semana de cada grupo
//  frente a su rango: morado en rango, ámbar por debajo, rojo por encima, gris sin
//  trabajar. Dibujo de MuscleMap (Melih Colpan, licencia MIT). Tocar un músculo
//  dice sus series.
//

import MuscleMap
import SwiftUI

struct BodyHeatmap: View {
    let rows: [WeeklyMuscleVolume.GroupRow]
    @State private var picked: WeeklyMuscleVolume.GroupRow?

    /// Zonas del dibujo de cada grupo. Los deltoides anterior y posterior van
    /// después del lateral para que sus zonas se pinten encima.
    static func regions(_ groupID: String) -> [MuscleMap.Muscle] {
        switch groupID {
        case "pecho": [.chest]
        case "dorsal": [.upperBack]
        case "espaldaAlta": [.rhomboids, .lowerTrapezius]
        case "deltLat": [.deltoids]
        case "deltAnt": [.frontDeltoid]
        case "deltPost": [.rearDeltoid]
        case "biceps": [.biceps]
        case "triceps": [.triceps]
        case "cuadriceps": [.quadriceps]
        case "isquios": [.hamstring]
        case "gluteos": [.gluteal]
        case "gemelos": [.calves]
        case "abdominales": [.abs, .obliques]
        default: []
        }
    }

    static func color(_ row: WeeklyMuscleVolume.GroupRow) -> Color? {
        guard row.sets > 0 else { return nil }
        switch row.status {
        case .below: return Color.carbs
        case .inRange: return Color.protein
        case .above: return Color.destructive
        }
    }

    private var ordered: [WeeklyMuscleVolume.GroupRow] {
        let late: Set<String> = ["deltAnt", "deltPost"]
        return rows.filter { !late.contains($0.id) } + rows.filter { late.contains($0.id) }
    }

    private func body(_ side: MuscleMap.BodySide) -> BodyView {
        ordered.reduce(BodyView(gender: .male, side: side)) { view, row in
            guard let color = Self.color(row) else { return view }
            let opacity = row.status == .below ? 0.35 + 0.55 * min(1, row.sets / row.group.range.lowerBound) : 0.9
            return view.highlight(Self.regions(row.id), color: color, opacity: opacity)
        }
        .onMuscleSelected { muscle, _ in
            picked = rows.first { Self.regions($0.id).contains(muscle) }
        }
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                body(.front)
                body(.back)
            }
            .frame(height: 230)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(rows.map { "\($0.group.name) \(Fmt.decimal($0.sets)) series" }.joined(separator: ", "))
            if let picked {
                Text("\(picked.group.name): \(Fmt.decimal(picked.sets)) series esta semana (rango \(Int(picked.group.range.lowerBound))–\(Int(picked.group.range.upperBound)))")
                    .font(.body(13, weight: .medium)).foregroundStyle(Color.appForeground)
            }
            HStack(spacing: 12) {
                legend(Color.protein, "En rango")
                legend(Color.carbs, "Por debajo")
                legend(Color.destructive, "Por encima")
            }
            .font(.body(11)).foregroundStyle(Color.mutedForeground)
        }
    }

    private func legend(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text)
        }
    }
}
