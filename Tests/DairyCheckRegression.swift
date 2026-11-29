// Ejecuta: ./verify-dairy-check.sh
// Casos reales de la prueba sin lácteos: trazas y bebidas vegetales no cuentan.

@main
struct DairyCheckRegression {
    static func main() {
        let cases: [(String, Bool)] = [
            ("Almendra con piel.", false),
            ("Harina integral de trigo (58%), agua, levadura. Puede contener leche, soja y sésamo.", false),
            ("Agua, 40% cerveza Amstel (agua, malta de cebada y extracto de lúpulo), azúcar, zumo de limón.", false),
            ("Leche desnatada, fresa (10%), azúcar, fermentos lácticos.", true),
            ("Harina de trigo, chocolate (azúcar, manteca de cacao, LECHE en polvo), huevo.", true),
            ("Proteína de suero de leche (whey), cacao, emulgente (lecitina).", true),
            ("Bebida de coco: agua, leche de coco (8%), calcio.", false),
            ("Harina, aceite de girasol, mantequilla, sal.", true),
            ("Espaguetis, salsa verde con queso.", true),
            ("Sugar, cocoa butter, hazelnuts. May contain milk.", false),
            ("Pollo con arroz.\nwhite rice cooked.\nbutternut squash roasted", false),
            ("Tostada con queso.\nwhole wheat bread.\ncheddar cheese", true),
            ("Batido.\nskim milk.\nbanana", true),
            ("Carne de cerdo, sal, especias. Sin gluten, sin lactosa y sin proteínas de leche.", false),
            ("Agua, habas de soja (13%), sales cálcicas. Sin leche.", false),
            ("Leche semidesnatada sin lactosa, enzima lactasa.", true),
        ]
        var failed = 0
        for (text, expected) in cases where DairyCheck.containsMilk(text) != expected {
            failed += 1
            print("FALLA: esperaba \(expected) para «\(text)»")
        }
        if failed > 0 { fatalError("\(failed) casos fallidos") }
        print("DairyCheck: \(cases.count) casos OK")
    }
}
