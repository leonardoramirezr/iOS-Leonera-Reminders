import Foundation

/// Regla de repetición de un recordatorio.
///
/// Cubre las formas que aparecen en la exportación de Due:
/// "Diariamente 23:00", "Todos los sábados 8:00", "7mo de cada mes a las 20:00",
/// "1er de cada 2 meses a las 9:00" y "Todos los 8 nov, 20:20"; además de cada N horas,
/// varios días de la semana, el último día del mes y un día de la semana del mes ("último domingo de cada mes").
///
/// La regla guarda su propia hora/día; la fecha límite del recordatorio es sólo la ocurrencia
/// actual (que puede haberse movido o pospuesto) y no altera la regla.
struct RepeatRule: Codable, Hashable, Sendable {
    enum Frequency: String, Codable, CaseIterable, Sendable, Identifiable {
        case hourly, daily, weekly, monthly, yearly
        var id: String { rawValue }
    }

    var frequency: Frequency
    /// Cada cuántas unidades se repite (1 = cada hora/día/semana/mes/año).
    var interval: Int
    /// `.hourly`: minutes added to the `interval` hours, so "every 2 hours and 30 minutes" is 2 and 30 (0…59).
    var intervalMinutes: Int
    /// Hour of the day. In `.hourly` with a `start`, the hour of the start.
    var hour: Int
    /// Minute. In `.hourly` with a `start`, the minute of the start; in an hourly rule without one, the minute of each hour.
    var minute: Int
    /// Días de la semana para `.weekly`, con la numeración de `Calendar` (1 = domingo … 7 = sábado).
    var weekdays: Set<Int>
    /// Día del mes para `.monthly` y `.yearly` (1…31; se ajusta a la duración del mes).
    var dayOfMonth: Int
    /// `.monthly`: el último día de cada mes en lugar de `dayOfMonth`.
    var lastDayOfMonth: Bool
    /// `.monthly`: cuál `ordinalWeekday` del mes en lugar de `dayOfMonth` (p. ej. "el 2.º martes").
    /// 1…4 = primero a cuarto; -1 = último, -2 = penúltimo, -3 = antepenúltimo; 0 = no se usa.
    var weekdayOrdinal: Int
    /// Día de la semana para `weekdayOrdinal`, con la numeración de `Calendar` (1 = domingo … 7 = sábado).
    var ordinalWeekday: Int
    /// Mes (1…12) para `.yearly`.
    var month: Int
    /// `.hourly`: the moment the hours start being counted from. The occurrences are the start, the start plus one
    /// interval, plus two, and so on, wherever the due date is: moving the due date does not move them.
    /// `nil` only in hourly rules saved before it existed, which counted from the hour of the due date
    /// (`pinningStart(to:calendar:)` gives them one).
    var start: Date?

    init(
        frequency: Frequency,
        interval: Int = 1,
        intervalMinutes: Int = 0,
        hour: Int = 9,
        minute: Int = 0,
        weekdays: Set<Int> = [],
        dayOfMonth: Int = 1,
        lastDayOfMonth: Bool = false,
        weekdayOrdinal: Int = 0,
        ordinalWeekday: Int = 1,
        month: Int = 1,
        start: Date? = nil
    ) {
        self.frequency = frequency
        self.interval = max(1, interval)
        self.intervalMinutes = min(max(intervalMinutes, 0), 59)
        self.hour = min(max(hour, 0), 23)
        self.minute = min(max(minute, 0), 59)
        self.weekdays = weekdays.filter { (1...7).contains($0) }
        self.dayOfMonth = min(max(dayOfMonth, 1), 31)
        self.lastDayOfMonth = lastDayOfMonth
        self.weekdayOrdinal = Self.weekdayOrdinals.contains(weekdayOrdinal) ? weekdayOrdinal : 0
        self.ordinalWeekday = (1...7).contains(ordinalWeekday) ? ordinalWeekday : 1
        self.month = min(max(month, 1), 12)
        self.start = start
    }

    /// A rule whose values (time, weekday, day of the month, month) come from `date`. An hourly rule also starts
    /// counting the hours at `date`.
    static func matching(_ date: Date, frequency: Frequency, interval: Int = 1, calendar: Calendar = .current) -> RepeatRule {
        let parts = calendar.dateComponents([.hour, .minute, .weekday, .day, .month], from: date)
        var rule = RepeatRule(
            frequency: frequency,
            interval: interval,
            hour: parts.hour ?? 9,
            minute: parts.minute ?? 0,
            weekdays: [parts.weekday ?? 1],
            dayOfMonth: parts.day ?? 1,
            month: parts.month ?? 1
        )
        if frequency == .hourly { rule.setStart(date, calendar: calendar) }
        return rule
    }

    /// `.hourly`: counts the hours from `date` (to the minute). Its time is also kept in `hour` and `minute`, so
    /// equal rules compare equal however they were made.
    mutating func setStart(_ date: Date, calendar: Calendar = .current) {
        let minuteStart = calendar.dateInterval(of: .minute, for: date)?.start ?? date
        start = minuteStart
        time = TimeOfDay(of: minuteStart, calendar: calendar)
    }

    /// An hourly rule saved before `start` existed counted the hours from the hour of its current occurrence, at
    /// `minute`. This returns it with the start that keeps the same occurrences: that minute of the hour of
    /// `occurrence`. Any other rule is returned as it is.
    func pinningStart(to occurrence: Date, calendar: Calendar = .current) -> RepeatRule {
        guard frequency == .hourly, start == nil,
              let hourStart = calendar.dateInterval(of: .hour, for: occurrence)?.start
        else { return self }
        var pinned = self
        pinned.setStart(hourStart.addingTimeInterval(TimeInterval(minute * 60)), calendar: calendar)
        return pinned
    }

    /// `.hourly`: the time between two occurrences, `interval` hours and `intervalMinutes` minutes.
    var hourlyStep: TimeInterval {
        TimeInterval(interval * 3_600 + intervalMinutes * 60)
    }

    /// Valores válidos de `weekdayOrdinal` (sin el 0), en el orden en que se muestran.
    static let weekdayOrdinals = [1, 2, 3, 4, -1, -2, -3]

    /// Qué día de la semana es `date` y en qué posición del mes cae, p. ej. (2, 3) = segundo martes.
    /// El 5.º de un mes se toma como el último, porque no todos los meses lo tienen.
    static func weekdayPosition(of date: Date, calendar: Calendar = .current) -> (ordinal: Int, weekday: Int) {
        let parts = calendar.dateComponents([.day, .weekday], from: date)
        let ordinal = ((parts.day ?? 1) - 1) / 7 + 1
        return (ordinal > 4 ? -1 : ordinal, parts.weekday ?? 1)
    }

    var time: TimeOfDay {
        get { TimeOfDay(hour: hour, minute: minute) }
        set { hour = newValue.hour; minute = newValue.minute }
    }

    /// Días efectivos de la semana; si no hay ninguno se usa el de `reference`.
    func effectiveWeekdays(reference: Date, calendar: Calendar) -> Set<Int> {
        weekdays.isEmpty ? [calendar.component(.weekday, from: reference)] : weekdays
    }
}

// MARK: - Cálculo de ocurrencias

extension RepeatRule {
    /// La primera ocurrencia estrictamente posterior a `date`.
    ///
    /// Los periodos (hora, día, semana, mes, año) se cuentan desde el periodo que contiene `date`,
    /// así "cada 2 meses" alterna meses tomando como referencia la ocurrencia actual.
    /// An hourly rule with a `start` counts from its start instead, whatever `date` is.
    func nextOccurrence(after date: Date, calendar: Calendar = .current) -> Date? {
        let step = max(1, interval)
        switch frequency {
        case .hourly:
            let span = hourlyStep
            guard let start else {
                // A rule saved before `start` existed: counted from the hour of `date`, at `minute`.
                guard let hourStart = calendar.dateInterval(of: .hour, for: date)?.start else { return nil }
                for k in 0...2 {
                    let candidate = hourStart.addingTimeInterval(TimeInterval(k) * span + TimeInterval(minute * 60))
                    if candidate > date { return candidate }
                }
                return nil
            }
            // Nothing before the start: the hours are counted from there.
            guard date >= start else { return start }
            let elapsedSteps = (date.timeIntervalSince(start) / span).rounded(.down)
            var candidate = start.addingTimeInterval((elapsedSteps + 1) * span)
            // Rounding can only matter for a `date` a hair away from an occurrence.
            if candidate <= date { candidate.addTimeInterval(span) }
            if candidate.addingTimeInterval(-span) > date { candidate.addTimeInterval(-span) }
            return candidate

        case .daily:
            let dayStart = calendar.startOfDay(for: date)
            for k in 0...2 {
                guard let day = calendar.date(byAdding: .day, value: k * step, to: dayStart),
                      let candidate = Self.date(onDayOf: day, hour: hour, minute: minute, calendar: calendar)
                else { continue }
                if candidate > date { return candidate }
            }
            return nil

        case .weekly:
            guard let weekStart = calendar.dateInterval(of: .weekOfYear, for: date)?.start else { return nil }
            let days = effectiveWeekdays(reference: date, calendar: calendar)
            for k in 0...2 {
                guard let start = calendar.date(byAdding: .weekOfYear, value: k * step, to: weekStart) else { continue }
                for offset in 0..<7 {
                    guard let day = calendar.date(byAdding: .day, value: offset, to: start),
                          days.contains(calendar.component(.weekday, from: day)),
                          let candidate = Self.date(onDayOf: day, hour: hour, minute: minute, calendar: calendar)
                    else { continue }
                    if candidate > date { return candidate }
                }
            }
            return nil

        case .monthly:
            let parts = calendar.dateComponents([.year, .month], from: date)
            guard let year = parts.year, let monthValue = parts.month,
                  let monthStart = calendar.date(from: DateComponents(year: year, month: monthValue, day: 1))
            else { return nil }
            for k in 0...3 {
                guard let target = calendar.date(byAdding: .month, value: k * step, to: monthStart) else { continue }
                let targetParts = calendar.dateComponents([.year, .month], from: target)
                guard let y = targetParts.year, let m = targetParts.month else { continue }
                let length = Self.daysIn(year: y, month: m, calendar: calendar)
                let day: Int
                if weekdayOrdinal != 0 {
                    guard let found = Self.day(of: ordinalWeekday, ordinal: weekdayOrdinal, year: y, month: m, calendar: calendar)
                    else { continue }
                    day = found
                } else {
                    day = lastDayOfMonth ? length : min(dayOfMonth, length)
                }
                guard let candidate = Self.date(year: y, month: m, day: day, hour: hour, minute: minute, calendar: calendar)
                else { continue }
                if candidate > date { return candidate }
            }
            return nil

        case .yearly:
            guard let year = calendar.dateComponents([.year], from: date).year else { return nil }
            for k in 0...2 {
                let y = year + k * step
                let day = min(dayOfMonth, Self.daysIn(year: y, month: month, calendar: calendar))
                guard let candidate = Self.date(year: y, month: month, day: day, hour: hour, minute: minute, calendar: calendar)
                else { continue }
                if candidate > date { return candidate }
            }
            return nil
        }
    }

    /// La primera ocurrencia en o después de `date`.
    func firstOccurrence(onOrAfter date: Date, calendar: Calendar = .current) -> Date? {
        nextOccurrence(after: date.addingTimeInterval(-1), calendar: calendar)
    }

    /// Las siguientes `count` ocurrencias después de `date`.
    func occurrences(after date: Date, count: Int, calendar: Calendar = .current) -> [Date] {
        var result: [Date] = []
        var cursor = date
        while result.count < count, let next = nextOccurrence(after: cursor, calendar: calendar) {
            result.append(next)
            cursor = next
        }
        return result
    }

    /// Avanza desde la ocurrencia `from` hasta la primera posterior a `now`, respetando la alineación
    /// del intervalo (p. ej. "cada 2 meses" sigue contando desde `from`).
    func nextOccurrence(from occurrence: Date, after now: Date, calendar: Calendar = .current) -> Date? {
        // Hourly occurrences are counted from the start, not from the current one: the first after both.
        if frequency == .hourly, start != nil {
            return nextOccurrence(after: max(occurrence, now), calendar: calendar)
        }
        var cursor = occurrence
        for _ in 0..<100_000 {
            guard let next = nextOccurrence(after: cursor, calendar: calendar) else { return nil }
            if next > now { return next }
            cursor = next
        }
        return nextOccurrence(after: now, calendar: calendar)
    }

    static func daysIn(year: Int, month: Int, calendar: Calendar) -> Int {
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: 1)),
              let range = calendar.range(of: .day, in: .month, for: date)
        else { return 28 }
        return range.count
    }

    /// Día del mes del `ordinal`-ésimo `weekday` (negativo = contando desde el final: -1 = el último).
    static func day(of weekday: Int, ordinal: Int, year: Int, month: Int, calendar: Calendar) -> Int? {
        guard ordinal != 0,
              let firstOfMonth = calendar.date(from: DateComponents(year: year, month: month, day: 1))
        else { return nil }
        let length = daysIn(year: year, month: month, calendar: calendar)
        let first = 1 + (weekday - calendar.component(.weekday, from: firstOfMonth) + 7) % 7
        let count = (length - first) / 7 + 1
        let index = ordinal > 0 ? ordinal - 1 : count + ordinal
        guard (0..<count).contains(index) else { return nil }
        return first + index * 7
    }

    static func date(onDayOf day: Date, hour: Int, minute: Int, calendar: Calendar) -> Date? {
        let parts = calendar.dateComponents([.year, .month, .day], from: day)
        guard let y = parts.year, let m = parts.month, let d = parts.day else { return nil }
        return date(year: y, month: m, day: d, hour: hour, minute: minute, calendar: calendar)
    }

    static func date(year: Int, month: Int, day: Int, hour: Int, minute: Int, calendar: Calendar) -> Date? {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: 0))
    }
}

// MARK: - Decodificación tolerante

extension RepeatRule {
    private enum CodingKeys: String, CodingKey {
        case frequency, interval, intervalMinutes, hour, minute, weekdays, dayOfMonth, lastDayOfMonth, weekdayOrdinal, ordinalWeekday, month, start
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            frequency: try c.decode(Frequency.self, forKey: .frequency),
            interval: try c.decodeIfPresent(Int.self, forKey: .interval) ?? 1,
            intervalMinutes: try c.decodeIfPresent(Int.self, forKey: .intervalMinutes) ?? 0,
            hour: try c.decodeIfPresent(Int.self, forKey: .hour) ?? 9,
            minute: try c.decodeIfPresent(Int.self, forKey: .minute) ?? 0,
            weekdays: try c.decodeIfPresent(Set<Int>.self, forKey: .weekdays) ?? [],
            dayOfMonth: try c.decodeIfPresent(Int.self, forKey: .dayOfMonth) ?? 1,
            lastDayOfMonth: try c.decodeIfPresent(Bool.self, forKey: .lastDayOfMonth) ?? false,
            weekdayOrdinal: try c.decodeIfPresent(Int.self, forKey: .weekdayOrdinal) ?? 0,
            ordinalWeekday: try c.decodeIfPresent(Int.self, forKey: .ordinalWeekday) ?? 1,
            month: try c.decodeIfPresent(Int.self, forKey: .month) ?? 1,
            start: try c.decodeIfPresent(Date.self, forKey: .start)
        )
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(frequency, forKey: .frequency)
        try c.encode(interval, forKey: .interval)
        try c.encode(hour, forKey: .hour)
        try c.encode(minute, forKey: .minute)
        try c.encode(weekdays.sorted(), forKey: .weekdays)
        try c.encode(dayOfMonth, forKey: .dayOfMonth)
        try c.encode(lastDayOfMonth, forKey: .lastDayOfMonth)
        try c.encode(weekdayOrdinal, forKey: .weekdayOrdinal)
        try c.encode(ordinalWeekday, forKey: .ordinalWeekday)
        try c.encode(month, forKey: .month)
        // Only hourly rules have these; the others are saved as before.
        if intervalMinutes != 0 { try c.encode(intervalMinutes, forKey: .intervalMinutes) }
        try c.encodeIfPresent(start, forKey: .start)
    }
}
