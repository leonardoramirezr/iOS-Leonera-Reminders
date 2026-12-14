import Foundation

/// Un recordatorio: título, fecha límite (la ocurrencia actual) y, opcionalmente, una regla de repetición.
struct Reminder: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var title: String
    /// Fecha límite de la ocurrencia actual ("Fecha límite" en el CSV de Due); la alarma suena a esta hora.
    /// Posponer la mueve.
    var dueDate: Date
    var repeatRule: RepeatRule?
    /// Vencido sin atender: sus alarmas vuelven a empezar a esta hora (sigue contando como vencido).
    var retryFrom: Date?
    /// Sólo los recordatorios sin repetición quedan completados; los repetitivos avanzan a la siguiente fecha.
    var completedAt: Date?
    var lastCompletedAt: Date?
    var createdAt: Date
    /// Alarmas de AlarmKit programadas ahora: la principal y las que repiten el aviso si no se atiende.
    var scheduledAlarms: [ScheduledAlarm]
    /// Checkboxes of a reminder with a checklist; `nil` for a plain reminder. An empty list is still a checklist.
    var checklist: [ChecklistItem]?
    /// Free text shown below the checkboxes; empty when the reminder has no note.
    var note: String

    init(
        id: UUID = UUID(),
        title: String,
        dueDate: Date,
        repeatRule: RepeatRule? = nil,
        retryFrom: Date? = nil,
        completedAt: Date? = nil,
        lastCompletedAt: Date? = nil,
        createdAt: Date = Date(),
        scheduledAlarms: [ScheduledAlarm] = [],
        checklist: [ChecklistItem]? = nil,
        note: String = ""
    ) {
        self.id = id
        self.title = title
        self.dueDate = dueDate
        self.repeatRule = repeatRule
        self.retryFrom = retryFrom
        self.completedAt = completedAt
        self.lastCompletedAt = lastCompletedAt
        self.createdAt = createdAt
        self.scheduledAlarms = scheduledAlarms
        self.checklist = checklist
        self.note = note
    }

    var isCompleted: Bool { completedAt != nil }

    /// The note without the blank lines and spaces around it; empty when there is nothing to show.
    var trimmedNote: String { note.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Fecha límite de un recordatorio nuevo: la siguiente hora en punto.
    static func defaultDueDate(now: Date = Date(), calendar: Calendar = .current) -> Date {
        let hourStart = calendar.dateInterval(of: .hour, for: now)?.start ?? now
        return calendar.date(byAdding: .hour, value: 1, to: hourStart) ?? now.addingTimeInterval(3_600)
    }

    func isOverdue(now: Date = Date()) -> Bool {
        !isCompleted && dueDate <= now
    }

    /// Marca la ocurrencia actual como completada. Si se repite, avanza a la siguiente ocurrencia
    /// posterior a `now`; si no, queda completado.
    /// An hourly repetition goes to its first occurrence after the due date (and after `now`): moving the due date
    /// past an occurrence skips it, and moving it back before one brings it back.
    mutating func complete(now: Date = Date(), calendar: Calendar = .current) {
        retryFrom = nil
        lastCompletedAt = now
        if let rule = repeatRule,
           let next = rule.nextOccurrence(from: dueDate, after: now, calendar: calendar) {
            dueDate = next
            // Each occurrence of a repeating checklist starts with every checkbox unchecked.
            checklist = checklist?.map { item in
                var unchecked = item
                unchecked.isDone = false
                return unchecked
            }
        } else {
            completedAt = now
        }
    }

    /// Pospone: la fecha límite pasa a dentro de `amount` (contando desde ahora) y ahí vuelve a sonar.
    mutating func snooze(by amount: TimeAmount, now: Date = Date(), calendar: Calendar = .current) {
        dueDate = amount.added(to: now, calendar: calendar)
        retryFrom = nil
    }

    /// Cambia la fecha límite.
    mutating func reschedule(to date: Date) {
        dueDate = date
        retryFrom = nil
        completedAt = nil
    }

    mutating func markIncomplete() {
        completedAt = nil
    }

    /// Checks or unchecks one checkbox. Does nothing for a plain reminder or an unknown item.
    mutating func toggleChecklistItem(id itemID: ChecklistItem.ID) {
        guard let index = checklist?.firstIndex(where: { $0.id == itemID }) else { return }
        checklist?[index].isDone.toggle()
    }

    /// Adds an unchecked checkbox at the end. Does nothing for a plain reminder.
    mutating func appendChecklistItem(titled title: String) {
        checklist?.append(ChecklistItem(title: title))
    }

    /// Momentos futuros (posteriores a `now`) en que deben sonar sus alarmas: la hora del aviso y, si se ignora,
    /// cada `followUp.interval` después, hasta `followUp.count` veces. Si ya pasó la hora, sólo quedan las repeticiones.
    func pendingAlarmDates(after now: Date, followUp: FollowUpSettings, calendar: Calendar = .current) -> [Date] {
        guard !isCompleted else { return [] }
        let start = retryFrom.map { max($0, dueDate) } ?? dueDate
        var dates = [start]
        if followUp.isEnabled, followUp.count > 0 {
            for k in 1...followUp.count {
                let step = TimeAmount(followUp.interval.value * k, followUp.interval.unit)
                dates.append(step.added(to: start, calendar: calendar))
            }
        }
        return dates.filter { $0 > now }
    }

    /// Si está vencido y no tiene una alarma a más tardar en el siguiente minuto, hace que vuelva a sonar
    /// al empezar el siguiente minuto (y desde ahí, las repeticiones). Devuelve `true` si cambió algo.
    @discardableResult
    mutating func retryIfOverdue(now: Date = Date(), followUp: FollowUpSettings, calendar: Calendar = .current) -> Bool {
        guard isOverdue(now: now) else { return false }
        let nextMinute = calendar.dateInterval(of: .minute, for: now)?.end ?? now.addingTimeInterval(60)
        if let next = pendingAlarmDates(after: now, followUp: followUp, calendar: calendar).first, next <= nextMinute {
            return false
        }
        retryFrom = nextMinute
        return true
    }

    /// Si la fecha límite no cae en la repetición (p. ej. un jueves con "todos los lunes"), la pasa a la primera
    /// ocurrencia desde esa fecha. Se busca con intervalo 1: "cada 2 semanas los lunes" dicho un jueves empieza el
    /// lunes siguiente, no dentro de dos semanas (y una fecha al inicio de su periodo se queda donde está).
    mutating func alignDueDateToRepeatRule(calendar: Calendar = .current) {
        guard var probe = repeatRule else { return }
        // An hourly rule with a start already says when each occurrence is, whatever the due date.
        if probe.frequency != .hourly || probe.start == nil { probe.interval = 1 }
        if let first = probe.firstOccurrence(onOrAfter: dueDate, calendar: calendar) { dueDate = first }
    }

    /// Para recordatorios repetitivos cuya fecha ya pasó: mueve la fecha a la siguiente ocurrencia futura.
    /// Devuelve `true` si cambió algo.
    @discardableResult
    mutating func advancePastDueRepetition(now: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard !isCompleted, let rule = repeatRule, dueDate <= now,
              let next = rule.nextOccurrence(from: dueDate, after: now, calendar: calendar)
        else { return false }
        dueDate = next
        retryFrom = nil
        return true
    }
}

/// Registro de la alarma que se programó en AlarmKit, para saber si hay que reprogramarla.
struct ScheduledAlarm: Codable, Hashable, Sendable {
    var id: UUID
    var fireDate: Date
    /// Resume el contenido de la alarma (título y botones); si cambia, se reprograma.
    var signature: String
}

extension Reminder {
    private enum CodingKeys: String, CodingKey {
        case id, title, dueDate, repeatRule, retryFrom, completedAt, lastCompletedAt, createdAt, scheduledAlarms, checklist, note
        /// Versiones anteriores guardaban una sola alarma.
        case scheduledAlarm
        /// Versiones anteriores posponían sin mover la fecha límite; al leerlas, la fecha límite pasa a ser esa hora.
        case snoozedUntil
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let dueDate = try c.decodeIfPresent(Date.self, forKey: .snoozedUntil) ?? c.decode(Date.self, forKey: .dueDate)
        self.init(
            id: try c.decode(UUID.self, forKey: .id),
            title: try c.decodeIfPresent(String.self, forKey: .title) ?? "",
            dueDate: dueDate,
            // Hourly repetitions saved before they had a start get the one that keeps their next occurrences, so
            // from now on moving the due date does not move them.
            repeatRule: try c.decodeIfPresent(RepeatRule.self, forKey: .repeatRule)?.pinningStart(to: dueDate),
            retryFrom: try c.decodeIfPresent(Date.self, forKey: .retryFrom),
            completedAt: try c.decodeIfPresent(Date.self, forKey: .completedAt),
            lastCompletedAt: try c.decodeIfPresent(Date.self, forKey: .lastCompletedAt),
            createdAt: try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date(),
            scheduledAlarms: try c.decodeIfPresent([ScheduledAlarm].self, forKey: .scheduledAlarms)
                ?? (try c.decodeIfPresent(ScheduledAlarm.self, forKey: .scheduledAlarm)).map { [$0] } ?? [],
            checklist: try c.decodeIfPresent([ChecklistItem].self, forKey: .checklist),
            note: try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        )
    }
}

extension Reminder {
    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(dueDate, forKey: .dueDate)
        try c.encodeIfPresent(repeatRule, forKey: .repeatRule)
        try c.encodeIfPresent(retryFrom, forKey: .retryFrom)
        try c.encodeIfPresent(completedAt, forKey: .completedAt)
        try c.encodeIfPresent(lastCompletedAt, forKey: .lastCompletedAt)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(scheduledAlarms, forKey: .scheduledAlarms)
        try c.encodeIfPresent(checklist, forKey: .checklist)
        // Reminders without a note are saved as before.
        if !note.isEmpty { try c.encode(note, forKey: .note) }
    }
}
