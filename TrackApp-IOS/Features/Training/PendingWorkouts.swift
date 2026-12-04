//
//  PendingWorkouts.swift
//  TrackApp-IOS
//
//  Entrenos sin guardar (libres o de una rutina guardada): se copian a disco con
//  cada serie y salen en Entreno para seguir, aunque la app se cierre o la hoja
//  se baje sin querer. Se quitan al guardar o descartar la sesión.
//

import Foundation
import Observation
import SwiftUI

@Observable
final class PendingWorkouts {
    static let shared = PendingWorkouts()

    private(set) var list: [WorkoutDraft.Backup]
    private static let key = "workout.pending"

    private init() {
        list = WatchMessage.decode([WorkoutDraft.Backup].self, from: UserDefaults.standard.data(forKey: Self.key)) ?? []
    }

    /// Sin ninguna serie hecha no se guarda nada.
    func keep(_ backup: WorkoutDraft.Backup) {
        guard backup.setsDone > 0 else { remove(backup.id); return }
        if let i = list.firstIndex(where: { $0.id == backup.id }) { list[i] = backup } else { list.append(backup) }
        persist()
    }

    func remove(_ id: UUID) {
        guard list.contains(where: { $0.id == id }) else { return }
        list.removeAll { $0.id == id }
        persist()
    }

    private func persist() {
        UserDefaults.standard.set(list.isEmpty ? nil : WatchMessage.encode(list), forKey: Self.key)
    }
}

/// Aparte de TrainingView: así solo se redibuja esto mientras apuntas series.
struct PendingWorkoutRows: View {
    var onOpen: (WorkoutDraft) -> Void

    var body: some View {
        ForEach(PendingWorkouts.shared.list) { b in
            Button { onOpen(WorkoutDraft(b)) } label: {
                Card {
                    HStack(spacing: 12) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.body(18)).foregroundStyle(Color.brand)
                            .frame(width: 40, height: 40)
                            .background(Color.brand.opacity(0.12), in: .rect(cornerRadius: 12))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Sin guardar: \(WorkoutDraft(b).autoName)")
                                .font(.body(15, weight: .semibold)).foregroundStyle(Color.appForeground)
                            Text("\(Fmt.shortDate(b.date)) · \(b.setsDone) serie\(b.setsDone == 1 ? "" : "s") · toca para seguir")
                                .font(.body(12)).foregroundStyle(Color.brandText)
                        }
                        Spacer()
                        Menu {
                            Button("Descartar", systemImage: "trash", role: .destructive) { PendingWorkouts.shared.remove(b.id) }
                        } label: { EllipsisCircle() }
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }
}
