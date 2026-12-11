//
//  RepMaxView.swift
//  TrackApp-IOS
//
//  Ficha de RM de un ejercicio, como la de WodBuster: tabla de nRM y porcentajes
//  del RM de referencia (peso exacto y el que se puede montar en el sitio), botón
//  para apuntar un resultado a mano y el historial, una fila por entreno.
//  También la lista «Mis RM» con el 1RM de cada ejercicio con peso.
//

import SwiftData
import SwiftUI

/// Kilos con hasta un decimal: «86,2», «75».
private func kg1(_ v: Double) -> String {
    v.formatted(.number.precision(.fractionLength(0...1)).grouping(.never).locale(Locale(identifier: "es_ES")))
}

struct RepMaxView: View {
    let exerciseID: UUID
    let name: String
    let grid: [Double]?
    /// Con él, tocar un peso lo usa en la serie (y cierra la hoja).
    var onPick: ((Double) -> Void)?

    @Environment(\.modelContext) private var context
    @State private var data: [(workout: Workout, session: ExerciseProgression.Session)] = []
    @State private var adding = false

    private var sessions: [ExerciseProgression.Session] { data.map(\.session) }
    private var rows: [ExerciseRecords.RMRow] { ExerciseRecords.rmHistory(sessions) }
    private var reference: (kg: Double, date: Date, fromTest: Bool)? { ExerciseRecords.tableRM(sessions) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let ref = reference {
                    Card { header(ref) }
                } else {
                    Text("Aún no hay series con peso de 1 a 12 reps. Apunta un resultado o haz una toma de marcas.")
                        .font(.body(13)).foregroundStyle(Color.mutedForeground)
                }
                Button { adding = true } label: { Label("Añadir resultado", systemImage: "plus") }
                    .buttonStyle(SecondaryButtonStyle())
                if !rows.isEmpty {
                    SectionHeader("Historial")
                    Card { history }
                    Text("Una fila por entreno: su mejor serie de 1 a 12 reps y el 1RM que da. Los resultados añadidos a mano se borran manteniendo pulsada la fila.")
                        .font(.body(12)).foregroundStyle(Color.mutedForeground)
                }
            }
            .padding(16)
            .frame(maxWidth: Metrics.contentMaxWidth)
            .frame(maxWidth: .infinity)
        }
        .background(Color.appBackground)
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: load)
        .sheet(isPresented: $adding, onDismiss: load) {
            AddRMResultSheet(exerciseID: exerciseID, name: name)
        }
    }

    private func load() {
        data = TrainingHistory.sessionsWithWorkouts(exerciseID: exerciseID, context: context)
    }

    // MARK: Tabla

    private func header(_ ref: (kg: Double, date: Date, fromTest: Bool)) -> some View {
        let row = rows.first { $0.date == ref.date }
        let set = row.map { "\($0.reps) × \(kg1($0.weightKg)) kg" } ?? ""
        return VStack(alignment: .leading, spacing: 4) {
            Text("1RM \(kg1(ref.kg)) kg").font(.display(30)).foregroundStyle(Color.appForeground)
            Text(ref.fromTest ? "Toma de marcas: \(set) el \(Fmt.shortDate(ref.date))"
                 : ref.date < .now.addingTimeInterval(-56 * 86_400) ? "Último resultado: \(set) el \(Fmt.shortDate(ref.date))"
                 : "Mejor de las últimas 8 semanas: \(set) el \(Fmt.shortDate(ref.date))")
                .font(.body(13)).foregroundStyle(Color.mutedForeground)
            table(ref.kg).padding(.top, 8)
            Text(onPick == nil ? "Arriba el peso exacto; debajo, el que puedes montar en el sitio."
                 : "Arriba el peso exacto; debajo, el que puedes montar. Toca uno para usarlo.")
                .font(.body(12)).foregroundStyle(Color.mutedForeground)
                .padding(.top, 4)
        }
    }

    private func table(_ oneRM: Double) -> some View {
        let reps = (1...6).map { ("\($0)RM", RepMax.weight(reps: $0, oneRM: oneRM)) }
        let pcts = RepMax.percents.map { ("\($0) %", oneRM * Double($0) / 100) }
        let all = reps + pcts
        // Por cada fila de 6: etiquetas y después pesos. Ids únicos para que no se repitan entre filas.
        let rows = stride(from: 0, to: all.count, by: 6).map { Array(all[$0..<min($0 + 6, all.count)]) }
        let cells: [(id: Int, label: String?, kg: Double?)] = rows.enumerated().flatMap { r, chunk in
            (0..<6).map { (r * 12 + $0, $0 < chunk.count ? chunk[$0].0 : "", nil as Double?) }
                + (0..<6).map { (r * 12 + 6 + $0, nil as String?, $0 < chunk.count ? chunk[$0].1 : nil) }
        }
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 6), spacing: 3) {
            ForEach(cells, id: \.id) { c in
                if let label = c.label {
                    Text(label).font(.body(11, weight: .medium)).foregroundStyle(Color.mutedForeground).padding(.top, 6)
                } else if let kg = c.kg {
                    cell(kg)
                } else {
                    Color.clear.frame(height: 1)
                }
            }
        }
    }

    private func cell(_ exact: Double) -> some View {
        let load = RepMax.nearest(exact, grid: grid)
        let label = VStack(spacing: 1) {
            Text(kg1(exact)).font(.body(13, weight: .semibold)).foregroundStyle(Color.appForeground)
            Text(kg1(load)).font(.body(11, weight: .semibold)).foregroundStyle(Color.brandText)
        }
        .monospacedDigit()
        .frame(maxWidth: .infinity)
        .padding(.vertical, 5)
        .background(Color.muted, in: .rect(cornerRadius: 6))
        return Group {
            if let onPick {
                Button { onPick(load) } label: { label }.buttonStyle(.plain)
            } else {
                label
            }
        }
        .accessibilityLabel("\(kg1(exact)) kilos, montable \(kg1(load))")
    }

    // MARK: Historial

    private var history: some View {
        let ref = reference?.date
        return VStack(spacing: 0) {
            historyRow("FECHA", "REPS", "PESO", "1RM", style: .header)
            ForEach(rows, id: \.session) { r in
                Divider().overlay(Color.hairline)
                historyRow(r.date.formatted(.dateTime.day(.twoDigits).month(.twoDigits).year()) + (r.isTest ? " 🏆" : ""),
                           "\(r.reps)", "\(kg1(r.weightKg)) kg", "\(kg1(r.oneRM)) kg",
                           style: r.date == ref ? .current : .normal)
                    .contextMenu {
                        if r.isTest, data[r.session].workout.kind == .marcas {
                            Button("Borrar resultado", systemImage: "trash", role: .destructive) { delete(r) }
                        }
                    }
            }
        }
    }

    private enum RowStyle { case header, current, normal }

    private func historyRow(_ a: String, _ b: String, _ c: String, _ d: String, style: RowStyle) -> some View {
        let font: Font = style == .header ? .body(11, weight: .medium) : .body(14, weight: style == .current ? .semibold : .regular)
        let color: Color = style == .header ? .mutedForeground : style == .current ? .brandText : .appForeground
        return HStack {
            Text(a).frame(maxWidth: .infinity, alignment: .leading)
            Text(b).frame(width: 40, alignment: .trailing)
            Text(c).frame(width: 70, alignment: .trailing)
            Text(d).frame(width: 74, alignment: .trailing)
        }
        .font(font).foregroundStyle(color).monospacedDigit()
        .padding(.vertical, 9)
        .contentShape(.rect)
    }

    /// Borra el resultado de este ejercicio de la toma de marcas; si no queda nada en ella, el entreno entero.
    private func delete(_ r: ExerciseRecords.RMRow) {
        let workout = data[r.session].workout
        for set in workout.sets where set.exerciseID == exerciseID { context.delete(set) }
        if workout.sets.allSatisfy({ $0.exerciseID == exerciseID }) { context.delete(workout) }
        try? context.save()
        load()
    }
}

/// La ficha en una hoja (desde un entreno o una rutina guiada).
struct RepMaxSheet: View {
    let exerciseID: UUID
    let name: String
    let grid: [Double]?
    let onPick: (Double) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            RepMaxView(exerciseID: exerciseID, name: name, grid: grid) { kg in onPick(kg); dismiss() }
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } } }
        }
    }
}

/// Apunta una marca a mano (de otro sitio o de antes de usar la app) como toma de marcas.
private struct AddRMResultSheet: View {
    let exerciseID: UUID
    let name: String

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date.now
    @State private var weight: Double?
    @State private var reps = 1
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Fecha", selection: $date, in: ...Date.now, displayedComponents: .date)
                TextField("Peso (kg)", value: $weight, format: .number)
                    .keyboardType(.decimalPad)
                Stepper("Repeticiones: \(reps)", value: $reps, in: 1...12)
                if let w = weight, let rm = RepMax.oneRM(weightKg: w, reps: reps) {
                    Text("1RM: \(kg1(rm)) kg").foregroundStyle(Color.mutedForeground)
                }
                if let error { Text(error).foregroundStyle(Color.destructive) }
            }
            .navigationTitle(name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar", action: save).disabled((weight ?? 0) <= 0)
                }
            }
        }
        .halfSheet()
    }

    private func save() {
        let id = exerciseID
        guard let w = weight, w > 0,
              let ex = try? context.fetch(FetchDescriptor<GymExercise>(predicate: #Predicate { $0.id == id })).first
        else { return }
        var entry = DraftExercise(bank: ex)
        entry.sets = [DraftSet(reps: reps, weightKg: w)]
        do {
            _ = try WorkoutDraft(name: "Toma de marcas", kind: .marcas, date: date, entries: [entry]).save(context: context)
            dismiss()
        } catch {
            self.error = "No se pudo guardar: \(error.localizedDescription)"
        }
    }
}

// MARK: - Mis RM

struct MyRMsView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppSettings.self) private var settings
    @Query(sort: \GymExercise.name) private var exercises: [GymExercise]
    @State private var items: [(exercise: GymExercise, kg: Double, date: Date, fromTest: Bool)] = []
    @State private var search = ""

    var body: some View {
        let shown = search.trimmingCharacters(in: .whitespaces).isEmpty ? items
            : items.filter { GymExercise.search(search, in: [$0.exercise]).isEmpty == false }
        let dumbbells = shown.filter { $0.exercise.equipment == .mancuernas }
        let rest = shown.filter { $0.exercise.equipment != .mancuernas }
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                TextField("Buscar ejercicio", text: $search)
                    .autocorrectionDisabled()
                    .font(.body(15))
                    .padding(12)
                    .background(Color.card, in: .rect(cornerRadius: Radius.base))
                    .overlay(RoundedRectangle(cornerRadius: Radius.base).strokeBorder(Color.hairline))
                if items.isEmpty {
                    Text("Aún no hay RM: salen al hacer series con peso de 1 a 12 reps.")
                        .font(.body(13)).foregroundStyle(Color.mutedForeground)
                }
                if !rest.isEmpty { section("Barra, máquinas y otros", rest) }
                if !dumbbells.isEmpty { section("Mancuernas · kg por mancuerna", dumbbells) }
                Text("El RM es el de tu última toma de marcas; si no hay, el mejor de las últimas 8 semanas (un día flojo no lo baja), y si no entrenaste en ese tiempo, el último resultado.")
                    .font(.body(12)).foregroundStyle(Color.mutedForeground)
            }
            .padding(16)
            .frame(maxWidth: Metrics.contentMaxWidth)
            .frame(maxWidth: .infinity)
        }
        .background(Color.appBackground)
        .navigationTitle("Mis RM")
        .onAppear(perform: load)
    }

    private func section(_ title: String, _ list: [(exercise: GymExercise, kg: Double, date: Date, fromTest: Bool)]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title)
            Card(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(Array(list.enumerated()), id: \.element.exercise.id) { i, item in
                        if i > 0 { Divider().overlay(Color.hairline).padding(.leading, 14) }
                        NavigationLink {
                            RepMaxView(exerciseID: item.exercise.id, name: item.exercise.name,
                                       grid: LoadGrid.weights(equipment: item.exercise.equipment, exerciseID: item.exercise.id,
                                                              isBodyweight: item.exercise.kind == .calistenia,
                                                              at: settings.training.activePlace))
                        } label: { row(item) }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func row(_ item: (exercise: GymExercise, kg: Double, date: Date, fromTest: Bool)) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.exercise.name).font(.body(15, weight: .semibold)).foregroundStyle(Color.appForeground)
                Label(item.fromTest ? "Toma de marcas · \(Fmt.shortDate(item.date))" : "Estimado · \(Fmt.shortDate(item.date))",
                      systemImage: item.fromTest ? "trophy.fill" : "chart.line.uptrend.xyaxis")
                    .font(.body(12)).foregroundStyle(Color.mutedForeground)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 0) {
                Text("\(kg1(item.kg)) kg").font(.display(19)).foregroundStyle(Color.appForeground).monospacedDigit()
                Text("1RM").font(.body(10)).foregroundStyle(Color.mutedForeground)
            }
            Image(systemName: "chevron.right").font(.body(13)).foregroundStyle(Color.mutedForeground)
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .contentShape(.rect)
    }

    private func load() {
        let d = FetchDescriptor<WorkoutSetEntry>(predicate: #Predicate { !$0.isWarmup })
        let ids = Set(((try? context.fetch(d)) ?? []).filter { ($0.weightKg ?? 0) > 0 }.compactMap(\.exerciseID))
        items = exercises.filter { ids.contains($0.id) }.compactMap { ex in
            ExerciseRecords.tableRM(TrainingHistory.sessions(exerciseID: ex.id, context: context))
                .map { (ex, $0.kg, $0.date, $0.fromTest) }
        }
    }
}
