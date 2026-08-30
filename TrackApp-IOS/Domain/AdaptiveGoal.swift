//
//  AdaptiveGoal.swift
//  TrackApp-IOS
//
//  Objetivo por RITMO con auto-corrección (§6.4 evolucionado). En vez de derivar el
//  superávit de un "peso objetivo + fecha", fija un ritmo semanal saludable, pone
//  kcal = mantenimiento real + balance, y corrige según:
//    · el ritmo REAL observado (tendencia suave de peso) vs el objetivo, y
//    · la CINTURA (guardarraíl): si sube durante el superávit → ganas grasa → recorta.
//  Pensado para "ganar magro / bajar grasa": superávit modesto y vigilado.
//

import Foundation

struct GoalTarget {
    var kcal: Int
    var proteinG: Int
    var maintenanceKcal: Int
    var balanceKcal: Int              // superávit/déficit aplicado (base + correcciones)
    var mode: RecompMode
    var targetRateKgPerWeek: Double
    var observedRateKgPerWeek: Double?
    var waistTrimmed: Bool            // el guardarraíl de cintura recortó kcal
    /// La fecha objetivo pedía un ritmo fuera de la banda segura y se ha acotado.
    var dateCapped: Bool
    /// Semanas que costará al ritmo REALMENTE aplicado (nil en recomposición).
    var weeksNeeded: Double?
    var reason: String                // explicación legible del ajuste
    var fiberG: Int                   // objetivo de fibra del día

    /// Balance como % del mantenimiento (superávit + / déficit −).
    var surplusPct: Double {
        guard maintenanceKcal > 0 else { return 0 }
        return Double(balanceKcal) / Double(maintenanceKcal) * 100
    }
}

enum AdaptiveGoal {
    static let kcalPerKg = 7700.0
    static let leanGainPct = 0.003     // ~0,3 %/sem: ganancia magra minimizando grasa
    static let cutPct = 0.006          // ~0,6 %/sem
    // Banda dentro de la que puede moverse el ritmo cuando hay fecha objetivo.
    // Por encima del techo se deja de ganar magro y se empieza a ganar grasa.
    static let maxGainPct = 0.005      // 0,5 %/sem
    static let minGainKgPerWeek = 0.05
    static let maxCutKgPerWeek = 0.70
    static let minCutKgPerWeek = 0.20
    static let secondsPerWeek = 604_800.0
    static let maxCorrectionKcal = 150.0
    static let waistTrimKcal = 120.0
    static let waistThresholdCmPerWeek = 0.3
    static let maxCleanSurplusPct = 0.15   // tope de superávit para ganancia limpia
    static let minKcal = 1400

    private static func fmtRate(_ x: Double) -> String {
        String(format: "%+.2f", (x * 100).rounded() / 100)
    }
    private static func fmt1(_ x: Double) -> String {
        String(format: "%.1f", (x * 10).rounded() / 10)
    }

    /// - observedRateKgPerWeek: ritmo real (pendiente suave × 7); nil si aún no fiable.
    /// - waistCmPerWeek: tendencia de cintura (cm/sem); nil si aún no fiable.
    static func compute(maintenanceKcal: Int,
                        weightKg: Double,
                        workingFatPct: Double,
                        goalWeightKg: Double,
                        goalDate: Date? = nil,
                        observedRateKgPerWeek: Double?,
                        waistCmPerWeek: Double?,
                        now: Date = Date()) -> GoalTarget {
        // 2,0 g/kg de PESO CORPORAL (≈2,4 g/kg magra): la banda con evidencia para
        // recomposición es 1,6–2,2 g/kg peso (Morton 2018 BJSM; Helms IJSNEM);
        // 2,2 g/kg de masa magra (~117 g) se queda corto para ganar magro bajando grasa.
        let proteinG = Int((weightKg * 2.0).rounded())

        let delta = goalWeightKg - weightKg
        let mode: RecompMode = delta > 0.5 ? .bulk : (delta < -0.5 ? .cut : .recomp)

        // Ritmo objetivo (kg/sem). Por defecto, el saludable de cada dirección;
        // si hay fecha, el que esa fecha exige, acotado a la banda segura — una
        // fecha agresiva no puede convertir una ganancia magra en engorde.
        var targetRate: Double
        switch mode {
        case .bulk:  targetRate = min(0.40, max(0.10, weightKg * leanGainPct))
        case .cut:   targetRate = -min(maxCutKgPerWeek, max(0.30, weightKg * cutPct))
        case .recomp: targetRate = 0
        }

        var dateCapped = false
        var reasons: [String] = []
        if let goalDate, mode != .recomp {
            let weeks = max(0.5, goalDate.timeIntervalSince(now) / secondsPerWeek)
            let required = abs(delta) / weeks
            let ceiling = mode == .bulk ? weightKg * maxGainPct : maxCutKgPerWeek
            let floor = mode == .bulk ? minGainKgPerWeek : minCutKgPerWeek
            let applied = min(ceiling, max(floor, required))
            if required > ceiling + 0.001 { dateCapped = true }
            targetRate = delta > 0 ? applied : -applied
        }
        let weeksNeeded: Double? = mode == .recomp || targetRate == 0
            ? nil : abs(delta) / abs(targetRate)
        if dateCapped, let weeksNeeded {
            reasons.append("tu fecha pedía más ritmo del saludable; al máximo seguro (\(fmt1(abs(targetRate))) kg/sem) son ~\(Int(weeksNeeded.rounded())) semanas")
        }

        var balance = targetRate * kcalPerKg / 7

        // Corrección por ritmo REAL observado (gentil, ±150 kcal).
        if let obs = observedRateKgPerWeek, mode != .recomp {
            let errorKg = targetRate - obs   // >0 → hacen falta más kcal para el ritmo objetivo
            let corr = max(-maxCorrectionKcal, min(maxCorrectionKcal, errorKg * kcalPerKg / 7))
            balance += corr
            if abs(corr) >= 20 {
                // El sentido depende del modo: en bulk corr>0 = ganas más lento;
                // en cut corr>0 = pierdes más rápido de la cuenta (hay que frenar).
                let dir: String = switch mode {
                case .bulk: corr > 0 ? "ganas más lento de lo previsto" : "ganas más rápido de lo previsto"
                case .cut:  corr > 0 ? "pierdes más rápido de lo previsto" : "pierdes más lento de lo previsto"
                case .recomp: ""
                }
                let sign = corr > 0 ? "+" : ""
                reasons.append("\(dir) (\(fmtRate(obs)) vs \(fmtRate(targetRate)) kg/sem): \(sign)\(Int(corr.rounded())) kcal")
            }
        }

        // Guardarraíl de cintura (solo en superávit): si sube, recorta y avisa.
        var waistTrimmed = false
        if mode == .bulk, let waist = waistCmPerWeek, waist > waistThresholdCmPerWeek {
            balance -= waistTrimKcal
            waistTrimmed = true
            reasons.append("tu cintura sube \(fmt1(waist)) cm/sem (posible grasa): −\(Int(waistTrimKcal)) kcal")
        }

        // Tope de ganancia limpia: el superávit no supera el 15% del mantenimiento.
        // Y suelo en mantenimiento: durante una fase de ganancia, las correcciones
        // (ritmo/cintura) pueden frenar hasta 0, pero nunca poner en déficit.
        if mode == .bulk {
            let cap = Double(maintenanceKcal) * maxCleanSurplusPct
            if balance > cap {
                balance = cap
                reasons.append("limitado al +\(Int(maxCleanSurplusPct * 100))% sobre tu mantenimiento (ganancia limpia)")
            }
            if balance < 0 {
                balance = 0
                reasons.append("frenado en mantenimiento (en fase de ganancia no bajamos de ahí)")
            }
        }

        let kcal = max(minKcal, Int((Double(maintenanceKcal) + balance).rounded()))

        let head: String
        switch mode {
        case .bulk:
            head = balance <= 0
                ? "Pausa en mantenimiento: tus señales (ritmo/cintura) piden frenar el superávit esta semana."
                : "Superávit para ganar ~\(fmt1(targetRate)) kg/sem de forma magra."
        case .cut:   head = "Déficit para perder ~\(fmt1(-targetRate)) kg/sem preservando músculo."
        case .recomp: head = "Mantenimiento con proteína alta (recomposición)."
        }
        let tail = reasons.isEmpty ? "" : " Ajuste: " + reasons.joined(separator: "; ") + "."

        return GoalTarget(
            kcal: kcal,
            proteinG: proteinG,
            maintenanceKcal: maintenanceKcal,
            balanceKcal: Int(balance.rounded()),
            mode: mode,
            targetRateKgPerWeek: (targetRate * 100).rounded() / 100,
            observedRateKgPerWeek: observedRateKgPerWeek,
            waistTrimmed: waistTrimmed,
            dateCapped: dateCapped,
            weeksNeeded: weeksNeeded,
            reason: head + tail,
            fiberG: NutritionTargets.fiber(forKcal: kcal)
        )
    }
}
