import Foundation

// MARK: - Rutas

enum Paths {
    static let home = FileManager.default.homeDirectoryForCurrentUser
    /// VISTAZO_HOME=/ruta aísla todo (ajustes, conocimiento, caché) para pruebas: nunca toca la configuración real.
    static let sandbox: URL? = ProcessInfo.processInfo.environment["VISTAZO_HOME"].map { URL(fileURLWithPath: $0) }
    static let config = sandbox?.appendingPathComponent("config") ?? home.appendingPathComponent(".config/vistazo")
    static let support = sandbox?.appendingPathComponent("support") ?? home.appendingPathComponent("Library/Application Support/Vistazo")
    static let cache = sandbox?.appendingPathComponent("cache") ?? home.appendingPathComponent("Library/Caches/Vistazo")
    /// Carpeta vacía donde corren los CLI (sin CLAUDE.md ni proyectos alrededor).
    static let workdir = support.appendingPathComponent("wd")
    /// Base de conocimiento: PDF, Word, RTF, Markdown o texto que se consultan en cada pregunta.
    static let kb = config.appendingPathComponent("conocimiento")

    static func ensure() {
        let fm = FileManager.default
        for d in [config, support, workdir, cache, kb] {
            try? fm.createDirectory(at: d, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: d.path)
        }
    }

    /// Borra capturas temporales que hubiera dejado una ejecución que murió a medias.
    static func cleanTemp() {
        let fm = FileManager.default
        for f in (try? fm.contentsOfDirectory(at: cache, includingPropertiesForKeys: nil)) ?? [] {
            let n = f.lastPathComponent
            if n.hasPrefix("c-") || n.hasPrefix("z-") || n == "capsula.png" { try? fm.removeItem(at: f) }
        }
    }

    static func claude() -> String? {
        let custom = Settings.shared.claudePath
        let c = (custom.isEmpty ? [] : [custom]) + [
            home.path + "/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude",
        ]
        return c.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    static func codex() -> String? {
        let custom = Settings.shared.codexPath
        let c = (custom.isEmpty ? [] : [custom]) + [
            "/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex",
            "/Applications/Codex.app/Contents/Resources/codex",
            "/opt/homebrew/bin/codex", home.path + "/.local/bin/codex", "/usr/local/bin/codex",
        ]
        return c.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    static func testImage() -> URL? {
        for n in ["test.png", "test.jpg"] {
            let u = cache.appendingPathComponent(n)
            if FileManager.default.fileExists(atPath: u.path) { return u }
        }
        return nil
    }

    /// Entorno de los procesos hijos: PATH completo (launchd da uno mínimo) y sin tráfico accesorio de Claude Code.
    static func childEnv() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        let extra = [home.path + "/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        var seen = Set<String>()
        let path = (extra + (env["PATH"] ?? "").split(separator: ":").map(String.init)).filter { !$0.isEmpty && seen.insert($0).inserted }
        env["PATH"] = path.joined(separator: ":")
        env["HOME"] = home.path
        env["NO_COLOR"] = "1"
        env["CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC"] = "1"
        return env
    }
}

// MARK: - Modelos

struct ModelChoice {
    let id: String
    let provider: String  // "claude" | "codex"
    let model: String
    let label: String
}

enum Catalog {
    static let claude: [ModelChoice] = [
        ModelChoice(id: "claude:fable", provider: "claude", model: "fable", label: "Claude Fable"),
        ModelChoice(id: "claude:sonnet", provider: "claude", model: "sonnet", label: "Claude Sonnet"),
        ModelChoice(id: "claude:opus", provider: "claude", model: "opus", label: "Claude Opus"),
        ModelChoice(id: "claude:haiku", provider: "claude", model: "haiku", label: "Claude Haiku"),
    ]
    static let chatgpt = ModelChoice(id: "chatgpt", provider: "codex", model: "", label: "ChatGPT")

    static var available: [ModelChoice] { claude + (Paths.codex() != nil ? [chatgpt] : []) }
    static func find(_ id: String) -> ModelChoice { (claude + [chatgpt]).first { $0.id == id } ?? claude[0] }
}

// MARK: - Ajustes (~/.config/vistazo/config.json)

extension Notification.Name {
    /// Se publica al cambiar ajustes desde la ventana de Ajustes; la app reaplica (cápsula, atajos, modelo…).
    static let vistazoSettingsChanged = Notification.Name("VistazoSettingsChanged")
}

final class Settings {
    static let shared = Settings()
    /// Claves de módulos (atajos, proveedores, colecciones…): se guardan tal cual en config.json. Cada módulo define
    /// sus propiedades en su propio archivo con `extension Settings { var x: T { get { raw["x"] … } set { raw["x"] = … } } }`.
    var raw: [String: Any] = [:]

    var model = "claude:fable"
    var deepModel = "claude:fable"
    var effort = "low"
    var deepEffort = "high"
    var fallback = "sonnet"
    var opacity = 0.4
    var textOpacity = 0.92
    var fontSize = 12.0
    var maxWidth = 440.0
    var corner = "bottomRight"
    var autoHide = 0.0
    var target = "window"
    var maxEdge = 1568
    var menuIcon = true
    var prewarm = true
    var logAnswers = false
    var timeout = 45.0
    var kbEnabled = true
    var kbTopK = 6
    var kbMaxChars = 9000
    var kbFullMax = 24000
    var claudePath = ""
    var codexPath = ""

    var file: URL { Paths.config.appendingPathComponent("config.json") }
    var promptFile: URL { Paths.config.appendingPathComponent("instrucciones.md") }
    var deepPromptFile: URL { Paths.config.appendingPathComponent("instrucciones-a-fondo.md") }
    var memoryFile: URL { Paths.config.appendingPathComponent("memoria.md") }

    func load() {
        guard let d = try? Data(contentsOf: file) else { save(); return }
        guard let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else {
            Log.w("config.json no es JSON válido: no lo toco y sigo con los ajustes que tenía")
            return
        }
        raw = o
        func s(_ k: String, _ v: inout String) { if let x = o[k] as? String { v = x } }
        func n(_ k: String, _ v: inout Double) { if let x = o[k] as? NSNumber { v = x.doubleValue } }
        func i(_ k: String, _ v: inout Int) { if let x = o[k] as? NSNumber { v = x.intValue } }
        func b(_ k: String, _ v: inout Bool) { if let x = o[k] as? Bool { v = x } }
        s("model", &model); s("deepModel", &deepModel); s("effort", &effort); s("deepEffort", &deepEffort)
        s("fallback", &fallback); n("opacity", &opacity); n("textOpacity", &textOpacity); n("fontSize", &fontSize)
        n("maxWidth", &maxWidth); s("corner", &corner); n("autoHide", &autoHide); s("target", &target)
        i("maxEdge", &maxEdge); b("menuIcon", &menuIcon); b("prewarm", &prewarm); b("logAnswers", &logAnswers)
        n("timeout", &timeout); s("claudePath", &claudePath); s("codexPath", &codexPath)
        b("kbEnabled", &kbEnabled); i("kbTopK", &kbTopK); i("kbMaxChars", &kbMaxChars); i("kbFullMax", &kbFullMax)
    }

    func save() {
        var o: [String: Any] = raw
        let known: [String: Any] = [
            "model": model, "deepModel": deepModel, "effort": effort, "deepEffort": deepEffort, "fallback": fallback,
            "opacity": opacity, "textOpacity": textOpacity, "fontSize": fontSize, "maxWidth": maxWidth,
            "corner": corner, "autoHide": autoHide, "target": target, "maxEdge": maxEdge, "menuIcon": menuIcon,
            "prewarm": prewarm, "logAnswers": logAnswers, "timeout": timeout, "claudePath": claudePath, "codexPath": codexPath,
            "kbEnabled": kbEnabled, "kbTopK": kbTopK, "kbMaxChars": kbMaxChars, "kbFullMax": kbFullMax,
        ]
        o.merge(known) { _, new in new }
        raw = o
        if let d = try? JSONSerialization.data(withJSONObject: o, options: [.prettyPrinted, .sortedKeys]) {
            try? d.write(to: file, options: .atomic)
        }
    }

    func ensureFiles() {
        write(promptFile, Defaults.prompt)
        write(deepPromptFile, Defaults.deepPrompt)
        write(memoryFile, Defaults.memory)
    }

    private func write(_ url: URL, _ text: String) {
        guard !FileManager.default.fileExists(atPath: url.path) else { return }
        try? text.write(to: url, atomically: true, encoding: .utf8)
    }

    /// Instrucciones + memoria. Se lee en cada pregunta: lo que edites vale a la siguiente.
    func systemPrompt(deep: Bool) -> String {
        let base = (try? String(contentsOf: deep ? deepPromptFile : promptFile, encoding: .utf8))
            ?? (deep ? Defaults.deepPrompt : Defaults.prompt)
        let mem = ((try? String(contentsOf: memoryFile, encoding: .utf8)) ?? "")
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
            .map { $0.hasPrefix("- ") ? String($0.dropFirst(2)) : $0 }
        var p = base.trimmingCharacters(in: .whitespacesAndNewlines)
        if !mem.isEmpty { p += "\n\nContexto del usuario (memoria):\n" + mem.map { "- " + $0 }.joined(separator: "\n") }
        return p
    }
}

// MARK: - Textos por defecto

enum Defaults {
    static let prompt = """
    Ves una captura de la pantalla del usuario. Localiza la pregunta, ejercicio o problema principal y responde SOLO con la solución final.
    - Responde siempre en español, aunque la pregunta esté en otro idioma (el código y los nombres propios, tal cual).
    - Una sola línea, de 15 palabras como máximo.
    - Tipo test: la letra y el texto de la opción correcta, en español.
    - Varias preguntas a la vista: respóndelas todas en una línea (1-b, 2-c…).
    - Cálculo: solo el resultado final con unidades, sin el procedimiento. Código: la corrección mínima.
    - Sin explicaciones, sin saludos y sin markdown.
    - Si no hay ninguna pregunta: lo más útil de la pantalla en una línea.
    """

    static let deepPrompt = """
    Ves una captura de la pantalla del usuario. Localiza la pregunta, ejercicio o problema principal y resuélvelo con cuidado.
    - Responde siempre en español, aunque la pregunta esté en otro idioma (el código y los nombres propios, tal cual).
    - Primera línea: la respuesta final, en español (tipo test: la letra y la opción traducida al español).
    - Debajo, el porqué en 2 o 3 líneas cortas (pasos clave o la regla que se aplica).
    - Sin saludos y sin markdown.
    """

    static let memory = """
    # Memoria de Vistazo
    # Cada línea SIN # delante se añade a las instrucciones en todas las preguntas.
    # Escribe aquí tu contexto fijo. Ejemplos (quita el # para activarlos):
    # Estudio Ingeniería Informática; responde con rigor técnico.
    # Prefiero unidades del Sistema Internacional.
    """
}

// MARK: - Limpieza del texto que se pinta

enum AnswerText {
    /// Quita solo el markdown de adorno (negrita, código en línea, vallas de código y títulos).
    /// No toca x**2, **kwargs, #include, #FF8800 ni la sangría del código.
    static func clean(_ s: String) -> String {
        func re(_ t: String, _ p: String, _ r: String) -> String {
            t.replacingOccurrences(of: p, with: r, options: .regularExpression)
        }
        var t = re(s, #"(?m)^[ \t]*```[^\n]*\n?"#, "")
        t = re(t, #"(?<![\w*])\*\*([^*\n]+?)\*\*(?![\w*])"#, "$1")
        t = re(t, #"`([^`\n]+)`"#, "$1")
        t = t.components(separatedBy: "\n").map { line in
            re(re(line, #"^ {0,3}#{1,6}[ \t]+"#, ""), #"[ \t]+$"#, "")
        }.joined(separator: "\n")
        while t.contains("\n\n") { t = t.replacingOccurrences(of: "\n\n", with: "\n") }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
