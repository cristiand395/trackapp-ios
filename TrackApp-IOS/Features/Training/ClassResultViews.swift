//
//  ClassResultViews.swift
//  TrackApp-IOS
//
//  Marcas de las clases de CrossFit o HIIT en el detalle de un entreno (sirve
//  para las sesiones que trae el Apple Watch): cada parte con su formato y su
//  marca, comparada con la última vez que salió el mismo entreno.
//

import SwiftData
import SwiftUI

struct ClassResultsCard: View {
    let workout: Workout
    @Query(sort: \Workout.date) private var all: [Workout]
    @Environment(\.modelContext) private var context
    @State private var editing: ClassResult?

    /// Marca anterior del mismo entreno (mismo nombre y formato) en una sesión anterior.
    private func previous(_ r: ClassResult) -> (date: Date, result: ClassResult)? {
        for w in all.reversed() where w.date < workout.date && w.id != workout.id {
            if let p = w.classResults.first(where: { $0.isSameWorkout(as: r) }) { return (w.date, p) }
        }
        return nil
    }

    /// Nombres ya usados, para elegirlos con un toque.
    private var knownNames: [String] {
        var seen = Set<String>()
        return all.reversed().flatMap(\.classResults).compactMap { r in
            guard let name = r.name, let key = ClassResult.key(name), seen.insert(key).inserted else { return nil }
            return name
        }
    }

    var body: some View {
        let results = workout.classResults
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Clase").font(.display(22)).foregroundStyle(Color.appForeground)
                Spacer()
                Button { editing = ClassResult(format: .amrap) } label: {
                    Label("Añadir marca", systemImage: "plus")
                }
                .buttonStyle(ChipButtonStyle())
            }
            if results.isEmpty {
                Text("Apunta la marca del WOD (AMRAP, por tiempo, EMOM o Tabata) y la próxima vez verás si mejoras.")
                    .font(.body(13)).foregroundStyle(Color.mutedForeground)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(results) { r in
                Button { editing = r } label: { row(r) }.buttonStyle(.plain)
            }
        }
        .sheet(item: $editing) { r in
            ClassResultEditor(result: r, isNew: !results.contains { $0.id == r.id }, knownNames: knownNames,
                              onSave: save, onDelete: { delete(r) })
        }
    }

    private func row(_ r: ClassResult) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(r.format.label.uppercased())
                    .font(.body(11, weight: .bold)).tracking(0.8).foregroundStyle(Color.brandText)
                if let m = r.minutes { Text("\(m) min").font(.body(12)).foregroundStyle(Color.mutedForeground) }
                Spacer()
                Image(systemName: "pencil").font(.body(13)).foregroundStyle(Color.mutedForeground)
            }
            if let name = r.name, !name.isEmpty {
                Text(name).font(.body(16, weight: .semibold)).foregroundStyle(Color.appForeground)
            }
            if let score = r.score {
                Text(score).font(.display(24)).monospacedDigit().foregroundStyle(Color.appForeground)
            }
            if let m = r.movements, !m.isEmpty {
                Text(m).font(.body(14)).foregroundStyle(Color.mutedForeground)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let prev = previous(r) {
                comparison(r, prev)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.card, in: .rect(cornerRadius: Radius.base))
    }

    private func comparison(_ r: ClassResult, _ prev: (date: Date, result: ClassResult)) -> some View {
        let better = r.isBetter(than: prev.result)
        let worse = prev.result.isBetter(than: r)
        let (icon, tint, word): (String, Color, String) =
            better == true ? ("arrow.up.circle.fill", Color.protein, "mejor")
            : worse == true ? ("arrow.down.circle.fill", Color.carbs, "peor")
            : ("equal.circle.fill", Color.mutedForeground, "igual")
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: icon).foregroundStyle(tint)
            Text("Última vez (\(Fmt.shortDate(prev.date))): \(prev.result.score ?? "sin marca")")
                .foregroundStyle(Color.mutedForeground)
            if better != nil { Text("· \(word)").foregroundStyle(tint) }
        }
        .font(.body(13))
    }

    private func save(_ r: ClassResult) {
        var list = workout.classResults
        if let i = list.firstIndex(where: { $0.id == r.id }) { list[i] = r } else { list.append(r) }
        workout.classResults = list
        try? context.save()
    }

    private func delete(_ r: ClassResult) {
        workout.classResults = workout.classResults.filter { $0.id != r.id }
        try? context.save()
    }
}

struct ClassResultEditor: View {
    @State var result: ClassResult
    let isNew: Bool
    let knownNames: [String]
    let onSave: (ClassResult) -> Void
    let onDelete: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var timeText = ""

    init(result: ClassResult, isNew: Bool, knownNames: [String],
         onSave: @escaping (ClassResult) -> Void, onDelete: @escaping () -> Void) {
        _result = State(initialValue: result)
        _timeText = State(initialValue: result.timeSeconds.map(ClassResult.clock) ?? "")
        self.isNew = isNew
        self.knownNames = knownNames
        self.onSave = onSave
        self.onDelete = onDelete
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Picker("Formato", selection: $result.format) {
                        ForEach(ClassResult.Format.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Text(result.format.detail).font(.body(13)).foregroundStyle(Color.mutedForeground)
                        .fixedSize(horizontal: false, vertical: true)

                    field("Nombre (opcional)") {
                        TextField("Cindy, Murph, WOD del martes…", text: Binding(
                            get: { result.name ?? "" }, set: { result.name = $0.isEmpty ? nil : $0 }))
                    }
                    if !knownNames.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(knownNames, id: \.self) { n in
                                    Button(n) { result.name = n }.buttonStyle(ChipButtonStyle(selected: result.name == n))
                                }
                            }
                        }
                        .scrollClipDisabled()
                    }

                    HStack(spacing: 12) {
                        field(result.format == .forTime ? "Límite (min)" : "Duración (min)") { number($result.minutes) }
                        switch result.format {
                        case .amrap:
                            field("Rondas") { number($result.rounds) }
                            field("Reps sueltas") { number($result.reps) }
                        case .emom:
                            field("Minutos completados") { number($result.rounds) }
                        case .tabata:
                            field("Reps totales") { number($result.reps) }
                        case .forTime:
                            if result.capped {
                                field("Reps hechas") { number($result.reps) }
                            } else {
                                field("Tiempo (mm:ss)") {
                                    TextField("12:34", text: $timeText)
                                        .keyboardType(.numbersAndPunctuation)
                                        .onChange(of: timeText) { _, t in result.timeSeconds = ClassResult.seconds(t) }
                                }
                            }
                        case .other:
                            EmptyView()
                        }
                    }
                    if result.format == .forTime {
                        Toggle("Llegó el límite sin acabar", isOn: $result.capped).tint(Color.brand).font(.body(15))
                    }

                    field("Contenido") {
                        TextField("21-15-9 de thrusters y dominadas…", text: Binding(
                            get: { result.movements ?? "" }, set: { result.movements = $0.isEmpty ? nil : $0 }),
                                  axis: .vertical)
                            .lineLimit(2...6)
                    }

                    if !isNew {
                        Button("Borrar marca", role: .destructive) { onDelete(); dismiss() }
                            .buttonStyle(SecondaryButtonStyle())
                    }
                }
                .padding(.horizontal, Metrics.hPadding)
                .padding(.vertical, 16)
            }
            .background(Color.appBackground)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(isNew ? "Nueva marca" : "Marca")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") { onSave(cleaned); dismiss() }
                }
            }
        }
    }

    /// Sin campos que no pertenecen al formato elegido.
    private var cleaned: ClassResult {
        var r = result
        switch r.format {
        case .amrap: r.timeSeconds = nil; r.capped = false
        case .emom: r.reps = nil; r.timeSeconds = nil; r.capped = false
        case .tabata: r.rounds = nil; r.timeSeconds = nil; r.capped = false
        case .forTime: r.rounds = nil; if r.capped { r.timeSeconds = nil } else { r.reps = nil }
        case .other: r.rounds = nil; r.reps = nil; r.timeSeconds = nil; r.capped = false
        }
        r.name = r.name?.trimmingCharacters(in: .whitespaces)
        return r
    }

    private func field<C: View>(_ label: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.body(12, weight: .medium)).foregroundStyle(Color.mutedForeground)
            content()
                .font(.body(17, weight: .semibold))
                .padding(12)
                .background(Color.card, in: .rect(cornerRadius: Radius.base))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func number(_ value: Binding<Int?>) -> some View {
        TextField("–", value: value, format: .number)
            .keyboardType(.numberPad)
            .monospacedDigit()
    }
}
