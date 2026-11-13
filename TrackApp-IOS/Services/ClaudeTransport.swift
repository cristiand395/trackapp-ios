//
//  ClaudeTransport.swift
//  TrackApp-IOS
//
//  Proveedor principal de IA (§13.1): Claude Haiku 5.5 por la Messages API de
//  Anthropic. GeminiClient construye cada petición en formato Gemini; aquí se
//  traduce a Messages para compartir prompts y parsers entre los dos proveedores.
//

import Foundation

struct ClaudeTransport {
    let apiKey: String
    let session: URLSession

    static let model = "claude-haiku-5-5"
    private static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!
    /// Saturación (529), cuota (429) o fallo transitorio del servidor.
    private static let retryableStatuses: Set<Int> = [429, 500, 502, 503, 504, 529]

    /// Envía una petición escrita en formato Gemini y devuelve el texto de la respuesta.
    func send(geminiBody body: [String: Any]) async throws -> String {
        let payload = try JSONSerialization.data(withJSONObject: Self.messagesRequest(from: body))
        var lastError: Error = GeminiError.badResponse
        // Un reintento tras 1 s si Anthropic está saturado; después el llamador pasa a Gemini.
        for delay: UInt64 in [0, 1] {
            if delay > 0 { try await Task.sleep(nanoseconds: delay * 1_000_000_000) }
            var req = URLRequest(url: Self.endpoint)
            req.httpMethod = "POST"
            req.setValue(apiKey, forHTTPHeaderField: "x-api-key")
            req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            req.setValue("application/json", forHTTPHeaderField: "content-type")
            req.httpBody = payload

            let (data, response) = try await session.data(for: req)
            guard let http = response as? HTTPURLResponse else { throw GeminiError.badResponse }
            if (200..<300).contains(http.statusCode) { return try Self.text(from: data) }
            lastError = Self.error(from: http, data: data)
            guard Self.retryableStatuses.contains(http.statusCode) else { throw lastError }
        }
        throw lastError
    }

    // MARK: - Traducción Gemini → Messages

    /// systemInstruction → system; contents → messages (rol "model" → "assistant");
    /// inlineData → bloque image base64. Haiku 5.5 no admite temperature ni prefill,
    /// y el effort por defecto (medium) equivale al thinking MEDIUM que pide el plato.
    static func messagesRequest(from body: [String: Any]) -> [String: Any] {
        let config = body["generationConfig"] as? [String: Any] ?? [:]

        var system: [String] = []
        if let instruction = body["systemInstruction"] as? [String: Any],
           let parts = instruction["parts"] as? [[String: Any]] {
            system += parts.compactMap { $0["text"] as? String }
        }
        // Messages no tiene responseMimeType: se pide en el prompt y se limpia al parsear.
        if config["responseMimeType"] as? String == "application/json" {
            system.append("Respond with the raw JSON value only: no markdown code fences and no text before or after it.")
        }

        var messages: [[String: Any]] = []
        for content in body["contents"] as? [[String: Any]] ?? [] {
            let role = (content["role"] as? String) == "model" ? "assistant" : "user"
            let blocks: [[String: Any]] = (content["parts"] as? [[String: Any]] ?? []).compactMap { part in
                if let text = part["text"] as? String { return ["type": "text", "text": text] }
                if let inline = part["inlineData"] as? [String: Any],
                   let mime = inline["mimeType"] as? String,
                   let data = inline["data"] as? String {
                    return ["type": "image", "source": ["type": "base64", "media_type": mime, "data": data]]
                }
                return nil
            }
            if !blocks.isEmpty { messages.append(["role": role, "content": blocks]) }
        }

        var request: [String: Any] = [
            "model": model,
            // El thinking cuenta dentro de max_tokens: margen holgado sobre lo que pida Gemini.
            "max_tokens": max(16000, config["maxOutputTokens"] as? Int ?? 0),
            "messages": messages
        ]
        if !system.isEmpty { request["system"] = system.joined(separator: "\n\n") }
        return request
    }

    // MARK: - Respuesta

    private struct Response: Decodable {
        let content: [Block]
        let stop_reason: String?
        struct Block: Decodable { let type: String; let text: String? }
    }

    private struct ErrorEnvelope: Decodable {
        let error: Err?
        struct Err: Decodable { let type: String?; let message: String? }
    }

    /// Une los bloques de texto (los de thinking se ignoran por tipo, no por posición).
    private static func text(from data: Data) throws -> String {
        guard let response = try? JSONDecoder().decode(Response.self, from: data) else {
            throw GeminiError.badResponse
        }
        if response.stop_reason == "refusal" {
            throw GeminiError.api(message: "Claude rechazó la petición.")
        }
        let text = response.content.filter { $0.type == "text" }.compactMap(\.text).joined()
        guard !text.isEmpty else { throw GeminiError.badResponse }
        return text
    }

    private static func error(from http: HTTPURLResponse, data: Data) -> GeminiError {
        if http.statusCode == 429 {
            let retry = http.value(forHTTPHeaderField: "retry-after").flatMap(Int.init)
            return .rateLimited(retrySeconds: retry)
        }
        let env = try? JSONDecoder().decode(ErrorEnvelope.self, from: data)
        return .api(message: env?.error?.message ?? "HTTP \(http.statusCode)")
    }
}
