//
//  PageMeta.swift
//  TrackApp-IOS
//
//  Lee de una página web los metadatos que casi todas las tiendas publican para
//  compartir enlaces (Open Graph): título, foto, descripción y nombre de la
//  tienda. Sin red: recibe el HTML ya descargado, para poder probarlo aparte.
//

import Foundation

struct PageMeta: Equatable {
    var title = ""
    var imageURL = ""
    var summary = ""
    var siteName = ""

    static func parse(_ html: String, baseURL: URL? = nil) -> PageMeta {
        var tags: [String: String] = [:]
        for tag in matches(#"<meta\b[^>]*>"#, in: html) {
            guard let key = attribute("property", in: tag) ?? attribute("name", in: tag),
                  let content = attribute("content", in: tag), !content.isEmpty else { continue }
            let k = key.lowercased()
            if tags[k] == nil { tags[k] = decodeEntities(content) }
        }
        let titleTag = matches(#"<title[^>]*>[\s\S]*?</title>"#, in: html).first
            .map { $0.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression) }
            .map(decodeEntities)

        var image = tags["og:image"] ?? tags["og:image:url"] ?? tags["twitter:image"] ?? ""
        if !image.isEmpty, let baseURL, URL(string: image)?.scheme == nil {
            image = URL(string: image, relativeTo: baseURL)?.absoluteString ?? image
        }
        return PageMeta(
            title: (tags["og:title"] ?? tags["twitter:title"] ?? titleTag ?? "").trimmed,
            imageURL: image.trimmed,
            summary: (tags["og:description"] ?? tags["description"] ?? tags["twitter:description"] ?? "").trimmed,
            siteName: (tags["og:site_name"] ?? "").trimmed)
    }

    private static func matches(_ pattern: String, in text: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let ns = text as NSString
        return re.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range) }
    }

    /// Valor de un atributo con comillas dobles o simples: content="…" o content='…'.
    private static func attribute(_ name: String, in tag: String) -> String? {
        let pattern = #"\b"# + name + #"\s*=\s*("([^"]*)"|'([^']*)')"#
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let m = re.firstMatch(in: tag, range: NSRange(location: 0, length: (tag as NSString).length))
        else { return nil }
        for group in [2, 3] where m.range(at: group).location != NSNotFound {
            return (tag as NSString).substring(with: m.range(at: group))
        }
        return nil
    }

    static func decodeEntities(_ s: String) -> String {
        var out = s
        for (entity, char) in [("&quot;", "\""), ("&#39;", "'"), ("&#x27;", "'"), ("&apos;", "'"),
                               ("&lt;", "<"), ("&gt;", ">"), ("&nbsp;", " ")] {
            out = out.replacingOccurrences(of: entity, with: char)
        }
        // Numéricas restantes (&#233; = é) y, al final, &amp; para no decodificar dos veces.
        if let re = try? NSRegularExpression(pattern: #"&#(\d+);"#) {
            let ns = out as NSString
            for m in re.matches(in: out, range: NSRange(location: 0, length: ns.length)).reversed() {
                if let code = Int(ns.substring(with: m.range(at: 1))), let scalar = Unicode.Scalar(code) {
                    out = (out as NSString).replacingCharacters(in: m.range, with: String(Character(scalar)))
                }
            }
        }
        return out.replacingOccurrences(of: "&amp;", with: "&")
    }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
