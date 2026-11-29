import AppKit
import SwiftUI

/// Ventana de Ajustes (frente UI). Stub: la sustituye el frente de interfaz.
@MainActor
final class SettingsWindow {
    static let shared = SettingsWindow()
    func show(tab: String? = nil) {}
}

@MainActor
enum UICommands {
    static let all: [String: CLI.Handler] = [:]
}
