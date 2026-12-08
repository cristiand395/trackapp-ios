//
//  CoachModels.swift
//  TrackApp-IOS
//
//  Modelos del chat del Coach (§11): mensajes efímeros y propuesta de actualización
//  de contexto.
//

import Foundation
import Observation

struct CoachMessage: Identifiable, Equatable {
    enum Role { case user, assistant }
    let id = UUID()
    let role: Role
    var text: String
}

/// Documento de contexto que el Coach propone actualizar (§11.3).
enum ContextDoc: Equatable {
    case personal, science

    var proposalLabel: String {
        switch self {
        case .personal: "Propuesta · Contexto personal"
        case .science: "Propuesta · Base científica"
        }
    }

    var savedLabel: String {
        switch self {
        case .personal: "contexto personal"
        case .science: "base científica"
        }
    }

    /// Plantilla vacía (§11.4), base y placeholder de los editores.
    var emptyTemplate: String {
        switch self {
        case .personal:
            "## Perfil\n\n## Objetivos y por qué\n\n## Hábitos y rutina\n\n## Preferencias y restricciones\n\n## Aprendizajes / qué ha funcionado\n\n## Notas recientes\n"
        case .science:
            "## Principios (déficit, proteína, etc.)\n\n## Composición corporal\n\n## Fuentes\n"
        }
    }
}

struct ContextProposal: Identifiable, Equatable {
    let id = UUID()
    let doc: ContextDoc
    var proposedText: String
}

/// Dominio del coach: un motor compartido, cinco especialistas con su propio hilo
/// y su propia experiencia. Todos leen los MISMOS datos del usuario ("conectado").
enum CoachDomain: String, CaseIterable, Identifiable {
    case general, nutrition, training, sleep, skin
    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "Coach"
        case .nutrition: "Coach de nutrición"
        case .training: "Coach de entreno"
        case .sleep: "Coach de sueño"
        case .skin: "Coach de piel"
        }
    }
    var icon: String {
        switch self {
        case .general: "sparkles"
        case .nutrition: "fork.knife"
        case .training: "dumbbell.fill"
        case .sleep: "bed.double.fill"
        case .skin: "face.smiling"
        }
    }
    var greeting: String {
        switch self {
        case .general: "Hola, soy tu coach. Veo tu nutrición, entreno, descanso y piel — pregúntame lo que quieras."
        case .nutrition: "Coach de nutrición al habla. ¿Recetas, macros, objetivo, despensa?"
        case .training: "Coach de entreno listo. ¿Progresión, volumen, dudas de la sesión de hoy? Para registrar una sesión, escríbeme lo que hiciste (ej: press banca 4x10 con 40 kg, dominadas 3x8) y pulsa «Registrar como entreno»."
        case .sleep: "Coach de sueño aquí. Veo tus noches con sus fases y constantes, y lo que hiciste antes de dormir: cena, lácteos, café, suplementos y entreno. ¿Qué quieres mejorar?"
        case .skin: "Coach de piel aquí. Recuerda: acompaño tu rutina del dermatólogo, no la sustituyo. ¿En qué te ayudo?"
        }
    }
    /// Atajos (título, icono SF, prompt) propios de cada dominio.
    var suggestions: [(title: String, icon: String, prompt: String)] {
        switch self {
        case .general:
            [("¿Cómo voy?", "chart.line.uptrend.xyaxis", "Hazme un resumen honesto de cómo voy hacia mi objetivo con mis datos reales (peso, cintura, entreno, sueño, piel) y las 2-3 cosas que más debería mejorar."),
             ("Plan de hoy", "calendar", "Con mis datos de hoy, ¿qué debería priorizar (comida, entreno, descanso)?")]
        case .nutrition:
            [("Receta para cerrar el día", "fork.knife", "Dame una receta para completar mi objetivo de calorías y proteína de hoy, usando los ingredientes de mi alimentación base."),
             ("Subir proteína", "bolt.fill", "¿Cómo subo la proteína que me falta hoy con mi alimentación base?"),
             ("Lista de compras", "cart.fill", "Hazme una lista de la compra para una semana basada en mi alimentación base. Empieza con \"🛒 **Lista de la compra semanal**\".")]
        case .training:
            [("¿Toca descarga?", "battery.25", "Según mi historial de entreno y recuperación (sueño, HRV, pulso en reposo), ¿debería hacer una semana de descarga pronto?"),
             ("Progresión", "arrow.up.right", "¿Cómo debería progresar en mis ejercicios principales la próxima semana?"),
             ("¿Volumen suficiente?", "chart.bar.fill", "¿Estoy dando suficiente volumen semanal a cada grupo muscular para mi objetivo de ganar músculo?")]
        case .sleep:
            [("¿Qué me quita sueño?", "moon.zzz.fill", "Con mis noches recientes y lo que hice antes de dormir (cena, lácteos, café, suplementos, entreno), ¿qué es lo que más empeora mi sueño y qué cambio primero?"),
             ("¿Entreno fuerte hoy?", "dumbbell.fill", "Con mi noche de hoy y mi VFC, pulso y temperatura frente a mi base, ¿entreno fuerte, suave o descanso?"),
             ("Rutina de noche", "bed.double.fill", "Propón una rutina para las 2 horas antes de dormir adaptada a mis horarios reales de cena y de acostarme.")]
        case .skin:
            [("¿Voy bien?", "face.smiling", "Con mi rutina, mi registro de piel y mis datos (azúcar, sueño), ¿voy por buen camino para aclarar mi tono base y mejorar el acné?"),
             ("Revisar rutina", "checklist", "Revisa mi rutina actual y dime si hay algo que ajustar de forma segura (sin sustituir a mi dermatólogo)."),
             ("¿Es seguro?", "checkmark.shield", "Estoy pensando en añadir un producto a mi rutina, ¿es seguro con mis retinoides? Recuérdame qué debo evitar.")]
        }
    }
}

/// Historial de chat efímero (en memoria, se pierde al matar la app — paridad web §11.1).
@Observable
final class CoachChat {
    var messages: [CoachMessage]
    var isPending = false
    var errorMessage: String?
    var proposal: ContextProposal?

    init(greeting: String) {
        self.messages = [CoachMessage(role: .assistant, text: greeting)]
    }
}

/// Contenedor de los cuatro hilos de coach (uno por dominio), con datos compartidos.
@Observable
final class CoachHub {
    private var threads: [String: CoachChat] = [:]

    init() {
        for d in CoachDomain.allCases { threads[d.rawValue] = CoachChat(greeting: d.greeting) }
    }
    func chat(for domain: CoachDomain) -> CoachChat {
        threads[domain.rawValue] ?? CoachChat(greeting: domain.greeting)
    }
}
