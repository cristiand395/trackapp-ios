//
//  GoalSheet.swift
//  TrackApp-IOS
//
//  Sheet "Tu objetivo" (§12.2): peso y grasa en 2 columnas (una fila) con wheel
//  pickers lado a lado + fecha (con "Usar óptima"). Edita el formulario; la
//  persistencia ocurre en "Guardar ajustes".
//

import SwiftUI

struct GoalSheet: View {
    let currentWeightKg: Double?
    let currentFatPct: Double?
    /// Grasa con la que se calcula la masa magra (BIA + Navy), igual que en Ajustes.
    var workingFatPct: Double? = nil

    @Binding var goalWeightKg: Double
    @Binding var goalFatPct: Int
    @Binding var goalDate: Date
    @Binding var useOptimalDate: Bool

    @Environment(\.dismiss) private var dismiss

    private var base: Double { currentWeightKg ?? 70 }
    private var wMin: Double { max(40, (base - 15).rounded()) }
    private var wMax: Double { (base + 20).rounded() }
    private var weightValues: [Double] { Array(stride(from: wMin, through: wMax, by: 0.5)) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // Peso y grasa objetivo: 2 columnas, una fila.
                    HStack(alignment: .top, spacing: 12) {
                        wheelColumn(
                            title: "Peso objetivo",
                            sub: currentWeightKg.map { "actual \(Fmt.decimal($0, places: 1)) kg" } ?? "kg"
                        ) {
                            Picker("Peso", selection: $goalWeightKg) {
                                ForEach(weightValues, id: \.self) { w in
                                    Text(Fmt.decimal(w, places: 1) + " kg").tag(w)
                                }
                            }
                            .pickerStyle(.wheel)
                        }

                        wheelColumn(
                            title: "Grasa objetivo",
                            sub: currentFatPct.map { "actual \(Fmt.decimal($0, places: 1))%" } ?? "% grasa"
                        ) {
                            Picker("Grasa", selection: $goalFatPct) {
                                ForEach(8...30, id: \.self) { p in
                                    Text("\(p)%").tag(p)
                                }
                            }
                            .pickerStyle(.wheel)
                        }
                    }

                    if let note = coherenceNote {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.body(12)).foregroundStyle(Color.carbs)
                            Text(note).font(.body(12)).foregroundStyle(Color.mutedForeground)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.carbs.opacity(0.10), in: .rect(cornerRadius: Radius.base))
                    }

                    // Fecha
                    VStack(alignment: .leading, spacing: 12) {
                        Text("FECHA OBJETIVO")
                            .font(.body(11, weight: .semibold))
                            .tracking(0.8)
                            .foregroundStyle(Color.mutedForeground)
                        Card {
                            VStack(alignment: .leading, spacing: 12) {
                                DatePicker("Fecha objetivo", selection: Binding(
                                    get: { goalDate },
                                    set: { goalDate = $0; useOptimalDate = false }
                                ), in: Date()..., displayedComponents: .date)
                                    .labelsHidden()

                                Divider().overlay(Color.hairline)

                                Button {
                                    goalDate = AdaptiveGoal.optimalGoalDate(
                                        weightKg: base, targetWeightKg: goalWeightKg, now: Date())
                                    useOptimalDate = true
                                } label: {
                                    Label("Usar óptima", systemImage: "sparkles")
                                        .font(.body(14, weight: .medium))
                                        .foregroundStyle(Color.brandText)
                                }
                                .buttonStyle(.plain)

                                if useOptimalDate {
                                    Text("Fecha óptima (modo auto): se recalcula sola.")
                                        .font(.body(12))
                                        .foregroundStyle(Color.mutedForeground)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, Metrics.hPadding)
                .padding(.vertical, 20)
            }
            .background(Color.appBackground)
            .navigationTitle("Tu objetivo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
    }

    /// Aviso en vivo mientras se giran los selectores.
    private var coherenceNote: String? {
        guard let w = currentWeightKg, let f = workingFatPct ?? currentFatPct,
              let issue = GoalCoherence.check(weightKg: w, fatPct: f, goalWeightKg: goalWeightKg,
                                              goalFatPct: Double(goalFatPct)) else { return nil }
        return GoalCoherence.message(issue, goalFatPct: goalFatPct)
    }

    /// Columna con título arriba, wheel picker en tarjeta y subtítulo "actual …".
    private func wheelColumn<Content: View>(title: String, sub: String,
                                            @ViewBuilder picker: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.body(11, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(Color.mutedForeground)
            picker()
                .frame(height: 150)
                .frame(maxWidth: .infinity)
                .background(Color.card, in: .rect(cornerRadius: Radius.base))
                .overlay(RoundedRectangle(cornerRadius: Radius.base).strokeBorder(Color.hairline))
                .clipped()
            Text(sub)
                .font(.body(11))
                .foregroundStyle(Color.mutedForeground)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview {
    struct Wrap: View {
        @State var w = 67.5
        @State var f = 17
        @State var d = Date()
        @State var opt = false
        var body: some View {
            Color.clear.sheet(isPresented: .constant(true)) {
                GoalSheet(currentWeightKg: 65.55, currentFatPct: 17.7,
                          goalWeightKg: $w, goalFatPct: $f, goalDate: $d, useOptimalDate: $opt)
            }
        }
    }
    return Wrap()
}
