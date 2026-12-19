import UIKit

enum Haptics {
    /// La misma vibración que al marcar un recordatorio como completado. Se lanza directo (y no con
    /// `.sensoryFeedback`) para que suene aunque la vista se cierre en ese mismo momento.
    @MainActor
    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    /// A firm tap when a long press opens the reminder's menu.
    @MainActor
    static func longPress() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }
}
