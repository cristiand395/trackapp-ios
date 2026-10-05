import Foundation

@main
struct LabMathRegression {
    static func main() {
        func require(_ condition: @autoclosure () -> Bool, _ message: String) {
            guard condition() else {
                fputs("FAIL: \(message)\n", stderr)
                exit(1)
            }
        }
        func near(_ a: Double?, _ b: Double, _ tolerance: Double) -> Bool {
            guard let a else { return false }
            return abs(a - b) <= tolerance
        }
        func marker(_ id: String) -> LabMarker { LabCatalog.marker(id)! }

        // Catálogo coherente: ids únicos y rangos ordenados.
        let ids = LabCatalog.all.map(\.id)
        require(Set(ids).count == ids.count, "ids de marcador duplicados")
        for m in LabCatalog.all {
            if let lo = m.refLow, let hi = m.refHigh { require(lo < hi, "rango invertido en \(m.id)") }
            if let t = m.targetHigh, let hi = m.refHigh { require(t < hi, "objetivo fuera del rango en \(m.id)") }
        }

        // Analítica de referencia (fasting, laboratorio español).
        let results: [LabResult] = [
            .init(markerID: "glucose", value: 76, refLow: 60, refHigh: 110),
            .init(markerID: "tg", value: 43, refLow: 30, refHigh: 150),
            .init(markerID: "hdl", value: 59, refLow: 40, refHigh: 200),
            .init(markerID: "ldl", value: 75, refLow: 0, refHigh: 130),
            .init(markerID: "ast", value: 40, refLow: 5, refHigh: 50),
            .init(markerID: "alt", value: 43, refLow: 5, refHigh: 50),
            .init(markerID: "ggt", value: 23, refLow: 7, refHigh: 55),
            .init(markerID: "neutrophils", value: 2.0, refLow: 1.5, refHigh: 6.5),
            .init(markerID: "mch", value: 32.0, refLow: 27, refHigh: 31),
            .init(markerID: "basophils", value: 0.0, refLow: 0, refHigh: 0.1),
        ]
        func result(_ id: String) -> LabResult { results.first { $0.markerID == id }! }

        // Lectura de cada valor.
        require(marker("mch").flag(for: result("mch")) == .high, "HCM 32 con tope 31 es alta")
        require(marker("alt").flag(for: result("alt")) == .aboveTarget, "GPT 43 en rango pero sobre el objetivo 33")
        require(marker("ast").flag(for: result("ast")) == .normal, "GOT 40 está en rango y no tiene objetivo")
        require(marker("neutrophils").flag(for: result("neutrophils")) == .normal, "2,0 absolutos no es neutropenia")
        require(marker("basophils").flag(for: result("basophils")) == .normal, "0 basófilos no es un problema")
        require(marker("tg").flag(for: .init(markerID: "tg", value: 25)) == .normal, "un TG bajo no se marca")
        require(marker("hdl").flag(for: .init(markerID: "hdl", value: 35)) == .low, "HDL 35 es bajo")
        require(marker("alt").flag(for: .init(markerID: "alt", value: 55)) == .high, "GPT 55 supera el rango")
        require(marker("mch").flag(for: .init(markerID: "mch", value: 32, refLow: 27, refHigh: 33)) == .normal,
                "el rango del informe manda sobre el del catálogo")
        require(marker("ldl").rangeText(for: result("ldl")) == "≤ 130", "LDL sin mínimo útil")
        require(marker("mch").rangeText(for: result("mch")) == "27–31", "rango completo del HCM")

        // Índices con los valores de referencia: cintura 84 cm, IMC 21,88.
        require(near(LabIndices.tyg(tgMgdl: 43, glucoseMgdl: 76), 7.40, 0.01), "TyG")
        require(near(LabIndices.tgHdl(tgMgdl: 43, hdlMgdl: 59), 0.73, 0.01), "TG/HDL")
        require(near(LabIndices.vaiMale(waistCm: 84, bmi: 21.88, tgMgdl: 43, hdlMgdl: 59), 0.42, 0.01), "VAI")
        require(near(LabIndices.fli(tgMgdl: 43, bmi: 21.88, ggt: 23, waistCm: 84), 8.2, 0.1), "FLI")
        require(near(LabIndices.homaIR(glucoseMgdl: 90, insulin: 10), 2.22, 0.01), "HOMA-IR")
        require(LabIndices.zone(.tyg, 7.4) == .healthy, "TyG 7,4 sano")
        require(LabIndices.zone(.tyg, 8.6) == .caution, "TyG 8,6 zona gris")
        require(LabIndices.zone(.tyg, 9.0) == .high, "TyG 9 alto")
        require(LabIndices.zone(.tgHdl, 3.5) == .high, "TG/HDL 3,5 alto")
        require(LabIndices.zone(.fli, 65) == .high, "FLI 65 alto")
        require(LabIndices.zone(.homaIR, 3.8) == .high, "HOMA-IR 3,8 alto (corte español)")

        let all = LabIndices.compute(results: results, waistCm: 84, bmi: 21.88)
        require(all.map(\.kind) == [.tyg, .tgHdl, .vai, .fli], "sin insulina no hay HOMA-IR; el resto sí")
        let noWaist = LabIndices.compute(results: results, waistCm: nil, bmi: 21.88)
        require(noWaist.map(\.kind) == [.tyg, .tgHdl], "VAI y FLI exigen cintura")
        require(LabIndices.missingInputs(results: results, waistCm: nil, bmi: 21.88).count == 2,
                "avisa de cintura y de insulina")

        // Cuerpo el día de la analítica: la cintura más cercana dentro de ±21 días.
        let draw = Date(timeIntervalSince1970: 1_790_000_000)
        let day: TimeInterval = 86_400
        let waists = [DatedValue(date: draw.addingTimeInterval(-30 * day), value: 86),
                      DatedValue(date: draw.addingTimeInterval(-4 * day), value: 83.5),
                      DatedValue(date: draw.addingTimeInterval(9 * day), value: 83)]
        let fromHealth = LabBodyContext.resolve(date: draw, panelWaistCm: nil, panelWeightKg: 67,
                                                panelHeightCm: 175, profileHeightCm: 172,
                                                waistSamples: waists, weighIns: [])
        require(fromHealth.waistCm == 83.5, "elige la cintura más cercana")
        require(near(fromHealth.bmi, 21.88, 0.01), "IMC con la talla del informe, no la del perfil")
        let tooFar = LabBodyContext.resolve(date: draw, panelWaistCm: nil, panelWeightKg: nil,
                                            panelHeightCm: nil, profileHeightCm: 175,
                                            waistSamples: [waists[0]], weighIns: [])
        require(tooFar.waistCm == nil && tooFar.bmi == nil, "a más de 21 días no vale")
        let own = LabBodyContext.resolve(date: draw, panelWaistCm: 82, panelWeightKg: nil,
                                         panelHeightCm: nil, profileHeightCm: 175, waistSamples: waists,
                                         weighIns: [DatedValue(date: draw, value: 65.5)])
        require(own.waistCm == 82 && own.waistDate == nil, "la cintura del informe manda")
        require(near(own.bmi, 21.39, 0.01), "IMC con pesaje del día y talla del perfil")

        // Próxima analítica.
        let plan = LabPlan.nextDraw(latest: results, measured: Set(results.map(\.markerID)))
        let planIDs = plan.map(\.marker.id)
        require(planIDs.contains("alt") && planIDs.contains("mch"), "repite lo marcado")
        require(planIDs.contains("ck"), "GPT marcada pide CK")
        require(planIDs.firstIndex(of: "ck")! < planIDs.firstIndex(of: "lpa")!,
                "la CK va con las repeticiones, antes de lo nunca medido")
        require(plan.first { $0.marker.id == "mch" }?.reason == "Salió 32 pg, por encima del rango (27–31).",
                "el motivo da valor y rango")
        require(!planIDs.contains("glucose") && !planIDs.contains("tg") && !planIDs.contains("ast"),
                "no repite lo que salió bien")
        for id in ["b12", "folate", "tsh", "ferritin", "vitaminD", "lpa", "prolactin", "testosterone"] {
            require(planIDs.contains(id), "falta pedir \(id)")
        }
        require(plan.first(where: { $0.marker.id == "prolactin" })?.orderer == .endocrinologist,
                "la prolactina la pide el endocrino")
        require(plan.last?.kind == .optional, "lo opcional va al final")
        let firstEndo = plan.firstIndex { $0.orderer == .endocrinologist && $0.kind != .optional }!
        let lastGP = plan.lastIndex { $0.orderer == .gp && $0.kind != .optional }!
        require(lastGP < firstEndo, "primero cabecera, luego endocrino")
        let clean = LabPlan.nextDraw(latest: [.init(markerID: "alt", value: 25)], measured: ["alt"])
        require(!clean.map(\.marker.id).contains("ck"), "sin GPT alta no hace falta CK")
        require(LabPlan.prepTips(for: plan).count == 3, "ayunas, descanso del entreno y hora de las hormonas")

        // Resumen para el Coach.
        let text = LabSummary.coachText(date: draw, source: "Empresa", fasting: true, trainedWithin72h: true,
                                        note: nil, results: results, indices: all, plan: plan)
        require(text.contains("TyG 7,4"), "el resumen lleva el TyG con coma decimal")
        require(text.contains("GPT 43 U/L [sobre objetivo]"), "el resumen marca la GPT")
        require(text.contains("endocrino: Prolactina"), "el resumen agrupa lo pendiente por médico")

        print("lab-math OK (\(LabCatalog.all.count) marcadores)")
    }
}
