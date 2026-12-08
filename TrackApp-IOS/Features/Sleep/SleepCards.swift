//
//  SleepCards.swift
//  TrackApp-IOS
//
//  Tarjetas de la pestaña Sueño: puntuación, fases, constantes nocturnas,
//  lo de antes de dormir, patrones entre noches y las dos últimas semanas.
//

import SwiftUI

// MARK: - Textos y colores comunes

enum SleepText {
    /// "7 h 12 min", "25 min", "1 h".
    static func long(_ minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        return h == 0 ? "\(m) min" : m == 0 ? "\(h) h" : "\(h) h \(m) min"
    }

    /// "1 h 27 m", "52 m": columnas estrechas.
    static func short(_ minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        return h == 0 ? "\(m) m" : "\(h) h \(m) m"
    }

    /// "23:41" desde minutos del día.
    static func clock(_ minuteOfDay: Int) -> String {
        String(format: "%02d:%02d", minuteOfDay / 60, minuteOfDay % 60)
    }
}

extension SleepScore.Zone {
    var label: String {
        switch self {
        case .excellent: "Excelente"
        case .good: "Buena"
        case .fair: "Regular"
        case .poor: "Mala"
        }
    }

    var headline: String {
        switch self {
        case .excellent: "Una noche excelente"
        case .good: "Una buena noche"
        case .fair: "Una noche regular"
        case .poor: "Una mala noche"
        }
    }

    var color: Color {
        switch self {
        case .excellent, .good: .protein
        case .fair: .carbs
        case .poor: .destructive
        }
    }
}

extension SleepVerdict {
    var label: String {
        switch self {
        case .favor: "A favor"
        case .neutral: "Neutro"
        case .against: "En contra"
        }
    }

    var color: Color {
        switch self {
        case .favor: .protein
        case .neutral: .mutedForeground
        case .against: .carbs
        }
    }
}

/// Título de tarjeta con un dato a la derecha ("Fases · 4 despertares").
private struct SleepCardHead<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.body(15, weight: .semibold))
                .foregroundStyle(Color.appForeground)
            Spacer(minLength: 8)
            trailing
                .font(.body(12))
                .foregroundStyle(Color.mutedForeground)
        }
        .padding(.bottom, 12)
    }
}

/// Nota al pie de una tarjeta; `muted` para las aclaraciones pequeñas.
private struct SleepNote: View {
    let text: String
    var muted = false

    var body: some View {
        Text(text)
            .font(.body(muted ? 11 : 13))
            .foregroundStyle(muted ? Color.mutedForeground : Color.appForeground)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 12)
    }
}

struct SleepEmptyBox: View {
    let title: String
    let subtitle: String

    var body: some View {
        DashedEmptyBox {
            VStack(spacing: 4) {
                Text(title)
                    .font(.body(14, weight: .medium))
                    .foregroundStyle(Color.appForeground)
                Text(subtitle)
                    .font(.body(12))
                    .foregroundStyle(Color.mutedForeground)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 16)
        }
    }
}

// MARK: - Puntuación

struct SleepScoreCard: View {
    let night: SleepNight
    let score: SleepScore
    /// Media de minutos dormidos de las 14 noches anteriores.
    let averageAsleep: Int?
    let onsetDeviation: Int?

    var body: some View {
        Card {
            VStack(spacing: 0) {
                HStack(spacing: 16) {
                    SleepScoreRing(score: score)
                        .frame(width: 128, height: 128)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("PUNTUACIÓN")
                            .font(.body(11, weight: .medium))
                            .tracking(0.6)
                            .foregroundStyle(Color.mutedForeground)
                        Text(score.zone.headline)
                            .font(.display(20))
                            .foregroundStyle(Color.appForeground)
                            .padding(.top, 2)
                            .padding(.bottom, 6)
                        Text(summary)
                            .font(.body(13))
                            .foregroundStyle(Color.mutedForeground)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                HStack(alignment: .top, spacing: 10) {
                    part("Duración", .sleepCore, score.duration, SleepScoring.durationMax)
                    part("Horario", .sleepREM, score.schedule, SleepScoring.scheduleMax)
                    part("Despertares", .sleepAwake, score.interruptions, SleepScoring.interruptionsMax)
                }
                .padding(.top, 12)
                .overlay(alignment: .top) { Rectangle().fill(Color.hairline).frame(height: 1) }
                .padding(.top, 14)
            }
        }
    }

    private var summary: String {
        var text = "\(SleepText.long(night.asleepMin)) dormido"
        if let average = averageAsleep {
            let diff = night.asleepMin - average
            text += abs(diff) < 5 ? ", en tu media" : ", \(SleepText.long(abs(diff))) \(diff > 0 ? "más" : "menos") que tu media"
        }
        text += "."
        if let deviation = onsetDeviation {
            text += abs(deviation) <= 15
                ? " Te acostaste a tu hora de siempre."
                : " Te acostaste \(SleepText.long(abs(deviation))) más \(deviation > 0 ? "tarde" : "pronto") de lo habitual."
        }
        return text
    }

    private func part(_ name: String, _ color: Color, _ got: Int?, _ max: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                Circle().fill(color).frame(width: 6, height: 6)
                Text(name)
            }
            .font(.body(11, weight: .medium))
            .foregroundStyle(Color.mutedForeground)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(got.map { "\($0)" } ?? Fmt.dash)
                    .font(.body(15, weight: .semibold))
                    .foregroundStyle(Color.appForeground)
                Text("/ \(max)")
                    .font(.body(12))
                    .foregroundStyle(Color.mutedForeground)
            }
            .monospacedDigit()
            .padding(.top, 3)
            .padding(.bottom, 5)
            AppProgressBar(fraction: Double(got ?? 0) / Double(max), color: color, height: 5)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Anillo en tres tramos (duración, horario, despertares) con hueco entre ellos.
/// Sin horario o sin despertares, los tramos que hay se reparten el anillo,
/// igual que la puntuación se reescala.
struct SleepScoreRing: View {
    let score: SleepScore

    var body: some View {
        let parts: [(got: Int, max: Int, color: Color)] = [
            (score.duration, SleepScoring.durationMax, .sleepCore),
            score.schedule.map { ($0, SleepScoring.scheduleMax, .sleepREM) },
            score.interruptions.map { ($0, SleepScoring.interruptionsMax, .sleepAwake) },
        ].compactMap { $0 }
        let available = Double(parts.reduce(0) { $0 + $1.max })
        let gap = parts.count > 1 ? 0.012 : 0

        ZStack {
            ZStack {
                ForEach(parts.indices, id: \.self) { i in
                    let start = Double(parts.prefix(i).reduce(0) { $0 + $1.max }) / available
                    let length = Double(parts[i].max) / available - gap
                    Circle()
                        .trim(from: start, to: start + length)
                        .stroke(Color.muted, lineWidth: 12)
                    Circle()
                        .trim(from: start, to: start + length * Double(parts[i].got) / Double(parts[i].max))
                        .stroke(parts[i].color, lineWidth: 12)
                }
            }
            .rotationEffect(.degrees(-90))
            .padding(6)   // radio 58 en 128 pt: el trazo de 12 llega justo al borde

            VStack(spacing: 2) {
                Text("\(score.total)")
                    .font(.display(36))
                    .foregroundStyle(Color.appForeground)
                    .monospacedDigit()
                Text(score.zone.label)
                    .font(.body(12, weight: .semibold))
                    .foregroundStyle(score.zone.color)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Puntuación \(score.total) de 100, \(score.zone.label.lowercased())")
    }
}

// MARK: - Fases

struct SleepStagesCard: View {
    let night: SleepNight
    /// Noches anteriores con fases (hasta 14) para las medias.
    let baseline: [SleepNight]

    private static let rows: [(stage: SleepStage, name: String, color: Color)] = [
        (.awake, "Despierto", .sleepAwake), (.rem, "REM", .sleepREM),
        (.core, "Ligero", .sleepCore), (.deep, "Profundo", .sleepDeep),
    ]

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 0) {
                SleepCardHead(title: "Fases") {
                    if let count = night.awakenings, let awake = night.awakeMin {
                        Text("\(count) \(count == 1 ? "despertar" : "despertares") · \(SleepText.long(awake))")
                    }
                }
                if night.hasStages {
                    let segments = night.segments.filter { $0.stage == .awake || $0.stage.isStaged }
                    SleepHypnogram(segments: segments)
                        .frame(height: 96)
                    axis(segments)
                        .padding(.top, 4)
                    stageList
                        .padding(.top, 12)
                } else {
                    Text("\(night.source) no registra fases esa noche: solo cuenta la duración.")
                        .font(.body(13))
                        .foregroundStyle(Color.mutedForeground)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func axis(_ segments: [SleepSegment]) -> some View {
        let start = segments.map(\.start).min() ?? night.sleepOnset
        let end = segments.map(\.end).max() ?? night.wakeTime
        let step = end.timeIntervalSince(start) / 4
        return HStack(spacing: 0) {
            ForEach(0..<5, id: \.self) { i in
                if i > 0 { Spacer(minLength: 0) }
                Text(Fmt.time(start.addingTimeInterval(step * Double(i))))
            }
        }
        .font(.body(10))
        .foregroundStyle(Color.mutedForeground)
        .monospacedDigit()
    }

    private var stageList: some View {
        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 7) {
            ForEach(Self.rows, id: \.name) { row in
                let tonight = minutes(row.stage, of: night)
                let previous = baseline.compactMap { minutes(row.stage, of: $0) }
                let average = previous.isEmpty ? nil : previous.reduce(0, +) / previous.count
                GridRow {
                    HStack(spacing: 7) {
                        RoundedRectangle(cornerRadius: 2).fill(row.color).frame(width: 8, height: 8)
                        Text(row.name)
                    }
                    .font(.body(13, weight: .semibold))
                    .foregroundStyle(row.color)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text(value(row.stage, tonight))
                        .font(.body(13, weight: .semibold))
                        .foregroundStyle(Color.appForeground)
                        .gridColumnAlignment(.trailing)
                    Text(average.map { "media \(SleepText.short($0))" } ?? "")
                        .font(.body(11))
                        .foregroundStyle(Color.mutedForeground)
                        .gridColumnAlignment(.trailing)
                }
                .monospacedDigit()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func minutes(_ stage: SleepStage, of night: SleepNight) -> Int? {
        switch stage {
        case .awake: night.awakeMin
        case .rem: night.remMin
        case .core: night.coreMin
        case .deep: night.deepMin
        default: nil
        }
    }

    private func value(_ stage: SleepStage, _ minutes: Int?) -> String {
        guard let minutes else { return Fmt.dash }
        guard stage != .awake, night.asleepMin > 0 else { return SleepText.short(minutes) }
        return "\(SleepText.short(minutes)) · \(Int((Double(minutes) / Double(night.asleepMin) * 100).rounded())) %"
    }
}

/// Hipnograma como en Salud: una fila por fase (despierto arriba, profundo abajo).
struct SleepHypnogram: View {
    let segments: [SleepSegment]

    var body: some View {
        GeometryReader { geo in
            let rowHeight = geo.size.height / 4
            let start = segments.map(\.start).min() ?? .now
            let total = max((segments.map(\.end).max() ?? start).timeIntervalSince(start), 1)
            ZStack(alignment: .topLeading) {
                ForEach(0..<4, id: \.self) { i in
                    Rectangle()
                        .fill(Color.hairline)
                        .frame(height: 1)
                        .offset(y: rowHeight * (Double(i) + 0.5))
                }
                ForEach(segments.indices, id: \.self) { i in
                    let s = segments[i]
                    if let row = Self.row(s.stage) {
                        let width = s.end.timeIntervalSince(s.start) / total * geo.size.width
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Self.color(s.stage))
                            .frame(width: max(width - 1, 1.5), height: rowHeight - 8)
                            .offset(x: s.start.timeIntervalSince(start) / total * geo.size.width + 0.5,
                                    y: Double(row) * rowHeight + 4)
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }

    private static func row(_ stage: SleepStage) -> Int? {
        switch stage {
        case .awake: 0
        case .rem: 1
        case .core: 2
        case .deep: 3
        default: nil
        }
    }

    private static func color(_ stage: SleepStage) -> Color {
        switch stage {
        case .awake: .sleepAwake
        case .rem: .sleepREM
        case .deep: .sleepDeep
        default: .sleepCore
        }
    }
}

// MARK: - Preparación y constantes

struct SleepVitalsCard: View {
    /// Solo la noche de hoy: la preparación habla de cómo llegas a hoy.
    let readiness: SleepReadiness?
    let hrv: SleepVital?
    let heartRate: SleepVital?
    let respiration: SleepVital?
    let wristTemp: SleepVital?

    var body: some View {
        if readiness != nil || [hrv, heartRate, respiration, wristTemp].contains(where: { $0 != nil }) {
            Card {
                VStack(alignment: .leading, spacing: 0) {
                    SleepCardHead(title: readiness == nil ? "Constantes de la noche" : "Preparación") {
                        if let readiness {
                            Pill(text: pillText(readiness.state), color: pillColor(readiness.state))
                        }
                    }
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                        metric("VFC nocturna", hrv, unit: "ms", places: 0, detail: hrvDetail)
                        metric("Pulso dormido", heartRate, unit: "lpm", places: 0, detail: heartRateDetail)
                        metric("Respiración", respiration, unit: "rpm", places: 1, detail: respirationDetail)
                        temperature
                    }
                    if let readiness {
                        SleepNote(text: note(readiness))
                    }
                }
            }
        }
    }

    private func metric(_ title: String, _ vital: SleepVital?, unit: String, places: Int,
                        detail: (SleepVital) -> (String, Color)) -> some View {
        let shown = vital.map(detail) ?? ("Sin dato esa noche", Color.mutedForeground)
        return box(title, value: vital.map { Fmt.decimal($0.value, places: places) } ?? Fmt.dash, unit: unit,
                   detail: shown.0, color: shown.1)
    }

    /// La temperatura de la muñeca solo dice algo frente a tu base: se muestra la diferencia.
    private var temperature: some View {
        guard let t = wristTemp else {
            return box("Temperatura muñeca", value: Fmt.dash, unit: "°C", detail: "Sin dato esa noche", color: .mutedForeground)
        }
        guard let delta = t.delta else {
            return box("Temperatura muñeca", value: Fmt.decimal(t.value), unit: "°C", detail: "Sin base aún", color: .mutedForeground)
        }
        let high = delta > SleepReadinessRules.temperatureUpC
        return box("Temperatura muñeca", value: Fmt.signed(delta), unit: "°C",
                   detail: high ? "Por encima de tu rango" : "En tu rango", color: high ? .carbs : .mutedForeground)
    }

    private func box(_ title: String, value: String, unit: String, detail: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.body(11, weight: .medium))
                .foregroundStyle(Color.mutedForeground)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.body(17, weight: .semibold))
                    .foregroundStyle(Color.appForeground)
                Text(unit)
                    .font(.body(11))
                    .foregroundStyle(Color.mutedForeground)
            }
            .monospacedDigit()
            .padding(.top, 2)
            Text(detail)
                .font(.body(11, weight: .semibold))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.top, 1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .background(Color.muted.opacity(0.7), in: .rect(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }

    private func pctText(_ pct: Double, above: String, below: String) -> String {
        "\(Fmt.signedInt(Int(pct.rounded()))) % \(pct > 0 ? above : below)"
    }

    private func hrvDetail(_ v: SleepVital) -> (String, Color) {
        guard let pct = v.pct else { return ("Sin base aún", .mutedForeground) }
        if pct >= 5 { return (pctText(pct, above: "sobre tu base", below: ""), .protein) }
        if pct <= -5 { return (pctText(pct, above: "", below: "bajo tu base"), .carbs) }
        return ("En tu rango", .mutedForeground)
    }

    private func heartRateDetail(_ v: SleepVital) -> (String, Color) {
        guard let delta = v.delta, let pct = v.pct else { return ("Sin base aún", .mutedForeground) }
        let beats = Int(delta.rounded())
        if beats == 0 { return ("En tu rango", .mutedForeground) }
        let color: Color = beats < 0 ? .protein : pct > RecoveryAnalytics.hrElevatedPct ? .carbs : .mutedForeground
        return ("\(Fmt.signedInt(beats)) lpm", color)
    }

    private func respirationDetail(_ v: SleepVital) -> (String, Color) {
        guard let pct = v.pct else { return ("Sin base aún", .mutedForeground) }
        return pct > SleepReadinessRules.respirationUpPct
            ? (pctText(pct, above: "sobre tu base", below: ""), .carbs)
            : ("En tu rango", .mutedForeground)
    }

    private func pillText(_ state: SleepReadiness.State) -> String {
        switch state {
        case .ready: "Lista para cargar"
        case .steady: "Con cautela"
        case .recover: "Toca recuperar"
        case .unknown: "Sin datos"
        }
    }

    private func pillColor(_ state: SleepReadiness.State) -> Color {
        switch state {
        case .ready: .protein
        case .steady: .carbs
        case .recover: .destructive
        case .unknown: .mutedForeground
        }
    }

    private func note(_ readiness: SleepReadiness) -> String {
        let reasons = readiness.reasons.map { reason -> String in
            switch reason {
            case .lowScore: "puntuación baja"
            case .shortNights: "dos noches cortas"
            case .hrvDown: "VFC por debajo de tu base"
            case .restingHRUp: "pulso en reposo alto"
            case .temperatureUp: "temperatura de la muñeca alta"
            case .respirationUp: "respiración más rápida"
            }
        }.joined(separator: ", ").capitalizedFirst
        switch readiness.state {
        case .ready: return "Sueño y recuperación en tu rango: entrena con normalidad y sigue la progresión."
        case .steady: return "\(reasons). Entrena, pero hoy sin buscar récords."
        case .recover: return "\(reasons). Mejor una sesión suave, movilidad o descanso."
        case .unknown: return "Faltan la noche de hoy o tu VFC y pulso para saber cómo llegas."
        }
    }
}

// MARK: - Antes de dormir

struct SleepFactorsCard: View {
    let bedtime: Date
    let factors: SleepFactors
    /// Para la duración y las series del entreno de ese día.
    let workouts: [Workout]

    private static let dayFormatter = Fmt.dateFormatter("EEEE d")

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 0) {
                SleepCardHead(title: "Antes de dormir") {
                    Text(Self.dayFormatter.string(from: bedtime).capitalizedFirst)
                }
                ForEach(rows.indices, id: \.self) { i in
                    row(rows[i])
                        .padding(.top, i == 0 ? 0 : 9)
                        .padding(.bottom, i == rows.count - 1 ? 0 : 9)
                        .overlay(alignment: .top) {
                            if i > 0 { Rectangle().fill(Color.hairline).frame(height: 1) }
                        }
                }
            }
        }
    }

    private struct Row {
        var icon: String
        var color: Color
        var title: String
        var subtitle: String
        var verdict: SleepVerdict?
    }

    private func before(_ minutes: Int) -> String { "\(SleepText.long(max(minutes, 0))) antes de acostarte" }

    private var rows: [Row] {
        var list: [Row] = []
        if let d = factors.dinner {
            list.append(Row(icon: "fork.knife", color: .protein, title: "Cena a las \(Fmt.time(d.time))",
                            subtitle: "\(before(d.gapMin)) · \(Fmt.int(d.kcal)) kcal · \(Fmt.grams(d.fatG)) g de grasa",
                            verdict: d.verdict))
        } else {
            list.append(Row(icon: "fork.knife", color: .protein, title: "Sin cena registrada",
                            subtitle: "Nada apuntado en las 8 h antes de acostarte"))
        }

        let lastDairy = factors.lastDairy.map { date -> String in
            bedtime.timeIntervalSince(date) < 6 * 86_400
                ? Fmt.dateFormatter("EEEE").string(from: date) : Fmt.shortDate(date)
        }
        if factors.dairy, let last = factors.lastDairy {
            list.append(Row(icon: "drop.fill", color: .protein, title: "Lácteos a las \(Fmt.time(last))",
                            subtitle: before(Int(bedtime.timeIntervalSince(last) / 60)), verdict: .neutral))
        } else {
            list.append(Row(icon: "drop.fill", color: .protein, title: "Sin lácteos",
                            subtitle: lastDairy.map { "Último lácteo: \($0)" } ?? "Sin lácteos en las últimas dos semanas",
                            verdict: .neutral))
        }

        if let c = factors.caffeine {
            list.append(Row(icon: "cup.and.saucer.fill", color: .carbs, title: "Café a las \(Fmt.time(c.time))",
                            subtitle: before(c.gapMin), verdict: c.verdict))
        } else {
            list.append(Row(icon: "cup.and.saucer.fill", color: .carbs, title: "Sin cafeína",
                            subtitle: "Nada con cafeína en las 16 h antes"))
        }

        if !factors.supplements.isEmpty {
            let names = factors.supplements.map(\.name).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
            let times = factors.supplements.map(\.time)
            let first = Fmt.time(times.min() ?? bedtime), last = Fmt.time(times.max() ?? bedtime)
            list.append(Row(icon: "pills.fill", color: .brand, title: names.joined(separator: ", "),
                            subtitle: first == last ? "Tomados a las \(first)" : "Tomados entre las \(first) y las \(last)",
                            verdict: .neutral))
        } else {
            list.append(Row(icon: "pills.fill", color: .brand, title: "Sin suplementos",
                            subtitle: "Ninguno cerca de la hora de dormir"))
        }

        if let w = factors.workout {
            let session = workouts.filter { $0.name == w.name && $0.date <= w.time && w.time.timeIntervalSince($0.date) < 16 * 3600 }
                .max { $0.date < $1.date }
            var detail = [String]()
            if let minutes = session?.durationMin { detail.append("\(minutes) min") }
            if let sets = session?.sets.filter({ !$0.isWarmup }).count, sets > 0 { detail.append("\(sets) series") }
            detail.append("terminaste \(before(w.gapMin))")
            list.append(Row(icon: "dumbbell.fill", color: .kcal,
                            title: session.map { "\(w.name) a las \(Fmt.time($0.date))" } ?? w.name,
                            subtitle: detail.joined(separator: " · "), verdict: w.verdict))
        } else {
            list.append(Row(icon: "dumbbell.fill", color: .kcal, title: "Sin entreno", subtitle: "Día de descanso"))
        }
        return list
    }

    private func row(_ row: Row) -> some View {
        HStack(spacing: 12) {
            Image(systemName: row.icon)
                .font(.body(17))
                .foregroundStyle(row.color)
                .frame(width: 36, height: 36)
                .background(row.color.opacity(0.12), in: .rect(cornerRadius: 11))
            VStack(alignment: .leading, spacing: 2) {
                Text(row.title)
                    .font(.body(14, weight: .semibold))
                    .foregroundStyle(Color.appForeground)
                    .lineLimit(1)
                Text(row.subtitle)
                    .font(.body(12))
                    .foregroundStyle(Color.mutedForeground)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let verdict = row.verdict {
                Pill(text: verdict.label, color: verdict.color)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Patrones

struct SleepPatternsCard: View {
    let patterns: [SleepPattern]
    /// Noches comparadas (con comidas apuntadas).
    let nights: Int

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 0) {
                SleepCardHead(title: "Lo que te funciona") {
                    Text("últimas \(nights) noches")
                }
                if patterns.isEmpty {
                    Text("Aún no hay noches con comidas apuntadas para comparar.")
                        .font(.body(13))
                        .foregroundStyle(Color.mutedForeground)
                } else {
                    let shown = Array(patterns.prefix(4))
                    ForEach(shown.indices, id: \.self) { i in
                        row(shown[i])
                            .padding(.top, i == 0 ? 0 : 10)
                            .padding(.bottom, i == shown.count - 1 ? 0 : 10)
                            .overlay(alignment: .top) {
                                if i > 0 { Rectangle().fill(Color.hairline).frame(height: 1) }
                            }
                    }
                }
                SleepNote(text: "Comparas tus propias noches, no una media de población. Es una correlación, no prueba la causa.",
                          muted: true)
            }
        }
    }

    private func row(_ p: SleepPattern) -> some View {
        let text = Self.text(p.kind)
        let color: Color = !p.isClear ? .mutedForeground : p.delta > 0 ? .protein : .carbs
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(text.title)
                    .foregroundStyle(Color.appForeground)
                Spacer(minLength: 0)
                Text(p.isClear ? "\(Fmt.signedInt(p.delta)) puntos" : "sin efecto claro")
                    .foregroundStyle(color)
                    .monospacedDigit()
                    .lineLimit(1)
            }
            .font(.body(14, weight: .semibold))
            if let subtitle = subtitle(p, noun: text.noun) {
                Text(subtitle)
                    .font(.body(12))
                    .foregroundStyle(Color.mutedForeground)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 3)
            }
            if p.enoughNights {
                Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 4) {
                    compare("\(text.with) · \(p.withCount)", p.withScore, p.isClear ? color : .mutedForeground)
                    compare("\(text.without) · \(p.withoutCount)", p.withoutScore, .mutedForeground)
                }
                .padding(.top, 7)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func compare(_ label: String, _ score: Double, _ color: Color) -> some View {
        GridRow {
            Text(label)
                .font(.body(11))
                .foregroundStyle(Color.mutedForeground)
                .frame(width: 64, alignment: .leading)
            AppProgressBar(fraction: score / 100, color: color, height: 6)
            Text("\(Int(score.rounded()))")
                .font(.body(11, weight: .semibold))
                .foregroundStyle(Color.appForeground)
                .monospacedDigit()
                .frame(width: 30, alignment: .trailing)
        }
    }

    private func subtitle(_ p: SleepPattern, noun: String) -> String? {
        let min = SleepPatternFinder.minNights
        if p.withCount < min {
            return "\(p.withCount) \(p.withCount == 1 ? "noche" : "noches") \(noun): hacen falta \(min) para comparar."
        }
        if p.withoutCount < min {
            return "Solo \(p.withoutCount) \(p.withoutCount == 1 ? "noche" : "noches") de las otras: hacen falta \(min) para comparar."
        }
        if !p.isClear { return "Puntuación parecida con y sin." }
        guard let deep = p.deepDiffMin else { return nil }
        return abs(deep) < 5 ? "El mismo sueño profundo." : "\(Fmt.signedInt(deep)) min de sueño profundo."
    }

    /// Título, etiquetas de los dos grupos y cómo nombrar las noches con el factor.
    static func text(_ kind: SleepPattern.Kind) -> (title: String, with: String, without: String, noun: String) {
        switch kind {
        case .earlyDinner: ("Cenar 3 h o más antes de acostarte", "≥ 3 h", "< 3 h", "cenando 3 h antes")
        case .bigDinner: ("Cenas de más de 900 kcal", "> 900", "resto", "con cenas de más de 900 kcal")
        case .dairy: ("Lácteos por la tarde o en la cena", "con", "sin", "con lácteos")
        case .caffeine: ("Café a menos de 8 h de acostarte", "< 8 h", "resto", "con café tarde")
        case .training: ("Entrenar ese día", "con", "sin", "con entreno")
        case .supplement(let name): ("\(name) antes de dormir", "con", "sin", "con \(name)")
        }
    }
}

// MARK: - Tendencia

struct SleepTrendCard: View {
    let nights: [SleepNight]
    /// Día elegido (YYYY-MM-DD): su barra va en el color de la marca.
    let selectedDay: String

    private static let days = 14
    private static let maxMin = 600.0
    private static let goalLow = 420.0
    private static let goalHigh = 540.0

    var body: some View {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        let dates = (0..<Self.days).reversed().compactMap { cal.date(byAdding: .day, value: -$0, to: today) }
        let byDay = Dictionary(nights.map { ($0.day, $0) }) { _, last in last }
        let window = dates.compactMap { byDay[DayKey.string($0)] }

        Card {
            VStack(alignment: .leading, spacing: 0) {
                SleepCardHead(title: "Últimas 2 semanas") { Text("objetivo 7–9 h") }
                if window.isEmpty {
                    Text("Sin noches en las últimas dos semanas.")
                        .font(.body(13))
                        .foregroundStyle(Color.mutedForeground)
                } else {
                    chart(dates.map { byDay[DayKey.string($0)] })
                        .frame(height: 120)
                    HStack {
                        Text(Fmt.shortDate(dates[0]))
                        Spacer()
                        Text(Fmt.shortDate(dates[dates.count / 2]))
                        Spacer()
                        Text(Fmt.shortDate(dates[dates.count - 1]))
                    }
                    .font(.body(10))
                    .foregroundStyle(Color.mutedForeground)
                    .padding(.top, 4)
                    stats(window)
                        .padding(.top, 12)
                    let short = window.filter { Double($0.asleepMin) < Self.goalLow }.count
                    SleepNote(text: short == 0
                              ? "Todas las noches por encima de 7 h: bien para el hambre y la recomposición."
                              : "Dormir menos de 7 h sube el hambre y frena la recomposición: \(short) de \(window.count) noches.",
                              muted: true)
                }
            }
        }
    }

    private func chart(_ bars: [SleepNight?]) -> some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let y = { (minutes: Double) in h - minutes / Self.maxMin * h }
            let barWidth = w / Double(bars.count)
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.protein.opacity(0.10))
                    .frame(width: w, height: y(Self.goalLow) - y(Self.goalHigh))
                    .offset(y: y(Self.goalHigh))
                Path { p in
                    p.move(to: CGPoint(x: 0, y: y(Self.goalLow)))
                    p.addLine(to: CGPoint(x: w, y: y(Self.goalLow)))
                }
                .stroke(Color.protein.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                ForEach(bars.indices, id: \.self) { i in
                    if let night = bars[i] {
                        let minutes = min(Double(night.asleepMin), Self.maxMin)
                        let color: Color = night.day == selectedDay ? .brand
                            : Double(night.asleepMin) < Self.goalLow ? .carbs : .sleepCore
                        RoundedRectangle(cornerRadius: 4)
                            .fill(color)
                            .frame(width: max(barWidth - 8, 2), height: h - y(minutes))
                            .offset(x: Double(i) * barWidth + 4, y: y(minutes))
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func stats(_ window: [SleepNight]) -> some View {
        let average = window.map(\.asleepMin).reduce(0, +) / window.count
        let bed = SleepScoring.meanClock(window.map(\.bedtime))
        let wake = SleepScoring.meanClock(window.map(\.wakeTime))
        return HStack(spacing: 8) {
            stat(SleepText.short(average), "media")
            stat(bed.map { SleepText.clock($0.minuteOfDay) } ?? Fmt.dash, "te acuestas ±\(bed?.spreadMin ?? 0) min")
            stat(wake.map { SleepText.clock($0.minuteOfDay) } ?? Fmt.dash, "te levantas")
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 0) {
            Text(value)
                .font(.body(15, weight: .semibold))
                .foregroundStyle(Color.appForeground)
                .monospacedDigit()
            Text(label)
                .font(.body(11))
                .foregroundStyle(Color.mutedForeground)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}
