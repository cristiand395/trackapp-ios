//
//  StoreProductClient.swift
//  TrackApp-IOS
//
//  Importa un producto de supermercado desde su URL: la tienda da nombre,
//  marca, foto, EAN y formato; Open Food Facts (por EAN) da macros e
//  ingredientes. Hoy solo Consum; otra tienda = otro `case` en `fetch`.
//

import Foundation

struct StoreProduct: Sendable {
    var store: String
    var name: String
    var brand: String
    var productURL: String
    var imageURL: String
    var packageG: Int
    /// Macros por 100 g; nil si Open Food Facts no conoce el EAN.
    var nutrition: FoodProduct?
}

enum StoreProductClient {
    enum ImportError: LocalizedError {
        case unsupported, notFound
        var errorDescription: String? {
            switch self {
            case .unsupported: "De momento solo se pueden importar enlaces de tienda.consum.es."
            case .notFound: "La tienda no devolvió el producto. Revisa el enlace."
            }
        }
    }

    static func fetch(_ link: String) async throws -> StoreProduct {
        guard let url = URL(string: link.trimmingCharacters(in: .whitespacesAndNewlines)),
              let host = url.host() else { throw ImportError.unsupported }
        switch host {
        case "tienda.consum.es": return try await consum(url)
        default: throw ImportError.unsupported
        }
    }

    /// Cualquier tienda: nombre, foto y descripción de las etiquetas Open Graph de la página.
    static func pageMeta(_ link: String) async throws -> PageMeta {
        guard let url = URL(string: link.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme?.hasPrefix("http") == true else { throw ImportError.notFound }
        var request = URLRequest(url: url)
        // Algunas tiendas solo sirven la ficha completa a navegadores.
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
                         forHTTPHeaderField: "User-Agent")
        request.setValue("es-ES,es;q=0.9", forHTTPHeaderField: "Accept-Language")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw ImportError.notFound }
        let html = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        let meta = PageMeta.parse(html, baseURL: response.url ?? url)
        guard !meta.title.isEmpty || !meta.imageURL.isEmpty else { throw ImportError.notFound }
        return meta
    }

    // MARK: - Consum

    /// La URL pública acaba en el código del producto: /es/p/<slug>/7149086.
    private static func consum(_ url: URL) async throws -> StoreProduct {
        guard let code = url.pathComponents.last(where: { Int($0) != nil }),
              let api = URL(string: "https://tienda.consum.es/api/rest/V1.0/catalog/product/code/\(code)")
        else { throw ImportError.notFound }
        let (data, response) = try await URLSession.shared.data(from: api)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let p = try? JSONDecoder().decode(ConsumProduct.self, from: data)
        else { throw ImportError.notFound }

        let d = p.productData
        var nutrition: FoodProduct?
        if let ean = p.ean { nutrition = await OpenFoodFactsClient.product(barcode: ean) }
        return StoreProduct(
            store: "Consum",
            name: d.name,
            brand: d.brand?.name.capitalized ?? "",
            productURL: d.url ?? url.absoluteString,
            // `imageURL` de la ficha a veces da 404; las fotos de `media` sí cargan.
            imageURL: p.media?.min { $0.order ?? 0 < $1.order ?? 0 }?.url ?? d.imageURL ?? "",
            packageG: packageGrams(d.description ?? ""),
            nutrition: nutrition)
    }

    /// "Pan Molde 100 %Integral sin Corteza 450 Gr" → 450; "1 Kg" → 1000; "1,5 L" → 1500.
    static func packageGrams(_ text: String) -> Int {
        let pattern = #"([0-9]+(?:[.,][0-9]+)?)\s*(kg|l|lt)\b"#
        if let r = text.range(of: pattern, options: [.regularExpression, .caseInsensitive]),
           let n = text[r].range(of: #"[0-9]+([.,][0-9]+)?"#, options: .regularExpression),
           let v = Double(text[r][n].replacingOccurrences(of: ",", with: ".")) {
            return Int((v * 1000).rounded())
        }
        return Int((OpenFoodFactsClient.parseGrams(text) ?? 0).rounded())
    }

    private struct ConsumProduct: Decodable {
        let ean: String?
        let productData: Info
        let media: [Media]?
        struct Media: Decodable { let url: String; let order: Int? }
        struct Info: Decodable {
            let name: String
            let brand: Brand?
            let url: String?
            let imageURL: String?
            let description: String?
        }
        struct Brand: Decodable { let name: String }
    }
}
