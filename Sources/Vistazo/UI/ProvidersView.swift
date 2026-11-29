import SwiftUI

/// Pestaña «Proveedores» de Ajustes (frente proveedores). Stub.
struct ProvidersSettingsView: View {
    var body: some View { Text("Proveedores") }
}

@MainActor
enum ProviderCommands {
    static let all: [String: CLI.Handler] = [:]
}
