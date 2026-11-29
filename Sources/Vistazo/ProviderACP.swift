import Foundation

// MARK: - Antigravity y Grok por ACP (Agent Client Protocol, JSON-RPC por stdio)
//
// `agy acp` y `grok agent stdio` anuncian `promptCapabilities.image = true` en `initialize`, así que la captura va
// dentro del prompt como bloque `image` (sin OCR ni archivos). El proceso se arranca y se deja con la sesión creada
// antes de que llegue la pregunta (como el Claude precalentado): al pulsar solo queda `session/prompt`.
// Sin herramientas: el cliente no ofrece fs ni terminal y rechaza cualquier petición de permiso.

final class AcpJob: Job {
    static func key(_ kind: ProviderKind, _ model: String, _ effort: String, _ system: String) -> String {
        "\(kind.rawValue)|\(model)|\(effort)|\(system.hashValue)"
    }

    let kind: ProviderKind
    let key: String
    let label: String
    let created = Date()
    var onText: ((String) -> Void)?
    var onDone: ((Result<String, VError>) -> Void)?

    private let proc = Process()
    private let inPipe = Pipe()
    private let outPipe = Pipe()
    private let errPipe = Pipe()
    private let q = DispatchQueue(label: "vistazo.acp")
    private let dir: URL
    private let model: String
    private let system: String
    private var buf = Data()
    private var errBuf = Data()
    private var text = ""
    private var nextID = 10
    private var pending: [Int: String] = [:]   // id → método
    private var sessionID: String?
    private var setupError: VError?
    private var queued: (Data, String)?
    private var finished = false
    private var sent = false
    private var exited = false
    /// Marcas de tiempo para el registro (ms desde `created`).
    private(set) var readyMs = -1

    var alive: Bool { q.sync { !exited && !finished && !sent && setupError == nil } && proc.isRunning }

    init(kind: ProviderKind, path: String, model: String, effort: String, system: String) throws {
        self.kind = kind
        self.model = model
        self.system = system
        key = AcpJob.key(kind, model, effort, system)
        label = Catalog.choice(kind, model).label
        dir = Paths.workdir.appendingPathComponent("acp-\(UUID().uuidString.prefix(8))")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        switch kind {
        case .grok:
            var a = ["agent", "--no-leader"]
            if !model.isEmpty { a += ["-m", model] }
            if !effort.isEmpty { a += ["--reasoning-effort", effort] }
            proc.arguments = a + ["stdio"]
        default:
            proc.arguments = ["acp"]
        }
        proc.executableURL = URL(fileURLWithPath: path)
        proc.currentDirectoryURL = dir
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
        q.async {
            self.request("initialize", ["protocolVersion": 1,
                                        "clientCapabilities": ["fs": ["readTextFile": false, "writeTextFile": false], "terminal": false],
                                        "clientInfo": ["name": "Vistazo", "version": (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "dev"]])
        }
    }

    deinit {
        if proc.isRunning { proc.terminate() }
        try? FileManager.default.removeItem(at: dir)
    }

    func send(image: Data, prompt: String) {
        q.async {
            self.sent = true
            if let e = self.setupError { self.fail(e); return }
            if self.sessionID != nil { self.prompt(image, prompt) } else { self.queued = (image, prompt) }
        }
    }

    func cancel() {
        onText = nil
        onDone = nil
        q.async {
            if let s = self.sessionID, self.sent { self.notify("session/cancel", ["sessionId": s]) }
            self.finished = true
        }
        q.asyncAfter(deadline: .now() + 0.2) { if self.proc.isRunning { self.proc.terminate() } }
    }

    // MARK: interno (cola q)

    private func write(_ o: [String: Any]) {
        guard var d = try? JSONSerialization.data(withJSONObject: o) else { return }
        d.append(0x0A)
        do { try inPipe.fileHandleForWriting.write(contentsOf: d) } catch {
            fail(VError(short: "\(kind.service) no responde", detail: "\(error)"))
        }
    }

    private func request(_ method: String, _ params: [String: Any]) {
        nextID += 1
        pending[nextID] = method
        write(["jsonrpc": "2.0", "id": nextID, "method": method, "params": params])
    }

    private func notify(_ method: String, _ params: [String: Any]) {
        write(["jsonrpc": "2.0", "method": method, "params": params])
    }

    private func prompt(_ image: Data, _ p: String) {
        guard let s = sessionID else { return }
        let blocks: [[String: Any]] = [
            ["type": "image", "mimeType": "image/jpeg", "data": image.base64EncodedString()],
            ["type": "text", "text": system + "\n\n" + p + "\n(No uses herramientas ni abras archivos: responde directamente.)"],
        ]
        request("session/prompt", ["sessionId": s, "prompt": blocks])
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
        let method = o["method"] as? String
        if let method, let id = o["id"] {
            // Petición del agente al cliente: permisos y archivos se niegan siempre.
            if method == "session/request_permission" {
                write(["jsonrpc": "2.0", "id": id, "result": ["outcome": ["outcome": "cancelled"]]])
            } else {
                write(["jsonrpc": "2.0", "id": id, "error": ["code": -32601, "message": "Vistazo no ofrece \(method)"]])
            }
            return
        }
        if method == "session/update" {
            guard let p = o["params"] as? [String: Any], let u = p["update"] as? [String: Any],
                  (u["sessionUpdate"] as? String) == "agent_message_chunk",
                  let c = u["content"] as? [String: Any], (c["type"] as? String) == "text", let t = c["text"] as? String,
                  sent else { return }
            text += t
            let snap = text
            DispatchQueue.main.async { [weak self] in self?.onText?(snap) }
            return
        }
        guard method == nil, let id = (o["id"] as? NSNumber)?.intValue, let m = pending.removeValue(forKey: id) else { return }
        if let e = o["error"] as? [String: Any] {
            let msg = [(e["message"] as? String) ?? "", (e["data"] as? String) ?? ""].filter { !$0.isEmpty }.joined(separator: ": ")
            if m == "authenticate" || m == "session/set_model" || m == "session/set_mode" { return }  // opcionales
            let err = VError.from(msg.isEmpty ? "error en \(m)" : msg, service: kind.service)
            if m == "session/prompt" || sent { fail(err) } else { setupError = err }
            return
        }
        let r = o["result"] as? [String: Any] ?? [:]
        switch m {
        case "initialize":
            if kind == .grok { request("authenticate", ["methodId": "cached_token"]) }
            request("session/new", ["cwd": dir.path, "mcpServers": []])
        case "session/new":
            guard let s = r["sessionId"] as? String else { setupError = VError(short: "\(kind.service) no abrió sesión"); return }
            sessionID = s
            readyMs = Int(Date().timeIntervalSince(created) * 1000)
            if kind == .agy && !model.isEmpty { request("session/set_model", ["sessionId": s, "modelId": model]) }
            if let (img, p) = queued { queued = nil; prompt(img, p) }
        case "session/prompt":
            let stop = (r["stopReason"] as? String) ?? "end_turn"
            if !text.isEmpty { finish(text) }
            else if stop == "refusal" { fail(VError(short: "\(kind.service) no quiso responder")) }
            else { fail(VError.from(String(decoding: errBuf, as: UTF8.self), service: kind.service)) }
        default:
            break
        }
    }

    private func eof() {
        exited = true
        guard !finished, sent else { return }
        if !text.isEmpty { finish(text); return }
        q.asyncAfter(deadline: .now() + 0.3) { [self] in
            if let e = setupError { fail(e); return }
            let err = String(decoding: errBuf, as: UTF8.self)
            fail(VError.from(err.isEmpty ? "\(kind.service) se cerró sin responder" : err, service: kind.service))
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
            if self.proc.isRunning { self.proc.terminate() }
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
            if self.proc.isRunning { self.proc.terminate() }
        }
    }
}
