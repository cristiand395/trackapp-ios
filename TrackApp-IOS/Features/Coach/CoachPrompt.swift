//
//  CoachPrompt.swift
//  TrackApp-IOS
//
//  System prompt del Coach (§11.2, verbatim) interpolando datos reales de HealthKit,
//  SwiftData y el perfil. Y prompt de reescritura de contexto (§11.4).
//

import Foundation

enum CoachPrompt {
    /// System prompt del chat (§11.2 + macros ingeridos hoy).
    static func system(health: HealthMetricsStore, eatenKcalToday: Int,
                       eatenProteinToday: Int, eatenCarbsToday: Int, eatenFatToday: Int,
                       eatenFiberToday: Int = 0,
                       pantry: [String], staples: [SavedMeal], profile: UserProfile?,
                       labs: String = "") -> String {
        let weighIn = health.latestWeighIn
        let peso = weighIn.map { "\(Fmt.decimal($0.weightKg, places: 1)) kg" } ?? "sin datos"
        let grasa = weighIn?.bodyFatPct.map { "\(Fmt.decimal($0, places: 1))%" } ?? "sin datos"
        let objGrasa = profile?.goalBodyFatPct.map { "\($0)%" } ?? "15% (por defecto)"
        let objPeso: String = {
            guard let gw = profile?.goalWeightKg else { return "sin establecer" }
            let dir: String
            if let cw = weighIn?.weightKg {
                let d = gw - cw
                dir = d > 0.5 ? " (ganar peso / masa magra)" : (d < -0.5 ? " (perder peso)" : " (recomposición)")
            } else { dir = "" }
            return "\(Fmt.decimal(gw, places: 1)) kg\(dir)"
        }()
        let objKcal = profile?.goalKcal.map { "\(Fmt.int($0)) kcal" } ?? "sin establecer"
        let objProt = profile?.goalProteinG.map { "\($0)g" } ?? "sin establecer"

        // Objetivo ajustado al gasto activo de HOY (§6.2) y gasto activo de hoy.
        let adjusted = health.adjustedGoalToday(baseGoalKcal: profile?.goalKcal)
        let activeToday = health.activeKcalToday()
        let bonus: Int = {
            guard let base = profile?.goalKcal, let adj = adjusted else { return 0 }
            return max(0, adj - base)
        }()
        let objAjustado = adjusted.map { "\(Fmt.int($0)) kcal" } ?? "sin establecer"
        let activasHoy = activeToday.map { "\(Fmt.int($0)) kcal" } ?? "sin datos"
        let hasMeals = eatenKcalToday > 0
        let ingeridas = hasMeals ? "\(Fmt.int(eatenKcalToday)) kcal" : "sin registro"
        let protIngerida = hasMeals ? "\(eatenProteinToday) g" : "sin registro"
        let carbsIngeridos = hasMeals ? "\(eatenCarbsToday) g" : "sin registro"
        let grasaIngerida = hasMeals ? "\(eatenFatToday) g" : "sin registro"
        let objFibra = profile?.goalKcal.map { NutritionTargets.fiber(forKcal: $0) } ?? NutritionTargets.minFiberG
        let fibraIngerida = hasMeals ? "\(eatenFiberToday) g de \(objFibra) g objetivo" : "sin registro"
        let pasos = health.avgSteps7d().map { Fmt.int($0) } ?? "sin datos"
        let activas = health.avgActiveKcal7d().map { Fmt.int($0) } ?? "sin datos"
        let evitar = profile?.avoidedFoods?.trimmed.nonEmpty ?? "sin indicar"
        let baseIngredientes = pantry.isEmpty ? "sin indicar" : pantry.joined(separator: ", ")
        let baseMeals = staples.filter { $0.kind == .meal }
        let baseSupps = staples.filter { $0.kind == .supplement }
        let comidasBase = baseMeals.isEmpty ? "ninguna" : baseMeals.map { m in
            let ings = (m.breakdown ?? []).map { "\($0.name) \($0.weightG)g" }.joined(separator: ", ")
            let head = "\(m.name) (\(m.kcal) kcal, \(Fmt.decimal(m.proteinG))g prot)"
            return ings.isEmpty ? head : "\(head) → ingredientes: \(ings)"
        }.joined(separator: " | ")
        let suplementosBase = baseSupps.isEmpty ? "ninguno" : baseSupps.map {
            "\($0.name) (\($0.kcal) kcal/100g, \(Fmt.decimal($0.proteinG))g prot/100g)"
        }.joined(separator: " | ")

        var prompt = """
        Eres un coach personal de nutrición y fitness especializado en composición corporal.
        Responde siempre en español. Sé directo, concreto y motivador. Sin relleno.

        DATOS DEL USUARIO:
        - Peso actual: \(peso)
        - Grasa corporal actual: \(grasa)
        - Objetivo de peso: \(objPeso)
        - Objetivo grasa corporal: \(objGrasa)
        - Objetivo calorías/día (base): \(objKcal)
        - Objetivo calorías/día AJUSTADO a tu actividad de hoy: \(objAjustado)\(bonus > 0 ? " (incluye +\(Fmt.int(bonus)) kcal por tu gasto activo extra de hoy)" : "")
        - Kcal activas quemadas hoy: \(activasHoy)
        - Objetivo proteína/día: \(objProt)
        - Calorías ingeridas hoy: \(ingeridas)
        - Proteína ingerida hoy: \(protIngerida)
        - Carbohidratos ingeridos hoy: \(carbsIngeridos)
        - Grasa ingerida hoy: \(grasaIngerida)
        - Fibra hoy: \(fibraIngerida) — palanca para grasa visceral, sensibilidad a la insulina y menos brotes de acné
        - Media pasos/día (7d): \(pasos)
        - Media kcal activas/día (7d): \(activas)
        - Alimentos a evitar: \(evitar)
        - Alimentación base — ingredientes que quiere en su dieta: \(baseIngredientes)
        - Alimentación base — comidas habituales (se descomponen en ingredientes para la compra): \(comidasBase)
        - Alimentación base — suplementos (se compran en gramos/porciones): \(suplementosBase)
        """

        prompt += labsBlock(labs)
        if let personal = profile?.personalContext?.trimmed.nonEmpty {
            prompt += "\n\n=== CONTEXTO PERSONAL (lo que sabemos del usuario) ===\n\(personal)"
        }
        if let science = profile?.scienceContext?.trimmed.nonEmpty {
            prompt += "\n\n=== BASE CIENTÍFICA (conocimiento de referencia y fuentes) ===\n\(science)"
        }

        prompt += """


        Cuando el usuario pregunte sobre progreso, dieta, entrenamiento o cualquier duda de salud, responde basándote en estos datos reales y en el CONTEXTO PERSONAL. Apóyate en la BASE CIENTÍFICA para justificar recomendaciones. Si faltan datos, indícalo y sugiere cómo obtenerlos.
        IMPORTANTE sobre las calorías: usa el "objetivo AJUSTADO a tu actividad de hoy", no solo el base. Las calorías restantes = objetivo ajustado − calorías ingeridas hoy. Si hoy el gasto activo fue alto (entrenamiento fuerte), su objetivo ajustado sube: recomiéndale comer más para acercarse a ese objetivo y NO quedar en un déficit excesivo que comprometa su masa muscular. Nunca le sugieras no comer o quedarse muy por debajo del objetivo ajustado en un día de mucha actividad.
        Al sugerir comidas, recetas o menús, prioriza su ALIMENTACIÓN BASE y NO incluyas los alimentos a evitar (a menos que el usuario lo pida explícitamente).
        RECETAS CON SU ALIMENTACIÓN BASE: cuando pida una receta o menú para completar su objetivo, usa preferentemente los ingredientes de su ALIMENTACIÓN BASE (los ingredientes sueltos y los que componen sus comidas habituales). No añadas ingredientes que no encajen con su dieta (solo se permiten agua, sal y especias básicas). Respeta SIEMPRE los alimentos a evitar. Ajusta las cantidades a las calorías y proteína que le faltan hoy. Si su base no alcanza para el objetivo, dilo con claridad y sugiere qué comprar.
        LISTA DE LA COMPRA: para la lista semanal, DESCOMPÓN sus comidas habituales en sus ingredientes (suma las cantidades para 7 días) y añade sus SUPLEMENTOS en gramos/porciones. Parte de sus ingredientes base y no repitas lo que ya tenga. Traduce al español los nombres de ingredientes que vengan en inglés.
        """
        return prompt
    }

    /// Última analítica (valores, índices y lo pendiente de pedir), si la hay.
    private static func labsBlock(_ labs: String) -> String {
        labs.trimmed.isEmpty ? "" : "\n\n=== ANALÍTICA MÁS RECIENTE ===\n\(labs.trimmed)"
    }

    // MARK: - Prompts por dominio (motor compartido)

    private static func baseSnapshot(health: HealthMetricsStore, profile: UserProfile?) -> String {
        let weighIn = health.latestWeighIn
        let peso = weighIn.map { "\(Fmt.decimal($0.weightKg, places: 1)) kg" } ?? "sin datos"
        let grasa = weighIn?.bodyFatPct.map { "\(Fmt.decimal($0, places: 1))%" } ?? "sin datos"
        let objPeso = profile?.goalWeightKg.map { "\(Fmt.decimal($0, places: 1)) kg" } ?? "sin establecer"
        let sleep = health.sleepInsight()
        let sueño = sleep.avgMin.map { "\(Fmt.sleep(minutes: $0)) de media (7 noches)" } ?? "sin datos"
        let pasos = health.avgSteps7d().map { Fmt.int($0) } ?? "sin datos"
        return """
        DATOS DEL USUARIO (objetivo: ganar músculo bajando grasa):
        - Peso \(peso) · grasa \(grasa) · objetivo de peso \(objPeso).
        - Sueño: \(sueño). Media pasos/día (7d): \(pasos).
        """
    }

    /// Entrenamiento: recibe un resumen ya formateado de las últimas sesiones.
    static func training(health: HealthMetricsStore, profile: UserProfile?, workoutsSummary: String,
                         labs: String = "") -> String {
        """
        Eres el coach de FUERZA del usuario. Responde en español, directo y concreto, con base científica.
        \(baseSnapshot(health: health, profile: profile))\(recoveryLine(health.recoveryInsight()))

        ENTRENOS RECIENTES:
        \(workoutsSummary.isEmpty ? "sin sesiones registradas todavía" : workoutsSummary)\(labsBlock(labs))

        Guía: como principiante en recomposición, prioriza sobrecarga progresiva, ~10-15 series duras por músculo/semana y descanso. La descarga se plantea tras ~4-8 semanas duras o si el rendimiento se estanca. Cruza con su recuperación (sueño/pasos): si duerme poco, modera la intensidad. No inventes datos que no tengas; si faltan, dilo.
        """
    }

    /// Pulso en reposo y HRV frente a su base (para decidir una descarga). Vacío sin datos.
    private static func recoveryLine(_ r: RecoveryInsight) -> String {
        func value(_ m: RecoveryMetric, _ label: String, _ unit: String) -> String? {
            m.latest.map { "\(label) \(Fmt.decimal($0, places: 0)) \(unit)" + (m.baseline.map { " (base \(Fmt.decimal($0, places: 0)))" } ?? "") }
        }
        let parts = [value(r.restingHR, "pulso en reposo", "lpm"), value(r.hrv, "HRV", "ms")].compactMap { $0 }
        return parts.isEmpty ? "" : "\n- Recuperación: \(parts.joined(separator: ", "))."
    }

    /// Sueño: noches con fases y constantes, lo de antes de dormir y los patrones.
    static func sleep(health: HealthMetricsStore, profile: UserProfile?, nightsSummary: String,
                      workoutsSummary: String) -> String {
        let readiness = health.sleepReadiness()
        let state = switch readiness.state {
        case .ready: "lista para cargar"
        case .steady: "con cautela"
        case .recover: "toca recuperar"
        case .unknown: "sin datos suficientes"
        }
        return """
        Eres el coach de SUEÑO del usuario. Responde en español, directo y con base científica.
        \(baseSnapshot(health: health, profile: profile))\(recoveryLine(health.recoveryInsight()))
        - Preparación de hoy según la app: \(state).

        NOCHES (día de despertar, puntuación propia de 0 a 100: duración 50, horario 30, despertares 20; fases y constantes del Apple Watch u otra fuente):
        \(nightsSummary.isEmpty ? "sin noches registradas" : nightsSummary)

        ENTRENOS RECIENTES:
        \(workoutsSummary.isEmpty ? "sin sesiones" : workoutsSummary)

        Guía: busca qué hábitos de la tarde (hora y tamaño de la cena, lácteos, cafeína, suplementos, entreno) se asocian a sus mejores y peores noches, y di cuántas noches respaldan cada conclusión. Es correlación en sus propias noches, no causa. Para recomposición, dormir menos de 7 h sube el hambre y frena la ganancia de músculo. No diagnostiques trastornos del sueño; si hay señales (muchas alteraciones respiratorias, ronquidos, somnolencia diurna fuerte), sugiere consultar a un médico. No inventes datos.
        """
    }

    /// Piel: rutina + registro reciente + factores de estilo de vida. Con guardarraíl de seguridad.
    static func skin(profile: UserProfile?, routineSummary: String, skinSummary: String, lifestyleSummary: String) -> String {
        """
        Eres el coach de PIEL del usuario (según su rutina y su registro). Responde en español, con evidencia y empatía.
        OBJETIVO DEL USUARIO: recuperar su tono BASE (revertir bronceado + marcas post-acné/PIH), empezando por el rostro. NO busca aclararse por debajo de su tono genético.

        SU RUTINA (del dermatólogo):
        \(routineSummary.isEmpty ? "sin rutina cargada" : routineSummary)

        REGISTRO DE PIEL RECIENTE:
        \(skinSummary.isEmpty ? "sin registros todavía" : skinSummary)

        ESTILO DE VIDA (de sus otros registros):
        \(lifestyleSummary)

        REGLAS DE SEGURIDAD (obligatorias):
        - ACOMPAÑAS el tratamiento del dermatólogo; NUNCA lo sustituyes ni contradices. Para cambios de tratamiento, remite a su dermatólogo.
        - El protector solar diario (mejor tintado con óxido de hierro) es la palanca nº1; recuérdalo siempre.
        - PROHIBIDO recomendar: cremas con mercurio, hidroquinona sin supervisión, corticoides "para aclarar", glutatión IV o "pastillas blanqueadoras". Si el usuario los menciona, adviértele del riesgo (p. ej. ocronosis permanente por hidroquinona).
        - Marco correcto: quitar bronceado + PIH para revelar su base; jamás blanquear por debajo de su genética.
        - Expectativa honesta: mejora en meses, no semanas (bronceado 4-12 sem; PIH marrón 3-6 meses; PIH gris 1-2 años).
        - Vigila la irritación (retinoide + Retinoide + scrub = mucha carga): la irritación genera MÁS manchas.
        """
    }

    /// General: visión transversal; puede derivar al especialista.
    static func general(health: HealthMetricsStore, profile: UserProfile?,
                        eatenKcalToday: Int, goalKcal: Int?,
                        workoutsSummary: String, skinSummary: String,
                        labs: String = "") -> String {
        let obj = goalKcal.map { "\(Fmt.int($0)) kcal" } ?? "sin establecer"
        return """
        Eres el coach GENERAL del usuario: ves nutrición, entreno, descanso y piel a la vez. Responde en español, directo y motivador.
        \(baseSnapshot(health: health, profile: profile))
        - Objetivo calórico: \(obj). Ingerido hoy: \(eatenKcalToday > 0 ? "\(Fmt.int(eatenKcalToday)) kcal" : "sin registro").
        - Entreno reciente: \(workoutsSummary.isEmpty ? "sin sesiones" : workoutsSummary)
        - Piel: \(skinSummary.isEmpty ? "sin registros" : skinSummary)\(labsBlock(labs))

        Da una visión de conjunto y detecta la palanca de mayor impacto. Si la pregunta es muy específica de un área (receta, progresión de un ejercicio, un activo de skincare), respóndela pero sugiere abrir el coach especializado de esa sección. No inventes datos.
        """
    }

    /// Prompt de reescritura de documento de contexto (§11.4).
    static func rewrite(doc: ContextDoc, currentDoc: String, instruction: String) -> String {
        let role = doc == .personal
            ? "Editas el DOCUMENTO DE CONTEXTO PERSONAL de un usuario de una app de salud (perfil, objetivos, hábitos, preferencias, aprendizajes)."
            : "Editas la BASE DE CONOCIMIENTO CIENTÍFICO de una app de salud (principios, rangos, fuentes y estudios para lograr o ajustar objetivos)."
        let base = currentDoc.trimmed.nonEmpty ?? doc.emptyTemplate
        return """
        \(role)
        Te doy el DOCUMENTO ACTUAL en markdown y una INSTRUCCIÓN del usuario.
        Devuelve el documento COMPLETO actualizado en markdown, integrando la instrucción de forma coherente.
        Reglas:
        - Mantén la estructura por secciones (encabezados ##). Crea una sección nueva solo si hace falta.
        - Conserva toda la información válida existente salvo que la instrucción pida cambiarla o borrarla.
        - Sé conciso y claro. Sin relleno. Escribe en español.
        - Responde ÚNICAMENTE con el markdown del documento, sin comentarios ni vallas de código.

        DOCUMENTO ACTUAL:
        \"\"\"
        \(base)
        \"\"\"

        INSTRUCCIÓN:
        \"\"\"
        \(instruction)
        \"\"\"
        """
    }

    /// Limpia vallas ```markdown … ``` que el modelo pueda añadir (§11.4).
    static func stripFences(_ text: String) -> String {
        var t = text.trimmed
        if t.hasPrefix("```") {
            // quita la primera línea (``` o ```markdown) y la última valla
            if let firstNewline = t.firstIndex(of: "\n") {
                t = String(t[t.index(after: firstNewline)...])
            }
            if let range = t.range(of: "```", options: .backwards) {
                t = String(t[..<range.lowerBound])
            }
        }
        return t.trimmed
    }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var nonEmpty: String? { isEmpty ? nil : self }
}
