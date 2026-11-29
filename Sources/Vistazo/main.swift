import AppKit

// Si un proceso hijo (claude, codex…) muere mientras le escribimos, que no nos tumbe.
signal(SIGPIPE, SIG_IGN)

// Modos de línea de órdenes (pruebas y herramientas): `Vistazo --<orden> …` hace su trabajo y sale sin abrir la app.
if let code = MainActor.assumeIsolated({ CLI.run(CommandLine.arguments) }) {
    exit(code)
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    AppDelegate.shared = delegate
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
    _ = delegate
}
