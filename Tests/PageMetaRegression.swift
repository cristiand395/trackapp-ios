import Foundation

@main
struct PageMetaRegression {
    static func main() {
        var checks = 0
        func require(_ condition: @autoclosure () -> Bool, _ message: String) {
            checks += 1
            guard condition() else {
                fputs("FAIL: \(message)\n", stderr)
                exit(1)
            }
        }

        let html = """
        <html><head>
        <title>Fallback &amp; title</title>
        <meta content="Gel limpiador &quot;Skin Clear&quot; 150 ml" property="og:title" />
        <meta property='og:image' content='/img/gel.jpg'>
        <meta name="description" content="Limpia sin resecar &#233;l">
        <meta property="og:site_name" content="Druni">
        <meta property="og:title" content="duplicado ignorado">
        </head></html>
        """
        let meta = PageMeta.parse(html, baseURL: URL(string: "https://www.druni.es/p/gel"))
        require(meta.title == "Gel limpiador \"Skin Clear\" 150 ml", "og:title con content antes de property y entidades")
        require(meta.imageURL == "https://www.druni.es/img/gel.jpg", "foto relativa resuelta contra la página")
        require(meta.summary == "Limpia sin resecar él", "description como respaldo y entidad numérica")
        require(meta.siteName == "Druni", "nombre de la tienda")

        let bare = PageMeta.parse("<TITLE>Solo título</TITLE>")
        require(bare.title == "Solo título", "sin Open Graph usa <title>")
        require(bare.imageURL.isEmpty && bare.summary.isEmpty, "sin datos quedan vacíos")

        require(PageMeta.decodeEntities("&amp;quot;") == "&quot;", "no decodifica dos veces")

        print("PageMeta OK (\(checks) checks)")
    }
}
