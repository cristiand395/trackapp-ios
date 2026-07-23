//
//  CoachIntent.swift
//  TrackApp-IOS
//
//  Detección de intención "actualiza mi contexto" (§11.3) — lógica pura.
//  Trabaja sobre el texto en minúsculas y SIN acentos (folding diacrítico).
//

import Foundation

enum CoachIntent {
    /// Devuelve el documento a actualizar si el mensaje pide editar contexto.
    /// Requiere mención + verbo de edición; ciencia tiene prioridad sobre personal.
    static func detect(_ raw: String) -> ContextDoc? {
        let text = raw
            .folding(options: .diacriticInsensitive, locale: Locale(identifier: "es_ES"))
            .lowercased()

        let mentionsScience = ["base cientifica", "informacion cientifica", "base de conocimiento"]
            .contains { text.contains($0) }
        let mentionsPersonal = text.range(of: #"(mi |al |el )?contexto( personal)?"#, options: .regularExpression) != nil

        let editVerb = text.range(
            of: #"\b(actualiza|actualizar|anade|anadir|agrega|agregar|apunta|apuntar|guarda|guardar|mete|meter|incorpora|incorporar|registra|registrar|recuerda|recordar)\b"#,
            options: .regularExpression
        ) != nil

        guard editVerb else { return nil }
        if mentionsScience { return .science }   // ciencia prioritaria
        if mentionsPersonal { return .personal }
        return nil
    }
}
