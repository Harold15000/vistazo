import Foundation

/// Órdenes de línea de órdenes del binario (`Vistazo --orden args…`). Devuelven el código de salida.
/// Cada módulo registra las suyas en `CLI.commands` (diccionario estático en una extensión de su archivo).
@MainActor
enum CLI {
    typealias Handler = @MainActor ([String]) -> Int32

    static func run(_ argv: [String]) -> Int32? {
        guard argv.count >= 2, argv[1].hasPrefix("--") else { return nil }
        let name = String(argv[1].dropFirst(2))
        let all = builtin.merging(CLIRegistry.extra) { a, _ in a }
        guard let h = all[name] else {
            if name == "help" || name == "h" {
                print("órdenes: " + all.keys.sorted().joined(separator: ", "))
                return 0
            }
            return nil   // opciones que no son nuestras (p. ej. las de Xcode): arrancar la app normal
        }
        Paths.ensure()
        Settings.shared.ensureFiles()
        Settings.shared.load()
        return h(Array(argv.dropFirst(2)))
    }

    static let builtin: [String: Handler] = [
        "version": { _ in print(AppDelegate.versionString); return 0 },
    ]
}
