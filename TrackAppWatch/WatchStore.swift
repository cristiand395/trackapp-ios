//
//  WatchStore.swift
//  TrackAppWatch
//
//  Rutinas que manda el iPhone (con el objetivo de hoy) y envío de las sesiones
//  hechas. Se guarda la última copia: se entrena aunque el iPhone no esté cerca.
//  Las sesiones van con transferUserInfo: el sistema las guarda en cola hasta
//  que el iPhone las recoge. Al arrancar manda su número de build: el iPhone
//  avisa si no es el de la app del reloj que lleva dentro.
//

import Foundation
import Observation
import WatchConnectivity

@Observable
final class WatchStore: NSObject {
    static let shared = WatchStore()

    private(set) var routines: [SavedRoutine] = []
    private(set) var defaultRest = 90
    /// Sesiones enviadas que el iPhone aún no ha recogido.
    private(set) var pendingTransfers = 0
    /// Series de una sesión que no se llegó a guardar (la app se cerró a mitad).
    private(set) var leftover: WatchSessionResult?
    /// La última sesión guardada en el reloj, para verla después de terminar.
    private(set) var lastSession: WatchSessionResult?

    private static let cacheKey = "watch.routines"
    private static let restKey = "watch.defaultRest"
    private static let inProgressKey = "watch.inProgress"
    private static let lastSessionKey = "watch.lastSession"

    override private init() {
        super.init()
        routines = WatchMessage.decode([SavedRoutine].self, from: UserDefaults.standard.data(forKey: Self.cacheKey)) ?? []
        defaultRest = UserDefaults.standard.object(forKey: Self.restKey) as? Int ?? 90
        leftover = WatchMessage.decode(WatchSessionResult.self,
                                       from: UserDefaults.standard.data(forKey: Self.inProgressKey))
        lastSession = WatchMessage.decode(WatchSessionResult.self,
                                          from: UserDefaults.standard.data(forKey: Self.lastSessionKey))
    }

    /// Copia de la sesión en curso tras cada serie; nil al guardarla o descartarla.
    func saveInProgress(_ result: WatchSessionResult?) {
        UserDefaults.standard.set(result.flatMap { WatchMessage.encode($0) }, forKey: Self.inProgressKey)
    }

    /// Manda o borra la sesión que quedó a medias.
    func resolveLeftover(send: Bool) {
        if send, let leftover { self.send(leftover) }
        leftover = nil
        saveInProgress(nil)
    }

    func activate() {
        guard WCSession.isSupported(), WCSession.default.delegate == nil else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func send(_ result: WatchSessionResult) {
        guard let data = WatchMessage.encode(result) else { return }
        WCSession.default.transferUserInfo([WatchMessage.resultKey: data])
        lastSession = result
        UserDefaults.standard.set(data, forKey: Self.lastSessionKey)
        pendingTransfers = WCSession.default.outstandingUserInfoTransfers.count
    }

    fileprivate func apply(data: Data?, rest: Int?) {
        guard let data, let list = WatchMessage.decode([SavedRoutine].self, from: data) else { return }
        routines = list
        UserDefaults.standard.set(data, forKey: Self.cacheKey)
        if let rest {
            defaultRest = rest
            UserDefaults.standard.set(rest, forKey: Self.restKey)
        }
    }

    fileprivate func refreshPending() {
        pendingTransfers = WCSession.default.outstandingUserInfoTransfers.count
    }
}

extension WatchStore: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                             error: Error?) {
        if activationState == .activated {
            let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? WatchMessage.unstampedBuild
            try? session.updateApplicationContext([WatchMessage.buildKey: build])
        }
        let context = session.receivedApplicationContext
        let data = context[WatchMessage.routinesKey] as? Data
        let rest = context[WatchMessage.defaultRestKey] as? Int
        Task { @MainActor in
            self.apply(data: data, rest: rest)
            self.refreshPending()
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let data = applicationContext[WatchMessage.routinesKey] as? Data
        let rest = applicationContext[WatchMessage.defaultRestKey] as? Int
        Task { @MainActor in self.apply(data: data, rest: rest) }
    }

    /// Si el envío falla, la sesión vuelve como «Sesión a medias» (su copia local
    /// ya se borró al enviarla): así se puede reenviar en vez de perderla.
    nonisolated func session(_ session: WCSession, didFinish userInfoTransfer: WCSessionUserInfoTransfer, error: Error?) {
        let failed = error != nil ? userInfoTransfer.userInfo[WatchMessage.resultKey] as? Data : nil
        Task { @MainActor in
            self.refreshPending()
            if let result = WatchMessage.decode(WatchSessionResult.self, from: failed) {
                self.leftover = result
                self.saveInProgress(result)
            }
        }
    }
}
