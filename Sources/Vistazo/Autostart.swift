import Foundation

/// Arranque con el Mac: el LaunchAgent ~/Library/LaunchAgents/com.nexus.vistazo.plist.
/// Con VISTAZO_HOME (pruebas) se usa <VISTAZO_HOME>/LaunchAgents/… y nunca se llama a launchctl.
enum Autostart {
    static let label = "com.nexus.vistazo"

    static var plist: URL {
        if let sb = Paths.sandbox { return sb.appendingPathComponent("LaunchAgents/\(label).plist") }
        return Paths.home.appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    static var isInstalled: Bool { FileManager.default.fileExists(atPath: plist.path) }

    /// La app está en /Applications o ~/Applications (instalación normal, no una compilación de desarrollo).
    static var runsFromApplications: Bool {
        let exe = Bundle.main.executablePath ?? ""
        return ["/Applications/", Paths.home.path + "/Applications/"].contains { exe.hasPrefix($0) }
    }

    static func xml(exe: String) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict>
        <key>Label</key><string>\(label)</string>
        <key>ProgramArguments</key><array><string>\(exe)</string></array>
        <key>RunAtLoad</key><true/>
        <key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
        <key>ProcessType</key><string>Interactive</string>
        <key>LimitLoadToSessionType</key><string>Aqua</string>
        <key>ThrottleInterval</key><integer>5</integer>
        </dict></plist>
        """
    }

    /// Escribe el LaunchAgent. `load`: además lo carga ya en launchd (solo en la instalación automática, cuando
    /// no hay otro; desde Ajustes no, porque RunAtLoad arrancaría una segunda copia: vale desde el próximo inicio).
    @discardableResult
    static func install(load: Bool = false) -> Bool {
        let fm = FileManager.default
        let exe = Bundle.main.executablePath ?? ""
        do {
            try fm.createDirectory(at: plist.deletingLastPathComponent(), withIntermediateDirectories: true)
            try xml(exe: exe).write(to: plist, atomically: true, encoding: .utf8)
        } catch {
            Log.w("no pude instalar el autostart: \(error)")
            return false
        }
        Settings.shared.autostartOff = false
        Settings.shared.save()
        if load && Paths.sandbox == nil {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
            p.arguments = ["bootstrap", "gui/\(getuid())", plist.path]
            try? p.run()
        }
        Log.w("autostart instalado → \(plist.path)")
        return true
    }

    /// Quita el LaunchAgent. No hace `bootout` (mataría esta misma instancia si la lanzó launchd): deja de
    /// arrancar en el próximo inicio de sesión. Recuerda la decisión para que `ensureDefault` no lo reponga.
    @discardableResult
    static func remove() -> Bool {
        do {
            if isInstalled { try FileManager.default.removeItem(at: plist) }
        } catch {
            Log.w("no pude quitar el autostart: \(error)")
            return false
        }
        Settings.shared.autostartOff = true
        Settings.shared.save()
        Log.w("autostart quitado")
        return true
    }

    /// Instalación sin terminal (lo que hacía AppDelegate.ensureAutostart): si no hay LaunchAgent, la app corre desde
    /// Aplicaciones y el usuario no lo quitó a propósito en Ajustes, se registra sola para arrancar con el Mac.
    static func ensureDefault() {
        guard !isInstalled, runsFromApplications, !Settings.shared.autostartOff else { return }
        install(load: true)
    }
}

extension Settings {
    /// El usuario desactivó «Abrir al iniciar sesión»: no se vuelve a instalar solo.
    var autostartOff: Bool {
        get { raw["autostartOff"] as? Bool ?? false }
        set { raw["autostartOff"] = newValue }
    }
}
