import Foundation

@main
struct GoalMathRegression {
    static func main() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = calendar.date(from: DateComponents(
            year: 2026, month: 9, day: 9, hour: 12
        ))!

        func date(daysAgo: Int) -> Date {
            calendar.date(byAdding: .day, value: -daysAgo, to: now)!
        }
        func key(daysAgo: Int) -> String {
            let formatter = DateFormatter()
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd"
            return formatter.string(from: date(daysAgo: daysAgo))
        }
        func require(_ condition: @autoclosure () -> Bool, _ message: String) {
            guard condition() else {
                fputs("FAIL: \(message)\n", stderr)
                exit(1)
            }
        }

        // 11 días dispersos no pueden producir un supuesto "mantenimiento real".
        var incomplete: [String: Int] = [:]
        for offset in stride(from: 1, through: 21, by: 2) {
            incomplete[key(daysAgo: offset)] = 2_200
        }
        let longWeights = (1...22).map {
            WeighIn(date: date(daysAgo: 23 - $0), weightKg: 65, bodyFatPct: 17)
        }
        require(AdaptiveMaintenance.estimate(
            kcalByDay: incomplete, weighIns: longWeights, now: now
        ) == nil, "una cobertura 11/21 debe rechazarse")

        // El día actual parcial no entra en el promedio.
        var complete: [String: Int] = [:]
        for offset in 1...22 { complete[key(daysAgo: offset)] = 2_200 }
        complete[key(daysAgo: 0)] = 500
        let stableWeights = [22, 19, 16, 13, 10, 7, 1].map {
            WeighIn(date: date(daysAgo: $0), weightKg: 65.85, bodyFatPct: 17.1)
        }
        let stable = AdaptiveMaintenance.estimate(
            kcalByDay: complete, weighIns: stableWeights, now: now
        )
        require(stable?.avgIntakeKcal == 2_200, "hoy parcial alteró la ingesta media")
        require(stable?.maintenanceKcal == 2_200, "peso estable debe conservar la ingesta como mantenimiento")

        // Un día registrado a medias cuenta para la cobertura, pero no rebaja la
        // ingesta media; un día de comer algo menos (1.800 de 2.400) sí cuenta.
        var withPartials: [String: Int] = [:]
        for offset in 1...22 { withPartials[key(daysAgo: offset)] = 2_400 }
        withPartials[key(daysAgo: 5)] = 1_800
        withPartials[key(daysAgo: 8)] = 900
        withPartials[key(daysAgo: 12)] = 1_100
        withPartials[key(daysAgo: 17)] = 1_500
        let partial = AdaptiveMaintenance.estimate(
            kcalByDay: withPartials, weighIns: stableWeights, now: now
        )
        require(partial?.partialDaysIgnored == 3, "los tres días a medias deben ignorarse")
        require(partial?.loggedDays == 22 && partial?.completeness == 1,
                "los días a medias siguen contando para la cobertura")
        require(partial?.avgIntakeKcal == (18 * 2_400 + 1_800) / 19,
                "la ingesta media debe salir solo de los días completos")

        // Un pesaje bajo y aislado al principio de la ventana no puede inventar una
        // subida: con mínimos cuadrados esta serie plana daba +0,17 kg/sem.
        var flatIntake: [String: Int] = [:]
        for offset in 1...26 { flatIntake[key(daysAgo: offset)] = 2_500 }
        let leveragedWeights = [WeighIn(date: date(daysAgo: 26), weightKg: 65.7, bodyFatPct: 17),
                                WeighIn(date: date(daysAgo: 16), weightKg: 64.15, bodyFatPct: 17)]
            + (0..<13).map { i in
                WeighIn(date: date(daysAgo: 13 - i), weightKg: i % 2 == 0 ? 66.1 : 65.5, bodyFatPct: 17)
            }
        let leveraged = AdaptiveMaintenance.estimate(
            kcalByDay: flatIntake, weighIns: leveragedWeights, now: now)
        require(abs(leveraged?.weeklyRateRawKg ?? 1) < 0.05,
                "un pesaje atípico aislado no debe mover la tendencia")
        require(abs((leveraged?.maintenanceKcal ?? 0) - 2_500) <= 60,
                "con peso plano, el mantenimiento debe quedar cerca de la ingesta")

        // El ritmo objetivo se convierte una sola vez en balance energético.
        let target = AdaptiveGoal.compute(
            maintenanceKcal: 2_000, weightKg: 65.85, goalWeightKg: 70,
            waistCmPerWeek: nil, now: now)
        require(target.balanceKcal == 217, "el superávit esperado es 217 kcal, no 67")
        require(target.kcal == 2_217, "objetivo = mantenimiento + un único balance")
        require(target.kcal >= target.maintenanceKcal, "un objetivo de subida no puede quedar bajo mantenimiento")

        // Incluso con cobertura completa, un adaptativo inferior al BMR se descarta.
        let risingWeights = [22, 19, 16, 13, 10, 7, 1].map { offset in
            let chronologicalDays = Double(22 - offset)
            return WeighIn(date: date(daysAgo: offset),
                           weightKg: 65 + chronologicalDays * 0.11,
                           bodyFatPct: 17.1)
        }
        let latest = risingWeights.last!.weightKg
        let resolved = MaintenanceResolver.resolve(
            weightKg: latest, fatPct: 17.1,
            kcalByDay: complete, weighIns: risingWeights,
            healthTDEE: 1_900, now: now)
        require(resolved?.source == .healthKit, "un adaptativo bajo el BMR debe caer al respaldo de Salud")
        let healthFloor = Int((Double(resolved?.bmr ?? 0) * MaintenanceResolver.minPAL).rounded())
        require(resolved?.kcal == max(1_900, healthFloor), "el respaldo de Salud no se seleccionó")
        require((resolved?.kcal ?? 0) >= healthFloor, "el suelo fisiológico también rige para Salud")

        // Ganar peso con la cintura bajando es agua y masa magra, no superávit:
        // restarlo hundiría el mantenimiento y daría de comer por debajo del gasto.
        let gainingWeights = [22, 19, 16, 13, 10, 7, 1].map { offset in
            let chronologicalDays = Double(22 - offset)
            return WeighIn(date: date(daysAgo: offset),
                           weightKg: 64 + chronologicalDays * 0.085,
                           bodyFatPct: 17.1)
        }
        let waterGain = AdaptiveMaintenance.estimate(
            kcalByDay: complete, weighIns: gainingWeights,
            waistCmPerWeek: -0.34, now: now)
        require(waterGain?.nonFatGainIgnored == true,
                "una subida de peso con la cintura bajando debe marcarse como no-grasa")
        require(waterGain?.maintenanceKcal == 2_200,
                "con la cintura bajando, el mantenimiento no puede caer por debajo de la ingesta")

        let fatGain = AdaptiveMaintenance.estimate(
            kcalByDay: complete, weighIns: gainingWeights,
            waistCmPerWeek: 0.2, now: now)
        require((fatGain?.maintenanceKcal ?? 0) < 2_200,
                "si la cintura sube, la ganancia SÍ cuenta como superávit")

        // Un mantenimiento entre el BMR y el suelo fisiológico se acota, no se tira.
        let lowLean = RecommendationsMath.leanMass(weightKg: 65.85, fatPct: 17.1)
        let lowBmr = RecommendationsMath.bmr(leanMassKg: lowLean)
        let expectedFloor = Int((Double(lowBmr) * MaintenanceResolver.minPAL).rounded())
        var lowIntake: [String: Int] = [:]
        for offset in 1...22 { lowIntake[key(daysAgo: offset)] = 1_800 }
        let flatWeights = [22, 19, 16, 13, 10, 7, 1].map {
            WeighIn(date: date(daysAgo: $0), weightKg: 65.85, bodyFatPct: 17.1)
        }
        let floored = MaintenanceResolver.resolve(
            weightKg: 65.85, fatPct: 17.1,
            kcalByDay: lowIntake, weighIns: flatWeights,
            healthTDEE: 1_900, now: now)
        require(floored?.raisedToFloor == true, "1800 kcal está bajo el suelo y debe marcarse")
        require(floored?.kcal == expectedFloor,
                "el mantenimiento por debajo del suelo debe subirse a BMR x PAL mínimo")

        // La fecha "óptima" debe salir del ritmo que el motor aplica (0,3 %/sem),
        // no de la calculadora heredada (0,5 %/sem), que prometía fechas imposibles.
        let optimal = AdaptiveGoal.optimalGoalDate(weightKg: 65, targetWeightKg: 70, now: now)
        let optimalDays = calendar.dateComponents([.day], from: now, to: optimal).day ?? 0
        let expectedDays = Int((5.0 / (65 * AdaptiveGoal.leanGainPct) * 7).rounded(.up))
        require(optimalDays == expectedDays,
                "fecha óptima bulk 65→70 debe usar el ritmo del motor (\(expectedDays) días, no \(optimalDays))")
        require(AdaptiveGoal.optimalGoalDate(weightKg: 65, targetWeightKg: 65.2, now: now) == now,
                "en recomposición no hay fecha que estimar")

        // Pasar de ~5.000 a ~10.000 pasos: la media de 4 semanas aún no lo refleja,
        // así que el mantenimiento debe sumar la diferencia ya, no dentro de un mes.
        var stepJump: [String: Int] = [:]
        for offset in 1...28 { stepJump[key(daysAgo: offset)] = offset <= 7 ? 10_000 : 5_000 }
        let jumped = MaintenanceResolver.resolve(
            weightKg: 65.85, fatPct: 17.1,
            kcalByDay: complete, weighIns: stableWeights,
            healthTDEE: 1_900, stepsByDay: stepJump, now: now)
        let shift = jumped?.stepShift
        require(shift != nil, "un salto de 5.000 pasos debe corregir el mantenimiento")
        require((shift?.kcal ?? 0) > 100 && (shift?.kcal ?? 0) <= StepShift.maxAdjustKcal,
                "la corrección por pasos debe ser positiva y acotada")
        require(jumped?.kcal == 2_200 + (shift?.kcal ?? 0),
                "la corrección por pasos se suma al mantenimiento adaptativo")

        // Con el nuevo nivel ya dentro de toda la ventana la corrección se apaga.
        var steadySteps: [String: Int] = [:]
        for offset in 1...28 { steadySteps[key(daysAgo: offset)] = 10_000 }
        require(StepShift.adjustment(stepsByDay: steadySteps, windowStart: date(daysAgo: 22),
                                     weightKg: 65.85, now: now) == nil,
                "sin cambio de nivel no hay corrección")

        // Una semana con algo menos de pasos es ruido, no un cambio de rutina.
        var noisy = steadySteps
        for offset in 1...7 { noisy[key(daysAgo: offset)] = 9_400 }
        require(StepShift.adjustment(stepsByDay: noisy, windowStart: date(daysAgo: 22),
                                     weightKg: 65.85, now: now) == nil,
                "una diferencia menor de 1.000 pasos no mueve el objetivo")

        // Coherencia peso/grasa objetivo (65 kg, 17 % ≈ 54 kg de masa magra).
        require(GoalCoherence.check(weightKg: 65, fatPct: 17, goalWeightKg: 65, goalFatPct: 12) == nil,
                "recomposición al mismo peso con menos grasa es coherente")
        if case let .losesLean(_, minWeight)? = GoalCoherence.check(
            weightKg: 65, fatPct: 17, goalWeightKg: 58, goalFatPct: 12) {
            require(minWeight == 61.5, "peso mínimo sin perder magra a 12 % debe ser 61,5 kg, no \(minWeight)")
        } else {
            require(false, "58 kg al 12 % implica perder masa magra")
        }
        require({
            if case .leanGainInDeficit? = GoalCoherence.check(
                weightKg: 65, fatPct: 17, goalWeightKg: 63, goalFatPct: 10) { return true }
            return false
        }(), "bajar peso ganando magra debe avisar")
        require({
            if case .gainsFat? = GoalCoherence.check(
                weightKg: 65, fatPct: 17, goalWeightKg: 70, goalFatPct: 18) { return true }
            return false
        }(), "un volumen que sube la grasa debe avisar")
        require(GoalCoherence.check(weightKg: 65, fatPct: 17, goalWeightKg: 68, goalFatPct: 16) == nil,
                "un volumen limpio (más magra, misma grasa en kg) es coherente")

        // Registro a rachas: en 4 semanas no hay cobertura, pero 12 semanas con
        // ~50 días y 14 pesajes sostienen el mantenimiento con la ventana larga.
        var patchy: [String: Int] = [:]
        for offset in 1...84 where (offset > 28 && offset % 4 != 0) || (offset <= 28 && offset % 3 == 0) {
            patchy[key(daysAgo: offset)] = 2_400
        }
        let sparseWeights = stride(from: 82, through: 4, by: -6).map {
            WeighIn(date: date(daysAgo: $0), weightKg: 65.85, bodyFatPct: 17.1)
        }
        require(AdaptiveMaintenance.estimate(kcalByDay: patchy, weighIns: sparseWeights, now: now) == nil,
                "la ventana de 4 semanas no debe aceptar 9 días con comida")
        let longEstimate = AdaptiveMaintenance.best(kcalByDay: patchy, weighIns: sparseWeights, now: now)
        require(longEstimate?.windowDays == 84 && longEstimate?.maintenanceKcal == 2_400,
                "12 semanas a rachas con peso estable deben dar la ingesta como mantenimiento")
        let longResolved = MaintenanceResolver.resolve(
            weightKg: 65.85, fatPct: 17.1, kcalByDay: patchy, weighIns: sparseWeights,
            healthTDEE: 1_950, now: now)
        require(longResolved?.source == .adaptive && longResolved?.kcal == 2_400,
                "con la ventana larga válida no se debe caer al TDEE de Salud")
        let tooSparse = patchy.filter { key, _ in patchy.keys.sorted().firstIndex(of: key)! % 2 == 0 }
        require(AdaptiveMaintenance.best(kcalByDay: tooSparse, weighIns: sparseWeights, now: now) == nil,
                "~25 días en 12 semanas no bastan para la ventana larga")

        // Una ola de agua de medio kilo en las últimas 4 semanas no debe mover el
        // mantenimiento como si fuera grasa perdida: con 12 semanas válidas y peso
        // estable, la mezcla queda cerca de la ventana larga (caso de 2026-11-23).
        var steadyIntake: [String: Int] = [:]
        for offset in 1...84 { steadyIntake[key(daysAgo: offset)] = 2_500 }
        let wave = stride(from: 84, through: 30, by: -3).map {
            WeighIn(date: date(daysAgo: $0), weightKg: 65.5 + ($0 % 2 == 0 ? 0.2 : -0.2), bodyFatPct: 17)
        } + stride(from: 28, through: 1, by: -2).map {
            WeighIn(date: date(daysAgo: $0), weightKg: 65.5 + 0.6 * Double($0) / 28 + ($0 % 4 == 0 ? 0.2 : -0.2),
                    bodyFatPct: 17)
        }
        let waveWindows = AdaptiveMaintenance.candidates(kcalByDay: steadyIntake, weighIns: wave, now: now)
        require(waveWindows.count == 2, "con 84 días y pesajes frecuentes valen las dos ventanas")
        let waveShort = waveWindows[0].maintenanceKcal, waveLong = waveWindows[1].maintenanceKcal
        let waveBlend = AdaptiveMaintenance.best(kcalByDay: steadyIntake, weighIns: wave, now: now)
        require(waveShort - waveLong > 100, "la ventana corta debe ver la bajada de la ola (\(waveShort) vs \(waveLong))")
        require((waveBlend?.shortWindowWeight ?? 1) < 0.5,
                "la ventana corta, más ruidosa, debe pesar menos que la larga")
        require(abs((waveBlend?.maintenanceKcal ?? 0) - waveLong) < abs((waveBlend?.maintenanceKcal ?? 0) - waveShort),
                "la mezcla debe quedar más cerca de la ventana larga")

        // Cintura: una bajada de hace meses no debe tapar la subida de las últimas semanas.
        let waist = [(170, 88.0), (150, 87), (130, 86), (110, 85), (95, 84), (80, 83), (50, 84), (20, 85)]
            .map { WaistSample(id: UUID(), date: date(daysAgo: $0.0), cm: $0.1) }
        require((WaistTrendMath.compute(samples: waist).slopeCmPerDay ?? 0) < 0,
                "con todo el histórico la cintura baja (el caso que confundía al motor)")
        require((WaistTrendMath.enginePerWeek(samples: waist, now: now) ?? 0) > 0,
                "el motor debe ver la subida reciente de cintura")

        print("GoalMathRegression: 33 comprobaciones superadas")
    }
}
