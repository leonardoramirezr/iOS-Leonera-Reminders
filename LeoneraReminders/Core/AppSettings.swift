import Foundation

/// Qué hace un botón de la alarma cuando suena.
///
/// Ninguno completa el recordatorio: completar se hace en la app deslizando un control, para que un toque
/// rápido (como «Detener») no lo marque por error.
enum AlarmAction: String, Codable, CaseIterable, Sendable, Identifiable {
    /// Vuelve a sonar dentro del tiempo de "posponer por defecto".
    case snooze
    /// «Abrir app»: pospone por defecto y abre la app para completar (deslizando) o elegir otro tiempo.
    case snoozeOptions
    /// Sin botón (sólo para el botón secundario).
    case none

    var id: String { rawValue }
}

/// Matriz de ajuste rápido de la fecha límite (3 filas):
/// la primera fija una hora, la segunda suma y la tercera resta.
struct QuickAdjustGrid: Codable, Hashable, Sendable {
    var times: [TimeOfDay]
    var additions: [TimeAmount]
    var subtractions: [TimeAmount]

    static let columnCount = 4

    static let `default` = QuickAdjustGrid(
        times: [TimeOfDay(hour: 10), TimeOfDay(hour: 14), TimeOfDay(hour: 18), TimeOfDay(hour: 21)],
        additions: [.minutes(10), .hours(1), .days(1), .weeks(1)],
        subtractions: [.minutes(10), .hours(1), .days(1), .weeks(1)]
    )

    enum Cell: Hashable, Sendable {
        case setTime(TimeOfDay)
        case add(TimeAmount)
        case subtract(TimeAmount)
    }

    /// Filas de la matriz, siempre con `columnCount` columnas.
    var rows: [[Cell]] {
        [
            Self.padded(times, with: Self.default.times).map(Cell.setTime),
            Self.padded(additions, with: Self.default.additions).map(Cell.add),
            Self.padded(subtractions, with: Self.default.subtractions).map(Cell.subtract),
        ]
    }

    /// Cambia la celda de la columna `column` en la fila que corresponde al tipo de celda.
    mutating func setCell(_ cell: Cell, column: Int) {
        guard (0..<Self.columnCount).contains(column) else { return }
        times = Self.padded(times, with: Self.default.times)
        additions = Self.padded(additions, with: Self.default.additions)
        subtractions = Self.padded(subtractions, with: Self.default.subtractions)
        switch cell {
        case .setTime(let time): times[column] = time
        case .add(let amount): additions[column] = amount
        case .subtract(let amount): subtractions[column] = amount
        }
    }

    private static func padded<T>(_ values: [T], with defaults: [T]) -> [T] {
        (0..<columnCount).map { $0 < values.count ? values[$0] : defaults[$0] }
    }
}

/// Desde dónde suman las celdas de la matriz cuando la fecha límite ya pasó.
enum OverdueAdditionBase: String, Codable, CaseIterable, Sendable, Identifiable {
    /// Desde la fecha límite, aunque ya haya pasado.
    case dueDate
    /// Desde ahora (como posponer), ignorando la fecha límite vencida.
    case now

    var id: String { rawValue }
}

extension QuickAdjustGrid.Cell {
    /// Aplica la celda a `date`. Con `overdueBase` en `.now`, si `date` ya pasó las sumas cuentan desde `now`,
    /// y si la hora fijada ya pasó se usa su próxima vez (hoy o mañana). Restar siempre parte de `date`.
    func apply(
        to date: Date,
        now: Date = Date(),
        overdueBase: OverdueAdditionBase = .dueDate,
        calendar: Calendar = .current
    ) -> Date {
        switch self {
        case .setTime(let time): overdueBase == .now ? time.nextOccurrence(from: date, now: now, calendar: calendar) : time.applied(to: date, calendar: calendar)
        case .add(let amount): amount.added(to: overdueBase == .now && date <= now ? now : date, calendar: calendar)
        case .subtract(let amount): amount.subtracted(from: date, calendar: calendar)
        }
    }

    /// Texto principal y unidad, p. ej. ("+10", "min") o ("10:00", "").
    var labelParts: (value: String, unit: String) {
        switch self {
        case .setTime(let time): (time.label, "")
        case .add(let amount): ("+\(amount.value)", amount.unit.shortName(for: amount.value))
        case .subtract(let amount): ("−\(amount.value)", amount.unit.shortName(for: amount.value))
        }
    }

    var accessibilityLabel: String {
        switch self {
        case .setTime(let time): "Cambiar la hora a las \(time.label)"
        case .add(let amount): "Sumar \(amount.longLabel)"
        case .subtract(let amount): "Restar \(amount.longLabel)"
        }
    }
}

/// Hacia dónde se desliza una fila de la lista para completarla; el lado contrario muestra eliminar y posponer.
enum SwipeCompleteDirection: String, Codable, CaseIterable, Sendable, Identifiable {
    /// De derecha a izquierda (acciones del borde final).
    case rightToLeft
    /// De izquierda a derecha (acciones del borde inicial).
    case leftToRight

    var id: String { rawValue }
}

/// The animation that plays over the app when a reminder is completed. Acknowledging an Apple Calendar event
/// plays none.
enum CompletionAnimation: String, Codable, CaseIterable, Sendable, Identifiable {
    /// A fireworks show, never the same twice.
    case fireworks
    /// Two cannons at the bottom corners shoot confetti that flutters down.
    case confetti
    /// A fountain of spinning gold coins.
    case coins
    /// Balloons float up from the bottom of the screen.
    case balloons
    /// Golden stars burst from the middle of the screen.
    case stars
    /// A big check mark draws itself in a circle.
    case checkmark
    /// Hearts float up, swaying.
    case hearts
    /// A colored light runs around the edges of the screen.
    case glow
    /// Party emojis rain down.
    case emoji
    /// No animation: completing only vibrates.
    case off

    var id: String { rawValue }

    var label: String {
        switch self {
        case .fireworks: "Fuegos artificiales"
        case .confetti: "Confeti"
        case .coins: "Monedas"
        case .balloons: "Globos"
        case .stars: "Estrellas"
        case .checkmark: "Palomita"
        case .hearts: "Corazones"
        case .glow: "Resplandor"
        case .emoji: "Emojis"
        case .off: "Ninguna"
        }
    }

    /// Whether the app keeps responding to touches while the animation plays. Only the fireworks can hold
    /// them, as `FireworksInteraction` decides; every other animation plays over the app without stopping it.
    var alwaysAllowsInteraction: Bool {
        self != .fireworks
    }
}

/// Whether the app responds while the fireworks of a completed reminder are playing.
enum FireworksInteraction: String, Codable, CaseIterable, Sendable, Identifiable {
    /// The app does not respond until the show is over.
    case blocksApp
    /// The app does not respond, but a tap ends the show right away.
    case tapToFinish
    /// The app keeps responding while the show plays.
    case allowsApp

    var id: String { rawValue }

    var label: String {
        switch self {
        case .blocksApp: "Bloquear la app"
        case .tapToFinish: "Tocar para terminar"
        case .allowsApp: "Permitir usar la app"
        }
    }
}

/// Repetir la alarma si no se atiende: vuelve a sonar cada `interval`, hasta `count` veces.
struct FollowUpSettings: Codable, Hashable, Sendable {
    var isEnabled: Bool
    var interval: TimeAmount
    var count: Int

    static let `default` = FollowUpSettings(isEnabled: true, interval: .minutes(1), count: 10)
    static let intervalOptions: [TimeAmount] = [.minutes(1), .minutes(2), .minutes(5), .minutes(10), .minutes(15), .minutes(30), .hours(1)]
    static let countOptions = [3, 5, 10, 15, 20, 30]
}

/// Sonido de la alarma. Los tonos de iOS no están disponibles para otras apps, así que la app trae los suyos.
enum AlarmSound: String, Codable, CaseIterable, Sendable, Identifiable {
    case system
    case bell
    case clock
    case rising
    case marimba
    case pulse
    case silent

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: "Predeterminado del sistema"
        case .bell: "Campana"
        case .clock: "Despertador"
        case .rising: "Ascendente"
        case .marimba: "Marimba"
        case .pulse: "Pulso"
        case .silent: "Sin sonido"
        }
    }

    /// Archivo incluido en la app (`nil` = sonido del sistema).
    var fileName: String? {
        switch self {
        case .system: nil
        case .bell: "campana.wav"
        case .clock: "despertador.wav"
        case .rising: "ascendente.wav"
        case .marimba: "marimba.wav"
        case .pulse: "pulso.wav"
        case .silent: "silencio.wav"
        }
    }
}

/// Configuración de la app.
struct AppSettings: Codable, Hashable, Sendable {
    /// Opciones de "Recordar en…" que se ofrecen al posponer.
    var snoozeOptions: [TimeAmount]
    /// La opción que usa el botón de la alarma.
    var defaultSnooze: TimeAmount
    /// Acción al detener la alarma (en iOS 26.1+ el botón Detener lo dibuja el sistema).
    var stopAction: AlarmAction
    /// Acción del segundo botón de la alarma.
    var secondaryAction: AlarmAction
    var quickAdjustGrid: QuickAdjustGrid
    /// Desde dónde suma la matriz en un recordatorio vencido.
    var overdueAdditionBase: OverdueAdditionBase = .dueDate
    /// Volver a sonar si la alarma se ignora.
    var followUp: FollowUpSettings = .default
    var sound: AlarmSound = .bell
    /// `true`: alarmas de AlarmKit, que suenan aunque el iPhone esté en silencio o en Concentración.
    /// `false`: notificaciones, que respetan el modo silencio (sólo vibran).
    var ignoresSilentMode = true
    /// Hacia dónde se desliza una fila para completarla.
    var swipeCompleteDirection: SwipeCompleteDirection = .rightToLeft
    /// How long, in seconds, a pending reminder must be held to open its «Recordar en…» menu.
    /// Always a multiple of `longPressStep`, within `longPressRange`.
    var longPressDuration: Double = AppSettings.defaultLongPressDuration

    static let defaultLongPressDuration = 0.5
    static let longPressRange: ClosedRange<Double> = 0.2...2.0
    static let longPressStep = 0.1

    /// Keeps a duration inside `longPressRange`, rounded to tenths of a second so repeated steps do not drift.
    static func normalizedLongPressDuration(_ seconds: Double) -> Double {
        let tenths = (seconds * 10).rounded() / 10
        return min(max(tenths, longPressRange.lowerBound), longPressRange.upperBound)
    }
    /// The animation that plays when a reminder is completed.
    var completionAnimation: CompletionAnimation = .fireworks
    /// Whether the app responds while the fireworks play.
    var fireworksInteraction: FireworksInteraction = .blocksApp
    /// Modelos de Groq para crear recordatorios con voz, texto o fotos.
    var assistant: AssistantSettings = .default
    /// Calendars of the Apple Calendar app whose events ring 5 and 1 minutes before they start.
    var calendarAlarms: CalendarAlarmSettings = .default
    /// `true`: checking a checkbox while editing a reminder saves it right away, without tapping «Guardar».
    var autoSavesChecklist = false

    static let defaultSnoozeOptions: [TimeAmount] = [
        .minutes(1), .minutes(5), .minutes(10), .minutes(15), .minutes(30), .minutes(60), .hours(2), .hours(3),
    ]

    static let `default` = AppSettings(
        snoozeOptions: defaultSnoozeOptions,
        defaultSnooze: .minutes(10),
        stopAction: .snooze,
        secondaryAction: .snoozeOptions,
        quickAdjustGrid: .default,
        overdueAdditionBase: .dueDate,
        followUp: .default,
        sound: .bell,
        ignoresSilentMode: true,
        swipeCompleteDirection: .rightToLeft,
        longPressDuration: defaultLongPressDuration,
        completionAnimation: .fireworks,
        fireworksInteraction: .blocksApp,
        assistant: .default,
        calendarAlarms: .default,
        autoSavesChecklist: false
    )

    /// Opciones ordenadas y sin repetir.
    var sortedSnoozeOptions: [TimeAmount] {
        var seen = Set<TimeAmount>()
        return snoozeOptions.sorted().filter { seen.insert($0).inserted }
    }

    /// Cambia si cambia algo de lo que se muestra o hace la alarma; sirve para saber si hay que reprogramarla.
    var alarmSignature: String {
        "\(stopAction.rawValue)|\(secondaryAction.rawValue)|\(defaultSnooze.id)|\(sound.rawValue)|\(ignoresSilentMode)"
    }
}

extension AppSettings {
    private enum CodingKeys: String, CodingKey {
        case snoozeOptions, defaultSnooze, stopAction, secondaryAction, quickAdjustGrid, overdueAdditionBase, followUp, sound, ignoresSilentMode
        case swipeCompleteDirection, longPressDuration, completionAnimation, fireworksInteraction, assistant, calendarAlarms, autoSavesChecklist
    }

    /// Keys that only settings saved by earlier versions have.
    private enum LegacyCodingKeys: String, CodingKey {
        /// The switch that turned the fireworks on and off, before an animation could be chosen.
        case celebratesCompletion
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let legacy = try decoder.container(keyedBy: LegacyCodingKeys.self)
        let fallback = AppSettings.default
        // Fireworks that were turned off stay off; turned on, they stay the animation.
        let legacyAnimation: CompletionAnimation? = (try? legacy.decodeIfPresent(Bool.self, forKey: .celebratesCompletion))
            .map { celebrates in celebrates ? CompletionAnimation.fireworks : CompletionAnimation.off }
        self.init(
            snoozeOptions: (try? c.decodeIfPresent([TimeAmount].self, forKey: .snoozeOptions)) ?? fallback.snoozeOptions,
            defaultSnooze: (try? c.decodeIfPresent(TimeAmount.self, forKey: .defaultSnooze)) ?? fallback.defaultSnooze,
            stopAction: (try? c.decodeIfPresent(AlarmAction.self, forKey: .stopAction)) ?? fallback.stopAction,
            secondaryAction: (try? c.decodeIfPresent(AlarmAction.self, forKey: .secondaryAction)) ?? fallback.secondaryAction,
            quickAdjustGrid: (try? c.decodeIfPresent(QuickAdjustGrid.self, forKey: .quickAdjustGrid)) ?? fallback.quickAdjustGrid,
            overdueAdditionBase: (try? c.decodeIfPresent(OverdueAdditionBase.self, forKey: .overdueAdditionBase)) ?? fallback.overdueAdditionBase,
            followUp: (try? c.decodeIfPresent(FollowUpSettings.self, forKey: .followUp)) ?? fallback.followUp,
            sound: (try? c.decodeIfPresent(AlarmSound.self, forKey: .sound)) ?? fallback.sound,
            ignoresSilentMode: (try? c.decodeIfPresent(Bool.self, forKey: .ignoresSilentMode)) ?? fallback.ignoresSilentMode,
            swipeCompleteDirection: (try? c.decodeIfPresent(SwipeCompleteDirection.self, forKey: .swipeCompleteDirection))
                ?? fallback.swipeCompleteDirection,
            longPressDuration: AppSettings.normalizedLongPressDuration(
                (try? c.decodeIfPresent(Double.self, forKey: .longPressDuration)) ?? fallback.longPressDuration
            ),
            completionAnimation: (try? c.decodeIfPresent(CompletionAnimation.self, forKey: .completionAnimation))
                ?? legacyAnimation ?? fallback.completionAnimation,
            fireworksInteraction: (try? c.decodeIfPresent(FireworksInteraction.self, forKey: .fireworksInteraction))
                ?? fallback.fireworksInteraction,
            assistant: (try? c.decodeIfPresent(AssistantSettings.self, forKey: .assistant)) ?? fallback.assistant,
            calendarAlarms: (try? c.decodeIfPresent(CalendarAlarmSettings.self, forKey: .calendarAlarms)) ?? fallback.calendarAlarms,
            autoSavesChecklist: (try? c.decodeIfPresent(Bool.self, forKey: .autoSavesChecklist)) ?? fallback.autoSavesChecklist
        )
    }
}
