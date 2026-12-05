//
//  SyncPlan.swift
//  TrackApp-IOS
//
//  Qué subir y qué borrar en Supabase en cada sincronización (CloudSync.push),
//  separado del cliente para poder probarlo (verify-sync-plan.sh). El freno de
//  borrado es lo único que impide vaciar Supabase cuando el almacén del iPhone
//  se queda vacío: no lo cambies sin cambiar también el test.
//

import Foundation
import CryptoKit

nonisolated enum SyncPlan {
    /// UUID estable para filas que no tienen uno propio (totales diarios, tensión,
    /// resultados de analítica, medicamentos). Si cambia, cada fila se sube con un id
    /// nuevo y el freno de borrado deja las viejas: todo queda duplicado en Supabase.
    static func stableID(_ text: String) -> String {
        let hex = SHA256.hash(data: Data(text.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
        let c = Array(hex)
        return [c[0..<8], c[8..<12], c[12..<16], c[16..<20], c[20..<32]].map { String($0) }.joined(separator: "-")
    }

    struct Plan: Equatable {
        /// Ids nuevos o con huella distinta: van en el upsert.
        var changed: [String]
        /// Ids que se borran allí.
        var gone: [String]
        /// Huellas que quedan apuntadas como enviadas si todo va bien.
        var sent: [String: String]
    }

    /// `old` es id → huella de lo último enviado; `rows`, lo que hay ahora aquí.
    /// Si desaparece de golpe mucho (almacén apartado tras una migración fallida,
    /// permiso de Salud retirado), no se borra nada: es más probable un fallo que
    /// un borrado de verdad. Lo desaparecido sigue apuntado por si vuelve.
    static func plan(old: [String: String], rows: [(id: String, hash: String)], mirrorDeletes: Bool) -> Plan {
        var sent: [String: String] = [:]
        var changed: [String] = []
        for row in rows {
            sent[row.id] = row.hash
            if old[row.id] != row.hash { changed.append(row.id) }
        }
        var gone = old.keys.filter { sent[$0] == nil }.sorted()
        if !mirrorDeletes || rows.isEmpty || gone.count > max(10, old.count / 4) {
            for id in gone { sent[id] = old[id] }
            gone = []
        }
        return Plan(changed: changed, gone: gone, sent: sent)
    }
}
