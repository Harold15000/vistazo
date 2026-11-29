import SwiftUI

/// Pestaña «Conocimiento» de Ajustes (frente conocimiento). Stub.
struct KnowledgeSettingsView: View {
    var body: some View { Text("Conocimiento") }
}

@MainActor
enum KnowledgeCommands {
    static let all: [String: CLI.Handler] = [:]
}
