import AppCore
import Foundation

extension SessionStatus {
    /// Localized display text for this status. The Rust core sends a typed
    /// code, never user-facing copy, so all wording lives here.
    var localizedLabel: LocalizedStringResource {
        switch self {
        case .idle: "Idle"
        case .connected: "Connected"
        case .disconnected: "Disconnected"
        }
    }
}
