//
//  MealsWeekStrip.swift
//  TrackApp-IOS
//
//  Selector de día para la sección Comidas de Hoy: semana (lunes–domingo) con
//  flechas para ir a la semana anterior completa o a la siguiente completa, y
//  siete chips de día con las kcal registradas. Rango fijo: semana pasada,
//  esta semana y la próxima.
//

import SwiftUI
import SwiftData

enum MealsWeekRange {
    /// Semanas navegables relativas a la actual.
    static let offsets = -1...1

    /// Uno para toda la app: crearlo en cada acceso (varios por chip y uno por
    /// comida al sumar kcal) era lo más caro de pintar la tira.
    static let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .autoupdatingCurrent
        cal.locale = Locale(identifier: "es_ES")
        cal.firstWeekday = 2   // lunes
        return cal
    }()

    /// Lunes (00:00) de la semana que contiene `date`.
    static func monday(of date: Date) -> Date {
        let cal = calendar
        return cal.dateInterval(of: .weekOfYear, for: date)?.start ?? cal.startOfDay(for: date)
    }

    static func weekOffset(of day: Date, now: Date = .now) -> Int {
        let cal = calendar
        return cal.dateComponents([.weekOfYear], from: monday(of: now), to: monday(of: day)).weekOfYear ?? 0
    }

    /// Límites [inicio, fin) de todo el rango navegable.
    static func bounds(now: Date = .now) -> (Date, Date) {
        let cal = calendar
        let thisMonday = monday(of: now)
        let start = cal.date(byAdding: .weekOfYear, value: offsets.lowerBound, to: thisMonday) ?? thisMonday
        let end = cal.date(byAdding: .weekOfYear, value: offsets.upperBound + 1, to: thisMonday) ?? thisMonday
        return (start, end)
    }

    static func days(ofWeekOffset offset: Int, now: Date = .now) -> [Date] {
        let cal = calendar
        let monday = cal.date(byAdding: .weekOfYear, value: offset, to: monday(of: now)) ?? now
        return (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: monday) }
    }
}

struct MealsWeekStrip: View {
    @Environment(HealthMetricsStore.self) private var health
    /// Inicio (00:00) del día seleccionado.
    @Binding var selectedDay: Date

    /// Comidas de las tres semanas navegables, para las kcal de cada chip.
    @Query private var meals: [FoodLog]

    init(selectedDay: Binding<Date>) {
        _selectedDay = selectedDay
        let (start, end) = MealsWeekRange.bounds()
        _meals = Query(filter: #Predicate<FoodLog> { $0.loggedAt >= start && $0.loggedAt < end })
    }

    private var cal: Calendar { MealsWeekRange.calendar }
    private var offset: Int { MealsWeekRange.weekOffset(of: selectedDay) }
    private var days: [Date] { MealsWeekRange.days(ofWeekOffset: offset) }

    private var kcalByDay: [Date: Int] {
        meals.reduce(into: [:]) { acc, meal in
            acc[cal.startOfDay(for: meal.loggedAt), default: 0] += meal.kcal
        }
    }

    private func weekTitle(_ offset: Int) -> String {
        switch offset {
        case ..<0: "Semana pasada"
        case 0: "Esta semana"
        default: "Semana próxima"
        }
    }

    var body: some View {
        // Una sola pasada por render: antes cada chip volvía a sumar las tres semanas.
        let offset = offset, days = days, kcalByDay = kcalByDay
        let weekRangeText = days.first.flatMap { first in
            days.last.map { "\(Fmt.shortDate(first)) – \(Fmt.shortDate($0))" }
        } ?? ""
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                arrow("chevron.left", label: "Semana anterior", delta: -1,
                      enabled: offset > MealsWeekRange.offsets.lowerBound)
                Spacer(minLength: 0)
                VStack(spacing: 1) {
                    Text(weekTitle(offset))
                        .font(.body(14, weight: .semibold))
                        .foregroundStyle(Color.appForeground)
                    subtitle(weekRangeText)
                        .font(.body(11))
                        .foregroundStyle(Color.mutedForeground)
                }
                Spacer(minLength: 0)
                arrow("chevron.right", label: "Semana siguiente", delta: 1,
                      enabled: offset < MealsWeekRange.offsets.upperBound)
            }

            HStack(spacing: 4) {
                ForEach(days, id: \.self) { day in
                    dayChip(day, kcal: kcalByDay[day])
                }
            }

            if !cal.isDateInToday(selectedDay) {
                Button("Volver a hoy") { select(cal.startOfDay(for: .now)) }
                    .font(.body(12, weight: .medium))
                    .foregroundStyle(Color.brandText)
                    .buttonStyle(.plain)
            }
        }
    }

    /// "7 – 13 dic · Actualizado 07:12", como en Sueño: sin fila de cabecera, la
    /// hora del último refresco y el aviso de caducidad de la firma van aquí.
    private func subtitle(_ range: String) -> Text {
        var text = Text(range)
        if let last = health.lastRefreshedAt {
            text = text + Text(" · Actualizado " + (cal.isDateInToday(last) ? Fmt.time(last) : Fmt.shortDate(last)))
        }
        // Solo cuando toca renovarla: el resto de días no aporta nada.
        if let days = BuildExpiry.daysLeft(), days <= BuildExpiry.warningThresholdDays {
            let label = days < 0 ? "Firma caducada" : days == 0 ? "Caduca hoy" : "Caduca en \(days) d"
            text = text + Text(" · " + label).foregroundStyle(Color.destructive)
        }
        return text
    }

    private func arrow(_ symbol: String, label: String, delta: Int, enabled: Bool) -> some View {
        Button {
            // Misma posición en la semana destino (martes → martes).
            if let target = cal.date(byAdding: .weekOfYear, value: delta, to: selectedDay) {
                select(target)
            }
        } label: {
            Image(systemName: symbol)
                .font(.body(15, weight: .semibold))
                .frame(width: 36, height: 36)
                .background(Color.card, in: .circle)
                .foregroundStyle(enabled ? Color.appForeground : Color.mutedForeground.opacity(0.4))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }

    private func dayChip(_ day: Date, kcal: Int?) -> some View {
        let isSelected = cal.isDate(day, inSameDayAs: selectedDay)
        let isToday = cal.isDateInToday(day)
        let letter = day.formatted(.dateTime.weekday(.abbreviated).locale(cal.locale ?? .current))
            .prefix(2).capitalized
        return Button { select(day) } label: {
            VStack(spacing: 3) {
                Text(letter)
                    .font(.body(11, weight: .medium))
                Text("\(cal.component(.day, from: day))")
                    .font(.body(16, weight: .semibold))
                    .monospacedDigit()
                Text(kcal.map { Fmt.int($0) } ?? "·")
                    .font(.body(9))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .opacity(isSelected ? 0.9 : 0.7)
            }
            .foregroundStyle(isSelected ? Color.primaryForeground
                             : isToday ? Color.brandText : Color.appForeground)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(isSelected ? Color.brand : Color.card, in: .rect(cornerRadius: Radius.base))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Fmt.longDate(day) + (kcal.map { ", \($0) kcal" } ?? ", sin comidas"))
    }

    private func select(_ day: Date) {
        withAnimation(.snappy(duration: 0.2)) { selectedDay = cal.startOfDay(for: day) }
    }
}
