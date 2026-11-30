//
//  RepMaxSheet.swift
//  TrackApp-IOS
//
//  Pesos por porcentaje del RM, como en WodBuster: el 85 % de tu RM, tu 3RM…
//  con el peso exacto y el que se puede montar con el material del sitio.
//  Tocar un porcentaje lo pone en la siguiente serie vacía (o añade una).
//

import SwiftUI

struct RepMaxSheet: View {
    let name: String
    let oneRM: Double
    let date: Date
    let fromTest: Bool
    let grid: [Double]?
    let onPick: (Double) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("1RM \(Fmt.decimal(oneRM)) kg").font(.display(26)).foregroundStyle(Color.appForeground)
                        Text(fromTest ? "Toma de marcas del \(Fmt.shortDate(date))"
                             : "Mejor estimación de las últimas 8 semanas (\(Fmt.shortDate(date))). Haz una toma de marcas para fijarlo.")
                            .font(.body(13)).foregroundStyle(Color.mutedForeground)
                    }
                }
                Section("Porcentaje · toca para usarlo en la serie") {
                    ForEach(RepMax.percents, id: \.self) { pct in
                        let exact = oneRM * Double(pct) / 100
                        row("\(pct) %", exact: exact)
                    }
                }
                Section("Repeticiones máximas") {
                    ForEach([2, 3, 4, 5, 6, 8, 10, 12], id: \.self) { n in
                        row("\(n)RM", exact: RepMax.weight(reps: n, oneRM: oneRM))
                    }
                }
                Section {
                    Text("Misma fórmula que WodBuster (Lombardi): 1RM = peso × reps^0,1.")
                        .font(.body(12)).foregroundStyle(Color.mutedForeground)
                }
            }
            .navigationTitle(name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } } }
        }
    }

    private func row(_ label: String, exact: Double) -> some View {
        let load = RepMax.nearest(exact, grid: grid)
        return Button { onPick(load); dismiss() } label: {
            HStack {
                Text(label).font(.body(16, weight: .semibold)).foregroundStyle(Color.appForeground)
                    .frame(width: 64, alignment: .leading)
                Text("\(Fmt.decimal(exact)) kg").font(.body(15)).foregroundStyle(Color.mutedForeground).monospacedDigit()
                Spacer()
                Text("\(Fmt.decimal(load)) kg").font(.body(17, weight: .semibold)).foregroundStyle(Color.brandText).monospacedDigit()
                Image(systemName: "plus.circle.fill").foregroundStyle(Color.brand)
            }
        }
    }
}
