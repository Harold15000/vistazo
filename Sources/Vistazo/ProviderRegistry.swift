import Foundation

// MARK: - Proveedores: dónde está cada CLI, cómo se instala, cómo se conecta y si tiene sesión

enum ProviderKind: String, CaseIterable, Identifiable {
    case claude, codex, agy, grok
    var id: String { rawValue }

    var name: String {
        switch self {
        case .claude: return "Claude"
        case .codex: return "ChatGPT"
        case .agy: return "Antigravity"
        case .grok: return "Grok"
        }
    }
    /// Prefijo corto para las etiquetas de modelo.
    var short: String {
        switch self {
        case .claude: return "Claude"
        case .codex: return "ChatGPT"
        case .agy: return "Gemini"
        case .grok: return "Grok"
        }
    }
    /// Nombre del servicio en los mensajes de error («sin sesión de …», «límite de uso de …»).
    var service: String {
        switch self {
        case .claude: return "Claude"
        case .codex: return "ChatGPT"
        case .agy: return "Antigravity"
        case .grok: return "Grok"
        }
    }
    var company: String {
        switch self {
        case .claude: return "Anthropic · suscripción de Claude"
        case .codex: return "OpenAI · cuenta de ChatGPT"
        case .agy: return "Google · cuenta de Google"
        case .grok: return "xAI · SuperGrok o X Premium+"
        }
    }

    /// Modelos que se ofrecen si el CLI aún no ha dado su lista.
    var defaultModels: [String] {
        switch self {
        case .claude: return ["fable", "sonnet", "opus", "haiku"]
        case .codex: return ["gpt-6.2-sol", "gpt-6.2-astra"]
        case .agy: return ["gemini-3.8-flash-low", "gemini-3.8-flash-medium"]
        case .grok: return ["grok-4.6", "grok-4.5"]
        }
    }

    func binary() -> String? {
        let h = Paths.home.path
        let s = Settings.shared
        let custom: String
        let c: [String]
        let name: String
        switch self {
        case .claude: return Paths.claude() ?? Self.inPath("claude")
        case .codex: return Paths.codex() ?? Self.inPath("codex")
        case .agy:
            custom = s.agyPath; name = "agy"
            c = [h + "/.local/bin/agy", "/opt/homebrew/bin/agy", "/usr/local/bin/agy"]
        case .grok:
            custom = s.grokPath; name = "grok"
            c = [h + "/.grok/bin/grok", h + "/.local/bin/grok", "/opt/homebrew/bin/grok", "/usr/local/bin/grok"]
        }
        return ((custom.isEmpty ? [] : [custom]) + c).first { FileManager.default.isExecutableFile(atPath: $0) }
            ?? Self.inPath(name)
    }

    /// Busca en el PATH completo de los hijos (una app abierta desde el Finder hereda uno mínimo).
    static func inPath(_ name: String) -> String? {
        for d in (Paths.childEnv()["PATH"] ?? "").split(separator: ":") {
            let p = "\(d)/\(name)"
            if FileManager.default.isExecutableFile(atPath: p) { return p }
        }
        return nil
    }

    /// Variante instalada (solo ChatGPT tiene dos: la que trae ChatGPT.app y la independiente).
    func variant(_ path: String) -> String {
        guard self == .codex else { return "" }
        if path.contains("ChatGPT.app") { return "de ChatGPT.app" }
        if path.contains("Codex.app") { return "de Codex.app" }
        return "independiente"
    }

    /// Instalador oficial (se abre en Terminal: el usuario ve lo que se ejecuta).
    var installCommand: String {
        switch self {
        case .claude: return "curl -fsSL https://claude.ai/install.sh | bash"
        case .codex:
            return "if command -v brew >/dev/null; then brew install --cask codex; "
                + "elif command -v npm >/dev/null; then npm install -g @openai/codex; "
                + "else echo 'Instala la app de ChatGPT (trae codex) o Homebrew/Node.'; open https://chatgpt.com/download; fi"
        case .agy: return "curl -fsSL https://antigravity.google/cli/install.sh | bash"
        case .grok: return "curl -fsSL https://x.ai/cli/install.sh | bash"
        }
    }

    /// Inicio de sesión con la cuenta (navegador). Sin claves de API.
    func loginCommand(_ path: String) -> String {
        let q = "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
        switch self {
        case .claude: return "\(q) auth login --claudeai"   // suscripción de Claude (Pro o Max), sin clave de API
        case .codex: return "\(q) login"
        case .agy: return "\(q) acp --login"
        case .grok: return "\(q) login"
        }
    }
}

// MARK: - Estado

struct ProviderStatus {
    enum Session { case connected, disconnected, unknown }
    var kind: ProviderKind
    var path: String?
    var version = ""
    var session = Session.unknown
    var detail = ""
    var checked = Date()

    var installed: Bool { path != nil }
    var summary: String {
        guard installed else { return "No instalado" }
        switch session {
        case .connected: return "Conectado" + (version.isEmpty ? "" : " · \(version)")
        case .disconnected: return "Sin sesión" + (version.isEmpty ? "" : " · \(version)")
        case .unknown: return "Instalado" + (version.isEmpty ? "" : " · \(version)") + (detail.isEmpty ? "" : " · \(detail)")
        }
    }
}

extension Settings {
    var agyPath: String {
        get { raw["agyPath"] as? String ?? "" }
        set { raw["agyPath"] = newValue }
    }
    var grokPath: String {
        get { raw["grokPath"] as? String ?? "" }
        set { raw["grokPath"] = newValue }
    }
    /// Lista de modelos que dio cada CLI la última vez (`providerModels: {"agy": [...], ...}`).
    func providerModels(_ k: ProviderKind) -> [String] {
        let l = ((raw["providerModels"] as? [String: Any])?[k.rawValue] as? [String]) ?? []
        return l.isEmpty ? (k == .claude ? [] : k.defaultModels) : l
    }
    func setProviderModels(_ k: ProviderKind, _ l: [String]) {
        var d = (raw["providerModels"] as? [String: Any]) ?? [:]
        d[k.rawValue] = l
        raw["providerModels"] = d
    }
}

enum ProviderShell {
    /// Ejecuta un CLI con tiempo límite y devuelve código y salida (stdout+stderr). stdin = /dev/null: nunca se queda
    /// esperando una respuesta del usuario.
    nonisolated static func run(_ path: String, _ args: [String], timeout: Double = 8) -> (Int32, String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.environment = Paths.childEnv()
        p.currentDirectoryURL = Paths.workdir
        p.standardInput = FileHandle.nullDevice
        let out = Pipe()
        p.standardOutput = out
        p.standardError = out
        final class Box: @unchecked Sendable { var data = Data(); let lock = NSLock() }
        let box = Box()
        out.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil; return }
            box.lock.lock(); if box.data.count < 8_000_000 { box.data.append(d) }; box.lock.unlock()
        }
        do { try p.run() } catch { return (-1, "\(error)") }
        let kill = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: kill)
        p.waitUntilExit()
        kill.cancel()
        Thread.sleep(forTimeInterval: 0.05)
        out.fileHandleForReading.readabilityHandler = nil
        box.lock.lock(); let s = String(decoding: box.data, as: UTF8.self); box.lock.unlock()
        return (p.terminationReason == .uncaughtSignal ? -9 : p.terminationStatus, s)
    }
}

enum ProviderRegistry {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var cache: [ProviderKind: ProviderStatus] = [:]

    static func cached(_ k: ProviderKind) -> ProviderStatus? {
        lock.lock(); defer { lock.unlock() }
        return cache[k]
    }

    /// Comprueba binario, versión y sesión sin gastar cuota (órdenes de estado de cada CLI). Bloquea: llámala fuera
    /// del hilo principal. Caché de 15 s. Nunca devuelve tokens: solo sí/no y un motivo corto.
    static func status(_ k: ProviderKind, force: Bool = false) -> ProviderStatus {
        if !force, let c = cached(k), Date().timeIntervalSince(c.checked) < 15, c.path == k.binary() { return c }
        var st = ProviderStatus(kind: k, path: k.binary())
        if let path = st.path {
            let (_, v) = ProviderShell.run(path, ["--version"], timeout: 6)
            st.version = version(v)
            check(&st, path)
        }
        st.checked = Date()
        lock.lock(); cache[k] = st; lock.unlock()
        return st
    }

    static func version(_ s: String) -> String {
        let line = s.split(separator: "\n").first.map(String.init) ?? ""
        if let r = line.range(of: #"\d+\.\d+(\.\d+)?([\-.][0-9A-Za-z.]+)?"#, options: .regularExpression) { return String(line[r]) }
        return String(line.prefix(20))
    }

    private static func check(_ st: inout ProviderStatus, _ path: String) {
        switch st.kind {
        case .claude:
            let (_, o) = ProviderShell.run(path, ["auth", "status"], timeout: 8)
            if let d = jsonObject(o), let li = d["loggedIn"] as? Bool {
                st.session = li ? .connected : .disconnected
                if li, let m = d["authMethod"] as? String { st.detail = m }
            } else {
                st.session = o.lowercased().contains("not logged") ? .disconnected : .unknown
            }
        case .codex:
            let (rc, o) = ProviderShell.run(path, ["login", "status"], timeout: 8)
            let t = o.lowercased()
            if t.contains("logged in") && !t.contains("not logged") {
                st.session = .connected
                st.detail = t.contains("chatgpt") ? "cuenta de ChatGPT" : (t.contains("api key") ? "clave de API" : "")
            } else if t.contains("not logged") || rc != 0 { st.session = .disconnected }
            let (_, m) = ProviderShell.run(path, ["debug", "models"], timeout: 8)
            if let d = jsonObject(m), let list = d["models"] as? [[String: Any]] {
                let slugs = list.filter { ($0["visibility"] as? String ?? "list") == "list" }.compactMap { $0["slug"] as? String }
                if !slugs.isEmpty { storeModels(.codex, slugs) }
            }
        case .agy:
            // `agy models` no gasta cuota: sin sesión dice «Please sign in…»; con sesión, lista los modelos.
            let (rc, o) = ProviderShell.run(path, ["models"], timeout: 10)
            let t = o.lowercased()
            if t.contains("sign in") || t.contains("not logged") || t.contains("authentication required") {
                st.session = .disconnected
            } else if rc == 0 {
                st.session = .connected
                let m = parseModels(o, prefix: "gemini")
                if !m.isEmpty { storeModels(.agy, m) }
            } else { st.detail = "no pude comprobar la sesión" }
        case .grok:
            let (rc, o) = ProviderShell.run(path, ["models", "--no-auto-update"], timeout: 10)
            let (rc2, o2) = rc == 0 ? (rc, o) : ProviderShell.run(path, ["models"], timeout: 10)
            let t = o2.lowercased()
            st.session = t.contains("not authenticated") || t.contains("not signed in") ? .disconnected
                : (rc2 == 0 ? .connected : .unknown)
            let m = parseModels(o2, prefix: "grok")
            if !m.isEmpty { storeModels(.grok, m) }
        }
    }

    /// Saca ids de modelo de una lista en texto («  * grok-4.6 (default)», «- gemini-3.8-flash-low», tablas…).
    static func parseModels(_ s: String, prefix: String) -> [String] {
        var out: [String] = []
        for line in s.split(separator: "\n") {
            for w in line.split(whereSeparator: { " \t*|,()".contains($0) }) {
                let x = w.trimmingCharacters(in: CharacterSet(charactersIn: "*-•|,()`'\""))
                if x.lowercased().hasPrefix(prefix + "-"), x.count < 60, !out.contains(x) { out.append(x) }
            }
        }
        return out
    }

    private static func storeModels(_ k: ProviderKind, _ l: [String]) {
        DispatchQueue.main.async {
            guard Settings.shared.providerModels(k) != l else { return }
            Settings.shared.setProviderModels(k, l)
            Settings.shared.save()
        }
    }

    private static func jsonObject(_ s: String) -> [String: Any]? {
        guard let a = s.firstIndex(of: "{"), let b = s.lastIndex(of: "}") else { return nil }
        return (try? JSONSerialization.jsonObject(with: Data(s[a...b].utf8))) as? [String: Any]
    }

    // MARK: acciones (abren Terminal: nada de contraseñas dentro de Vistazo)

    @discardableResult
    static func openInTerminal(_ title: String, _ command: String) -> Bool {
        let f = Paths.cache.appendingPathComponent("z-\(title.lowercased().filter { $0.isLetter })-\(Int(Date().timeIntervalSince1970)).command")
        let script = """
        #!/bin/zsh -l
        # Vistazo: \(title)
        clear
        echo "Vistazo · \(title)"
        echo
        export PATH="$HOME/.local/bin:$HOME/.grok/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"
        \(command)
        echo
        echo "Listo. Vuelve a Vistazo: lo detecta solo (si no, pulsa «Comprobar»). Ya puedes cerrar esta ventana."
        rm -f "$0"

        """
        do {
            try script.write(to: f, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: f.path)
        } catch { Log.w("no pude preparar \(title): \(error)"); return false }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        p.arguments = ["-a", "Terminal", f.path]
        do { try p.run() } catch { Log.w("no pude abrir Terminal: \(error)"); return false }
        Log.w("Terminal → \(title)")
        return true
    }

    static func install(_ k: ProviderKind) { openInTerminal("Instalar \(k.name)", k.installCommand) }

    static func connect(_ k: ProviderKind) {
        guard let p = k.binary() else { install(k); return }
        openInTerminal("Conectar \(k.name)", k.loginCommand(p))
        lock.lock(); cache[k] = nil; lock.unlock()
    }
}
