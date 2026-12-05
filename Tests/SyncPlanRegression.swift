// Ejecuta: ./verify-sync-plan.sh
import Foundation
// Freno de borrado de CloudSync: un almacén vacío o casi vacío (migración
// fallida, permiso de Salud retirado) nunca debe vaciar Supabase.

@main
struct SyncPlanRegression {
    static func main() {
        var failed = 0
        func expect(_ label: String, _ ok: Bool) {
            if !ok { failed += 1; print("FALLA \(label)") }
        }
        func old(_ n: Int) -> [String: String] {
            Dictionary(uniqueKeysWithValues: (0..<n).map { ("id\($0)", "h\($0)") })
        }
        func rows(_ ids: Range<Int>, hash: (Int) -> String = { "h\($0)" }) -> [(id: String, hash: String)] {
            ids.map { ("id\($0)", hash($0)) }
        }

        // Sin cambios: nada que subir ni borrar.
        var p = SyncPlan.plan(old: old(40), rows: rows(0..<40), mirrorDeletes: true)
        expect("sin cambios", p.changed.isEmpty && p.gone.isEmpty && p.sent == old(40))

        // Una fila editada y otra nueva: se suben las dos.
        p = SyncPlan.plan(old: old(40), rows: rows(0..<41, hash: { $0 == 3 ? "nuevo" : "h\($0)" }), mirrorDeletes: true)
        expect("editada y nueva", Set(p.changed) == ["id3", "id40"] && p.gone.isEmpty && p.sent["id3"] == "nuevo")

        // Borrado normal (2 de 40): se borra allí y deja de estar apuntado.
        p = SyncPlan.plan(old: old(40), rows: rows(2..<40), mirrorDeletes: true)
        expect("borrado normal", p.gone == ["id0", "id1"] && p.sent["id0"] == nil)

        // Almacén vacío, también con pocas filas (por debajo del límite de 10):
        // no se borra nada y todo sigue apuntado.
        p = SyncPlan.plan(old: old(5), rows: [], mirrorDeletes: true)
        expect("almacén vacío", p.gone.isEmpty && p.sent == old(5))

        // Almacén nuevo con una comida apuntada: tampoco se borra lo de antes.
        p = SyncPlan.plan(old: old(2000), rows: [("nueva", "x")], mirrorDeletes: true)
        expect("almacén recién creado", p.gone.isEmpty && p.changed == ["nueva"] && p.sent.count == 2001)

        // Borrado masivo (más de un cuarto y más de 10): se frena.
        p = SyncPlan.plan(old: old(40), rows: rows(15..<40), mirrorDeletes: true)
        expect("borrado masivo", p.gone.isEmpty && p.sent.count == 40)

        // Justo en el límite (10 de 40, el máximo entre 10 y 40/4): se borra.
        p = SyncPlan.plan(old: old(40), rows: rows(10..<40), mirrorDeletes: true)
        expect("límite", p.gone.count == 10)

        // Sin reflejar borrados (totales diarios): nunca se borra.
        p = SyncPlan.plan(old: old(40), rows: rows(1..<40), mirrorDeletes: false)
        expect("sin reflejar borrados", p.gone.isEmpty && p.sent["id0"] == "h0")

        // Ids estables: son los que ya están en Supabase. Si cambian, todo se duplica allí.
        expect("stableID fijo", SyncPlan.stableID("steps-2026-01-01") == "416b75ab-8a69-4a0b-7d12-5188af79d124")

        if failed > 0 { print("\(failed) casos fallidos"); exit(1) }
        print("SyncPlan: 9 casos OK")
    }
}
