//
//  AdaptiveGoal.swift
//  TrackApp-IOS
//
//  Objetivo por RITMO (§6.4 evolucionado). Fija un ritmo semanal saludable y pone
//  kcal = mantenimiento real + balance. El ritmo observado ya forma parte del
//  mantenimiento adaptativo; volver a aplicarlo aquí duplicaría la corrección.
//  La CINTURA actúa como guardarraíl si sube durante el superávit.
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
    static let waistTrimKcal = 120.0
    static let waistThresholdCmPerWeek = 0.3
    static let maxCleanSurplusPct = 0.15   // tope de superávit para ganancia limpia
    static let minKcal = 1400

    /// Ritmo semanal por defecto del motor para cada dirección (kg/sem, siempre
    /// positivo). El mismo que aplica `compute` sin fecha objetivo.
    static func defaultRateKgPerWeek(weightKg: Double, delta: Double) -> Double {
        if delta > 0.5 { return min(0.40, max(0.10, weightKg * leanGainPct)) }
        if delta < -0.5 { return min(maxCutKgPerWeek, max(0.30, weightKg * cutPct)) }
        return 0
    }

    /// Fecha "óptima" para el peso objetivo AL RITMO QUE EL MOTOR APLICA. Antes
    /// salía de la calculadora heredada (0,5 %/sem, déficit 750): enseñaba fechas
    /// incompatibles con las kcal de este motor.
    static func optimalGoalDate(weightKg: Double, targetWeightKg: Double, now: Date) -> Date {
        let delta = targetWeightKg - weightKg
        let rate = defaultRateKgPerWeek(weightKg: weightKg, delta: delta)
        guard rate > 0 else { return now }
        let days = Int((abs(delta) / rate * 7).rounded(.up))
        return Calendar.current.date(byAdding: .day, value: days, to: now) ?? now
    }

    /// Un decimal con coma, como el resto de la app ("0,2"). Sin Fmt: Domain se
    /// compila suelto en los scripts de verificación.
    nonisolated static func fmt1(_ x: Double) -> String {
        String(format: "%.1f", (x * 10).rounded() / 10).replacingOccurrences(of: ".", with: ",")
    }

    /// - waistCmPerWeek: tendencia de cintura (cm/sem); nil si aún no fiable.
    static func compute(maintenanceKcal: Int,
                        weightKg: Double,
                        goalWeightKg: Double,
                        goalDate: Date? = nil,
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
        case .bulk:  targetRate = defaultRateKgPerWeek(weightKg: weightKg, delta: delta)
        case .cut:   targetRate = -defaultRateKgPerWeek(weightKg: weightKg, delta: delta)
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
            waistTrimmed: waistTrimmed,
            dateCapped: dateCapped,
            weeksNeeded: weeksNeeded,
            reason: head + tail,
            fiberG: NutritionTargets.fiber(forKcal: kcal)
        )
    }
}

extension AdaptiveGoal {
    /// El cálculo entero con los datos de hoy: último pesaje, %grasa (BIA + Navy),
    /// tendencia de cintura, mantenimiento validado y objetivo por ritmo. Lo usan
    /// Hoy, Ajustes, la actualización semanal, la exportación y
    /// tools/replay-goal.sh: cambiarlo aquí lo cambia en todos. nil sin pesaje,
    /// sin %grasa o sin mantenimiento fiable.
    static func current(weighIns: [WeighIn], waistSamples: [WaistSample],
                        kcalByDay: [String: Int], healthTDEE: Int?, stepsByDay: [String: Int],
                        neckCm: Double?, heightCm: Double?, goalWeightKg: Double?, goalDate: Date?,
                        now: Date = Date()) -> (maintenance: MaintenanceResolution, target: GoalTarget)? {
        guard let latest = weighIns.max(by: { $0.date < $1.date }) else { return nil }
        let navy = BodyFat.navyMale(waistCm: waistSamples.max(by: { $0.date < $1.date })?.cm,
                                    neckCm: neckCm, heightCm: heightCm)
        let waistPerWeek = WaistTrendMath.enginePerWeek(samples: waistSamples, now: now)
        guard let fat = BodyFat.blended(bia: latest.bodyFatPct, navy: navy),
              let m = MaintenanceResolver.resolve(
                  weightKg: latest.weightKg, fatPct: fat, kcalByDay: kcalByDay, weighIns: weighIns,
                  healthTDEE: healthTDEE, waistCmPerWeek: waistPerWeek, stepsByDay: stepsByDay, now: now)
        else { return nil }
        let t = compute(maintenanceKcal: m.kcal, weightKg: latest.weightKg,
                        goalWeightKg: goalWeightKg ?? latest.weightKg, goalDate: goalDate,
                        waistCmPerWeek: waistPerWeek, now: now)
        return (m, t)
    }
}
