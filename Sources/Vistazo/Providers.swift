import Foundation

struct VError: Error, CustomStringConvertible {
    var short: String
    var detail: String = ""
    var isLimit = false
    var description: String { detail.isEmpty ? short : "\(short): \(detail)" }

    static func from(_ raw: String, service: String = "Claude") -> VError {
        let t = raw.lowercased()
        let limit = ["rate limit", "rate_limit", "usage limit", "limit reached", "hit your limit", "too many requests",
                     "429", "overloaded", "529", "quota", "out of extra usage", "hour limit", "weekly limit"]
        if limit.contains(where: { t.contains($0) }) {
            return VError(short: "límite de uso de \(service)", detail: raw, isLimit: true)
        }
        let auth = ["not logged in", "/login", "log in", "invalid api key", "authenticat", "401", "oauth", "credential"]
        if auth.contains(where: { t.contains($0) }) { return VError(short: "sin sesión de \(service)", detail: raw) }
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ")
        return VError(short: s.isEmpty ? "\(service) no respondió" : String(s.prefix(70)), detail: raw)
    }
}

/// Un trabajo de respuesta: recibe la captura y va devolviendo texto.
protocol Job: AnyObject {
    var label: String { get }
    var onText: ((String) -> Void)? { get set }
    var onDone: ((Result<String, VError>) -> Void)? { get set }
    func send(image: Data, prompt: String)
    func cancel()
}

// MARK: - Claude (CLI oficial `claude -p`, suscripción de Claude)

final class ClaudeJob: Job {
    static func key(_ model: String, _ effort: String, _ system: String) -> String {
        "\(model)|\(effort)|\(system.hashValue)"
    }

    let key: String
    let label: String
    let created = Date()
    var onText: ((String) -> Void)?
    var onDone: ((Result<String, VError>) -> Void)?

    private let proc = Process()
    private let inPipe = Pipe()
    private let outPipe = Pipe()
    private let errPipe = Pipe()
    private let q = DispatchQueue(label: "vistazo.claude")
    private var buf = Data()
    private var errBuf = Data()
    private var text = ""
    private var finished = false
    private var sent = false
    private var exited = false

    /// Listo para recibir una pregunta (proceso precalentado y sin usar).
    var alive: Bool { q.sync { !exited && !finished && !sent } && proc.isRunning }

    init(path: String, model: String, effort: String, system: String, fallback: String) throws {
        key = ClaudeJob.key(model, effort, system)
        label = model
        var args = ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
                    "--include-partial-messages", "--model", model, "--effort", effort, "--tools", "",
                    "--safe-mode", "--strict-mcp-config", "--no-session-persistence", "--system-prompt", system]
        if !fallback.isEmpty && fallback != model { args += ["--fallback-model", fallback] }
        proc.executableURL = URL(fileURLWithPath: path)
        proc.arguments = args
        proc.currentDirectoryURL = Paths.workdir
        proc.environment = Paths.childEnv()
        proc.standardInput = inPipe
        proc.standardOutput = outPipe
        proc.standardError = errPipe
        outPipe.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            guard let self else { h.readabilityHandler = nil; return }
            if d.isEmpty {
                h.readabilityHandler = nil
                self.q.async { self.eof() }
            } else {
                self.q.async { self.consume(d) }
            }
        }
        errPipe.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            guard let self, !d.isEmpty else { h.readabilityHandler = nil; return }
            self.q.async { if self.errBuf.count < 32_000 { self.errBuf.append(d) } }
        }
        try proc.run()
    }

    deinit {
        if proc.isRunning { proc.terminate() }
    }

    func send(image: Data, prompt: String) {
        q.sync { sent = true }
        let content: [[String: Any]] = [
            ["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": image.base64EncodedString()]],
            ["type": "text", "text": prompt],
        ]
        let msg: [String: Any] = ["type": "user", "message": ["role": "user", "content": content]]
        guard var data = try? JSONSerialization.data(withJSONObject: msg) else {
            q.async { self.fail(VError(short: "no pude preparar la captura")) }
            return
        }
        data.append(0x0A)
        let h = inPipe.fileHandleForWriting
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                try h.write(contentsOf: data)
                try h.close()
            } catch {
                guard let self else { return }
                self.q.async { self.fail(VError(short: "Claude no responde", detail: "\(error)")) }
            }
        }
    }

    func cancel() {
        onText = nil
        onDone = nil
        q.async { self.finished = true }
        if proc.isRunning { proc.terminate() }
    }

    // MARK: interno (cola q)

    private func consume(_ d: Data) {
        buf.append(d)
        while let i = buf.firstIndex(of: 0x0A) {
            let line = buf.subdata(in: buf.startIndex..<i)
            buf = buf.subdata(in: buf.index(after: i)..<buf.endIndex)
            handle(line)
        }
    }

    private func handle(_ line: Data) {
        guard !finished, let o = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { return }
        switch o["type"] as? String {
        case "stream_event":
            guard let ev = o["event"] as? [String: Any], (ev["type"] as? String) == "content_block_delta",
                  let delta = ev["delta"] as? [String: Any], (delta["type"] as? String) == "text_delta",
                  let t = delta["text"] as? String else { return }
            text += t
            let snap = text
            DispatchQueue.main.async { [weak self] in self?.onText?(snap) }
        case "result":
            let isErr = (o["is_error"] as? Bool) ?? false
            let sub = (o["subtype"] as? String) ?? "success"
            let res = (o["result"] as? String) ?? ""
            if isErr || sub != "success" {
                let err = String(data: errBuf, encoding: .utf8) ?? ""
                fail(VError.from(res.isEmpty ? (err.isEmpty ? sub : err) : res))
            } else {
                finish(res.isEmpty ? text : res)
            }
        default:
            break
        }
    }

    private func eof() {
        exited = true
        guard !finished, sent else { return }
        if !text.isEmpty { finish(text); return }
        // Deja llegar lo que quede de stderr: ahí suele venir el motivo (sin sesión, límite, opción nueva…).
        q.asyncAfter(deadline: .now() + 0.3) { [self] in
            let err = String(data: errBuf, encoding: .utf8) ?? ""
            fail(VError.from(err.isEmpty ? "Claude se cerró sin responder" : err))
        }
    }

    private func finish(_ s: String) {
        guard !finished else { return }
        finished = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let cb = self.onDone
            self.onDone = nil
            cb?(.success(s))
        }
    }

    private func fail(_ e: VError) {
        guard !finished else { return }
        finished = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let cb = self.onDone
            self.onDone = nil
            cb?(.failure(e))
        }
    }
}

// MARK: - ChatGPT (Codex CLI que trae la app de ChatGPT, con la sesión de ChatGPT)

final class CodexJob: Job {
    let label: String
    var onText: ((String) -> Void)?
    var onDone: ((Result<String, VError>) -> Void)?

    private let path: String
    private let model: String
    private let effort: String
    private let system: String
    private var proc: Process?
    private var file: URL?
    private let q = DispatchQueue(label: "vistazo.codex")
    private var buf = Data()
    private var errBuf = Data()
    private var text = ""
    private var lastError = ""
    private var finished = false

    init(path: String, model: String, effort: String, system: String) {
        self.path = path
        self.model = model
        self.effort = effort
        self.system = system
        label = model.isEmpty ? "ChatGPT" : Catalog.choice(.codex, model).label
    }

    deinit {
        if let p = proc, p.isRunning { p.terminate() }
        if let f = file { try? FileManager.default.removeItem(at: f) }
    }

    func send(image: Data, prompt: String) {
        let f = Paths.cache.appendingPathComponent("c-\(UUID().uuidString).jpg")
        do {
            try image.write(to: f, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: f.path)
        } catch {
            q.async { self.fail(VError(short: "no pude guardar la captura")) }
            return
        }
        file = f
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        var args = ["exec", "--skip-git-repo-check", "--ephemeral", "--ignore-user-config", "--ignore-rules",
                    "-s", "read-only", "--json", "--color", "never", "-c", "model_reasoning_effort=\"\(effort)\""]
        if !model.isEmpty { args += ["-m", model] }
        // `--` antes del texto: si las instrucciones empiezan por «-», codex no las toma por una opción.
        args += ["-i", f.path, "--",
                 system + "\n\n" + prompt + "\n(No ejecutes comandos ni abras archivos: responde directamente.)"]
        p.arguments = args
        p.currentDirectoryURL = Paths.workdir
        p.environment = Paths.childEnv()
        p.standardInput = FileHandle.nullDevice
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        out.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            guard let self else { h.readabilityHandler = nil; return }
            if d.isEmpty {
                h.readabilityHandler = nil
                self.q.async { self.eof() }
            } else {
                self.q.async { self.consume(d) }
            }
        }
        err.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            guard let self, !d.isEmpty else { h.readabilityHandler = nil; return }
            self.q.async { if self.errBuf.count < 32_000 { self.errBuf.append(d) } }
        }
        proc = p
        do {
            try p.run()
        } catch {
            q.async { self.fail(VError(short: "no pude abrir ChatGPT", detail: "\(error)")) }
        }
    }

    func cancel() {
        onText = nil
        onDone = nil
        q.async {
            self.finished = true
            self.cleanup()
        }
        if let p = proc, p.isRunning { p.terminate() }
    }

    private func consume(_ d: Data) {
        buf.append(d)
        while let i = buf.firstIndex(of: 0x0A) {
            let line = buf.subdata(in: buf.startIndex..<i)
            buf = buf.subdata(in: buf.index(after: i)..<buf.endIndex)
            handle(line)
        }
    }

    private func handle(_ line: Data) {
        guard !finished, let o = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { return }
        let type = (o["type"] as? String) ?? ""
        if let item = o["item"] as? [String: Any], (item["type"] as? String) == "agent_message",
           let t = item["text"] as? String, !t.isEmpty {
            text = t
            DispatchQueue.main.async { [weak self] in self?.onText?(t) }
        }
        switch type {
        case "turn.completed":
            if text.isEmpty { fail(VError.from(lastError, service: "ChatGPT")) } else { finish(text) }
        case "turn.failed":
            let msg = ((o["error"] as? [String: Any])?["message"] as? String) ?? lastError
            fail(VError.from(msg, service: "ChatGPT"))
        case "error":
            lastError = (o["message"] as? String) ?? lastError
        default:
            break
        }
    }

    private func eof() {
        cleanup()
        guard !finished else { return }
        if !text.isEmpty { finish(text); return }
        q.asyncAfter(deadline: .now() + 0.3) { [self] in  // deja llegar lo que quede de stderr
            let err = String(data: errBuf, encoding: .utf8) ?? ""
            fail(VError.from(lastError.isEmpty ? err : lastError, service: "ChatGPT"))
        }
    }

    private func cleanup() {
        if let f = file {
            try? FileManager.default.removeItem(at: f)
            file = nil
        }
    }

    private func finish(_ s: String) {
        guard !finished else { return }
        finished = true
        cleanup()
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let cb = self.onDone
            self.onDone = nil
            cb?(.success(s))
        }
    }

    private func fail(_ e: VError) {
        guard !finished else { return }
        finished = true
        cleanup()
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let cb = self.onDone
            self.onDone = nil
            cb?(.failure(e))
        }
    }
}

// MARK: - Motor: elige proveedor y mantiene uno precalentado (Claude, Antigravity o Grok)

@MainActor
final class Engine {
    private(set) var active: Job?
    private(set) var lastWasWarm = false
    private(set) var lastWarmAge = 0.0
    private var warm: ClaudeJob?
    private var warmAcp: AcpJob?
    private var timer: Timer?

    init() {
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.prewarm() }
        }
    }

    /// Modelo de Claude de respaldo para `--fallback-model`: solo si el ajuste es un alias de Claude
    /// ("sonnet" o "claude:sonnet"); si apunta a otro proveedor lo gestiona `start(model:)`.
    static func claudeFallback(_ f: String) -> String {
        if f.hasPrefix("claude:") { return String(f.dropFirst(7)) }
        return f.contains(":") || ProviderKind(rawValue: f) != nil || f == "chatgpt" ? "" : f
    }

    static func effort(_ k: ProviderKind, deep: Bool) -> String {
        switch k {
        case .grok: return deep ? "high" : "low"
        default: return ""
        }
    }

    /// Deja el CLI del modelo por defecto arrancado y esperando la siguiente captura
    /// (Claude: de ~2,5 s a ~0,6 s en el Mac; Antigravity/Grok: proceso + sesión ACP ya creados).
    func prewarm(force: Bool = false) {
        let s = Settings.shared
        let c = Catalog.find(s.model)
        let sys = s.systemPrompt(deep: false)
        if s.prewarm, c.provider == "claude", let path = Paths.claude() {
            warmAcp?.cancel(); warmAcp = nil
            let key = ClaudeJob.key(c.model, s.effort, sys)
            if !force, let w = warm, w.alive, w.key == key, Date().timeIntervalSince(w.created) < 20 * 60 { return }
            warm?.cancel()
            warm = nil
            do {
                warm = try ClaudeJob(path: path, model: c.model, effort: s.effort, system: sys, fallback: Engine.claudeFallback(s.fallback))
            } catch {
                Log.w("no pude precalentar Claude: \(error)")
            }
            return
        }
        warm?.cancel(); warm = nil
        guard s.prewarm, let k = ProviderKind(rawValue: c.provider), k == .agy || k == .grok, let path = k.binary(),
              ProviderRegistry.cached(k)?.session != .disconnected else {
            warmAcp?.cancel(); warmAcp = nil
            return
        }
        let eff = Engine.effort(k, deep: false)
        let key = AcpJob.key(k, c.model, eff, sys)
        if !force, let w = warmAcp, w.alive, w.key == key, Date().timeIntervalSince(w.created) < 20 * 60 { return }
        warmAcp?.cancel()
        warmAcp = nil
        do {
            warmAcp = try AcpJob(kind: k, path: path, model: c.model, effort: eff, system: sys)
        } catch {
            Log.w("no pude precalentar \(k.name): \(error)")
        }
    }

    /// `model`: alias de Claude para repetir con otro modelo (límite de uso) o, si trae «:», otro id de modelo
    /// completo ("grok:grok-4.6", "chatgpt"…) al que se cambia de proveedor.
    func start(choiceID: String, deep: Bool, model: String? = nil) throws -> Job {
        cancel()
        if let m = model, m.contains(":") || m == "chatgpt" { return try start(choiceID: m, deep: deep) }
        let s = Settings.shared
        let c = Catalog.find(choiceID)
        let sys = s.systemPrompt(deep: deep)
        let kind = ProviderKind(rawValue: c.provider) ?? .claude
        switch kind {
        case .codex:
            guard let path = Paths.codex() ?? kind.binary() else { throw VError(short: "no encuentro ChatGPT en este Mac") }
            lastWasWarm = false
            let j = CodexJob(path: path, model: c.model, effort: deep ? "medium" : "low", system: sys)
            active = j
            return j
        case .agy, .grok:
            guard let path = kind.binary() else { throw VError(short: "no encuentro \(kind.name) en este Mac") }
            let eff = Engine.effort(kind, deep: deep)
            let key = AcpJob.key(kind, c.model, eff, sys)
            if let w = warmAcp, w.alive, w.key == key {
                lastWasWarm = true
                lastWarmAge = Date().timeIntervalSince(w.created)
                warmAcp = nil
                active = w
                return w
            }
            lastWasWarm = false
            lastWarmAge = 0
            let j = try AcpJob(kind: kind, path: path, model: c.model, effort: eff, system: sys)
            active = j
            return j
        case .claude:
            break
        }
        guard let path = Paths.claude() else { throw VError(short: "no encuentro Claude Code en este Mac") }
        let m = model ?? c.model
        let effort = deep ? s.deepEffort : s.effort
        let key = ClaudeJob.key(m, effort, sys)
        if let w = warm, w.alive, w.key == key {
            lastWasWarm = true
            lastWarmAge = Date().timeIntervalSince(w.created)
            warm = nil
            active = w
            return w
        }
        lastWasWarm = false
        lastWarmAge = 0
        let j = try ClaudeJob(path: path, model: m, effort: effort, system: sys, fallback: Engine.claudeFallback(s.fallback))
        active = j
        return j
    }

    func cancel() {
        active?.cancel()
        active = nil
    }

    func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    func shutdown() {
        cancel()
        warm?.cancel()
        warm = nil
        warmAcp?.cancel()
        warmAcp = nil
    }
}
