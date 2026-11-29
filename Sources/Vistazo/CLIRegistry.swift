/// Órdenes añadidas por los módulos. Para añadir una: un `static let` con su Handler en el archivo del módulo
/// y una línea aquí. (Archivo aparte para que cada módulo solo toque su línea.)
@MainActor
enum CLIRegistry {
    static var extra: [String: CLI.Handler] {
        var d: [String: CLI.Handler] = [:]
        // UI
        d.merge(UICommands.all) { a, _ in a }
        // Proveedores
        d.merge(ProviderCommands.all) { a, _ in a }
        // Conocimiento
        d.merge(KnowledgeCommands.all) { a, _ in a }
        // Pregunta de ejemplo y fotos del README
        d.merge(DemoCommands.all) { a, _ in a }
        return d
    }
}
