import AppKit
import SwiftUI

// MARK: - Prueba de un proveedor (botón «Probar» y `--ask`)

@MainActor
enum ProviderProbe {
    struct Outcome {
        var result: Result<String, VError>
        var label: String
        var firstMs: Int
        var totalMs: Int
        var warm: Bool
    }

    /// Imagen de prueba hecha en memoria (pregunta tipo test con respuesta conocida: b) 42).
    static func testImage() -> Data {
        let w = 760, h = 300
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0) else { return Data() }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: w, height: h).fill()
        let text = "Pregunta 3. ¿Cuánto es 17 + 25?\n\n   a) 32\n   b) 42\n   c) 52\n   d) 41"
        (text as NSString).draw(in: NSRect(x: 40, y: 20, width: w - 80, height: h - 50),
                                withAttributes: [.font: NSFont.systemFont(ofSize: 30), .foregroundColor: NSColor.black])
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.85]) ?? Data()
    }

    static func jpeg(from url: URL) -> Data? {
        guard let img = NSImage(contentsOf: url), let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff)
        else { return nil }
        return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.8])
    }

    /// Lanza un trabajo completo con `engine` y llama a `done` en el hilo principal (también si vence `timeout`).
    static func run(engine: Engine, choiceID: String, image: Data, deep: Bool, timeout: Double = 60, prefix: String = "",
                    onText: ((String) -> Void)? = nil, done: @escaping (Outcome) -> Void) {
        let t0 = Date()
        var first: Date?
        var over = false
        func ms(_ d: Date?) -> Int { d.map { Int($0.timeIntervalSince(t0) * 1000) } ?? -1 }
        let job: Job
        do {
            job = try engine.start(choiceID: choiceID, deep: deep)
        } catch let e as VError {
            done(Outcome(result: .failure(e), label: choiceID, firstMs: -1, totalMs: ms(Date()), warm: false))
            return
        } catch {
            done(Outcome(result: .failure(VError(short: "\(error)")), label: choiceID, firstMs: -1, totalMs: 0, warm: false))
            return
        }
        let warm = engine.lastWasWarm
        job.onText = { t in
            if first == nil { first = Date() }
            onText?(t)
        }
        job.onDone = { r in
            guard !over else { return }
            over = true
            done(Outcome(result: r.map { AnswerText.clean($0) }, label: job.label, firstMs: ms(first), totalMs: ms(Date()), warm: warm))
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { [weak job] in
            guard !over else { return }
            over = true
            job?.cancel()
            done(Outcome(result: .failure(VError(short: "sin respuesta en \(Int(timeout)) s")), label: choiceID,
                         firstMs: ms(first), totalMs: ms(Date()), warm: warm))
        }
        let task = deep ? "Resuélvelo y explica brevemente el porqué." : "Resuelve."
        job.send(image: image, prompt: prefix + task)
    }
}

// MARK: - Modelo de la pestaña

@MainActor
final class ProvidersModel: ObservableObject {
    @Published var testing: Set<ProviderKind> = []
    @Published var tests: [ProviderKind: String] = [:]
    @Published var model = Settings.shared.model
    @Published var deepModel = Settings.shared.deepModel
    @Published var fallback = Settings.shared.fallback
    private lazy var engine = Engine(prewarming: false)
    private var center: ProviderStatusCenter { ProviderStatusCenter.shared }

    init(preloaded: [ProviderKind: ProviderStatus]? = nil) {
        if let preloaded { ProviderStatusCenter.shared.preload(preloaded) }
    }

    func refresh(force: Bool = false) { center.refresh(force: force) }

    /// Modelos elegibles agrupados por proveedor: solo los instalados y sin «sin sesión» comprobado.
    var groups: [(ProviderKind, [ModelChoice])] {
        ProviderKind.allCases.compactMap { k in
            if k != .claude, k.binary() == nil { return nil }
            if k != .claude, let st = center.status[k], st.session == .disconnected { return nil }
            return (k, Catalog.models(k))
        }
    }

    func label(_ id: String) -> String { id.isEmpty ? "Nada" : Catalog.find(id).label }

    func save() {
        let s = Settings.shared
        guard s.model != model || s.deepModel != deepModel || s.fallback != fallback else { return }
        s.model = model
        s.deepModel = deepModel
        s.fallback = fallback
        s.save()
        NotificationCenter.default.post(name: .vistazoSettingsChanged, object: nil)
    }

    func probe(_ k: ProviderKind) {
        let cur = Catalog.find(model)
        let id = cur.provider == k.rawValue ? cur.id : (Catalog.models(k).first?.id ?? k.rawValue)
        testing.insert(k)
        tests[k] = "Probando…"
        ProviderProbe.run(engine: engine, choiceID: id, image: ProviderProbe.testImage(), deep: false, timeout: 45) { [weak self] o in
            guard let self else { return }
            self.testing.remove(k)
            switch o.result {
            case .success(let t):
                self.tests[k] = "«\(t)» · \(String(format: "%.1f", Double(o.totalMs) / 1000)) s"
            case .failure(let e):
                self.tests[k] = "Error: \(e.short)"
                if e.short.hasPrefix("sin sesión") { self.center.refresh(k, force: true) }
            }
        }
    }
}

extension Engine {
    /// Motor para pruebas (pestaña Proveedores, `--ask`): sin precalentado automático cada 5 min.
    convenience init(prewarming: Bool) {
        self.init()
        if !prewarming { stopTimer() }
    }
}

// MARK: - Vista

struct ProvidersSettingsView: View {
    @StateObject private var m: ProvidersModel
    @ObservedObject private var center = ProviderStatusCenter.shared
    @ObservedObject private var store = SettingsStore.shared

    init() { _m = StateObject(wrappedValue: ProvidersModel()) }
    init(model: ProvidersModel) { _m = StateObject(wrappedValue: model) }

    var body: some View {
        Form {
            Section {
                ForEach(ProviderKind.allCases) { k in row(k) }
            } header: {
                HStack {
                    Text("Cuentas")
                    Spacer()
                    Button {
                        m.refresh(force: true)
                    } label: {
                        Label("Comprobar", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                    .disabled(!center.checking.isEmpty)
                }
            } footer: {
                Text("Cada uno usa su app oficial con tu suscripción, sin claves de API. Instalar y Conectar abren Terminal; "
                     + "al terminar, Vistazo lo detecta solo.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Section {
                modelPicker("Modelo por defecto", $m.model)
                modelPicker("Modelo a fondo", $m.deepModel)
                fallbackPicker
            } header: {
                Text("Modelos")
            } footer: {
                if let k = center.unavailable(m.model) ?? center.unavailable(m.deepModel) {
                    Label("\(k.name) no está conectado: elige un modelo de un proveedor conectado o conéctalo arriba.",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { m.refresh() }
        .onChange(of: m.model) { m.save() }
        .onChange(of: m.deepModel) { m.save() }
        .onChange(of: m.fallback) { m.save() }
    }

    @ViewBuilder
    private func row(_ k: ProviderKind) -> some View {
        let st = center.status[k]
        let open = store.openGuides.contains(k)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                ProviderIcon(kind: k, size: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(k.name).font(.body.weight(.medium))
                    statusLine(k, st)
                    if let t = m.tests[k], !open {
                        Text(t).font(.caption).foregroundStyle(t.hasPrefix("Error") ? Color.red : Color.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        if open { store.openGuides.remove(k) } else { store.openGuides.insert(k) }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text("Cómo conectar")
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8, weight: .bold))
                            .rotationEffect(.degrees(open ? 180 : 0))
                    }
                }
                .buttonStyle(.link)
                .font(.subheadline)
                .help(open ? "Ocultar los pasos" : "Pasos para conectar \(k.name), con un botón en cada uno")
                primary(k, st)
                    .frame(width: 84, alignment: .trailing)
            }
            if open {
                ProviderGuideView(kind: k, model: m)
                    .padding(.leading, 38)
                    .padding(.top, 12)
                    .padding(.bottom, 4)
            }
        }
        .contextMenu {
            Button("Instalar o actualizar") { center.install(k) }
            Button("Conectar otra cuenta") { center.connect(k) }
            if let p = st?.path { Button("Mostrar en el Finder") { NSWorkspace.shared.selectFile(p, inFileViewerRootedAtPath: "") } }
        }
    }

    /// El botón que toca según el estado: Instalar, Conectar o Probar.
    @ViewBuilder
    private func primary(_ k: ProviderKind, _ st: ProviderStatus?) -> some View {
        if let st {
            if !st.installed {
                Button("Instalar") { center.install(k) }
                    .buttonStyle(.borderedProminent)
                    .help("Abre Terminal con el instalador oficial")
            } else if st.session == .disconnected {
                Button("Conectar") { center.connect(k) }
                    .buttonStyle(.borderedProminent)
                    .help("Abre Terminal y el navegador para iniciar sesión")
            } else {
                Button("Probar") { m.probe(k) }
                    .buttonStyle(.borderedProminent)
                    .disabled(m.testing.contains(k))
                    .help("Resuelve una pregunta de prueba con \(k.name)")
            }
        } else {
            ProgressView().controlSize(.small)
        }
    }

    @ViewBuilder
    private func statusLine(_ k: ProviderKind, _ st: ProviderStatus?) -> some View {
        if let g = center.watching[k] {
            HStack(spacing: 5) {
                ProgressView().controlSize(.mini)
                Text(g == .install ? "Esperando a que termine la instalación…" : "Esperando a que inicies sesión…")
                    .lineLimit(1)
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        } else {
            statusLabel(st, checking: center.checking.contains(k))
        }
    }

    private func statusLabel(_ st: ProviderStatus?, checking: Bool) -> some View {
        let (txt, c): (String, Color) = {
            guard let st else { return (checking ? "Comprobando…" : "—", .secondary) }
            guard st.installed else { return ("No instalado", .secondary) }
            let v = st.version.isEmpty ? "" : " · " + st.version.split(separator: "-").first.map(String.init)!
            switch st.session {
            case .connected: return ("Conectado" + v, .green)
            case .disconnected: return ("Sin sesión" + v, .orange)
            case .unknown: return ("Instalado" + v + (st.detail.isEmpty ? "" : " · " + st.detail), .secondary)
            }
        }()
        // La ruta y la variante (p. ej. el codex de ChatGPT.app), al dejar el ratón encima.
        let location: String = {
            guard let st, let p = st.path else { return "" }
            let v = st.kind.variant(p)
            return v.isEmpty ? p : "\(st.kind.cliName) \(v) · \(p)"
        }()
        return HStack(spacing: 5) {
            Circle().fill(c).frame(width: 7, height: 7)
            Text(txt).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
        }
        .help(location)
    }

    /// Opción de un selector de modelo con el icono de su proveedor (14 pt).
    private func choice(_ text: String, provider: String) -> some View {
        Label {
            Text(text)
        } icon: {
            if let img = ProviderIcons.image(provider, size: 14) { Image(nsImage: img) }
        }
    }

    private func modelPicker(_ title: String, _ sel: Binding<String>) -> some View {
        Picker(title, selection: sel) {
            if !m.groups.flatMap({ $0.1 }).contains(where: { $0.id == sel.wrappedValue }) {
                choice(m.label(sel.wrappedValue), provider: Catalog.find(sel.wrappedValue).provider).tag(sel.wrappedValue)
            }
            ForEach(m.groups, id: \.0) { g in
                Section(g.0.name) {
                    ForEach(g.1, id: \.id) { c in choice(c.label, provider: c.provider).tag(c.id) }
                }
            }
        }
    }

    private var fallbackPicker: some View {
        Picker("Si se agota el cupo, usar", selection: $m.fallback) {
            Text("Nada (avisar)").tag("")
            ForEach(m.groups, id: \.0) { g in
                Section(g.0.name) {
                    // Los de Claude se guardan como alias ("sonnet"), igual que antes: Claude los usa con --fallback-model.
                    ForEach(g.1, id: \.id) { c in choice(c.label, provider: c.provider).tag(c.provider == "claude" ? c.model : c.id) }
                }
            }
        }
    }
}

// MARK: - Órdenes

@MainActor
enum ProviderCommands {
    static let all: [String: CLI.Handler] = [
        "providers": { _ in providers() },
        "ask": { a in ask(a) },
        "render-providers": { a in render(a) },
        "providers-watch": { a in watchTest(a) },
    ]

    /// Hace girar el bucle principal (también la cola main de GCD, que `RunLoop.run(until:)` no atiende sin fuentes).
    static func spin(_ s: Double) { _ = CFRunLoopRunInMode(.defaultMode, s, false) }

    static func providers() -> Int32 {
        var st: [ProviderKind: ProviderStatus] = [:]
        let g = DispatchGroup()
        let lock = NSLock()
        let t0 = Date()
        for k in ProviderKind.allCases {
            g.enter()
            DispatchQueue.global().async {
                let s = ProviderRegistry.status(k, force: true)
                lock.lock(); st[k] = s; lock.unlock()
                g.leave()
            }
        }
        while g.wait(timeout: .now() + 0.05) == .timedOut { spin(0.05) }
        spin(0.1)  // deja guardar las listas de modelos
        for k in ProviderKind.allCases {
            guard let s = st[k] else { continue }
            print("\(k.name.padding(toLength: 12, withPad: " ", startingAt: 0)) \(s.summary)")
            if let p = s.path {
                print("             \(p)\(k == .codex ? " (\(k.variant(p)))" : "")")
                print("             modelos: " + Catalog.models(k).map { $0.id }.joined(separator: ", "))
                if s.session != .connected { print("             conectar: " + k.loginCommand(p)) }
            } else {
                print("             instalar: " + k.installCommand)
            }
        }
        print("comprobado en \(Int(Date().timeIntervalSince(t0) * 1000)) ms")
        let s = Settings.shared
        print("ajustes: modelo=\(s.model) (\(Catalog.find(s.model).label)) a fondo=\(s.deepModel) respaldo=\(s.fallback.isEmpty ? "—" : s.fallback)")
        return 0
    }

    /// `--ask <choiceID> <imagen|test|demo> [deep] [warm] [kb]` (kb: con la base de conocimiento, como la app)
    static func ask(_ a: [String]) -> Int32 {
        guard a.count >= 2 else { print("uso: --ask <proveedor:modelo> <imagen.png|test|demo> [deep] [warm] [kb]"); return 2 }
        let choice = a[0]
        let deep = a.contains("deep")
        let img: Data
        if a[1] == "test" { img = ProviderProbe.testImage() }
        else if a[1] == "demo" { img = DemoQuestion.jpeg() }   // la pregunta de ejemplo de Primeros pasos
        else {
            guard let d = ProviderProbe.jpeg(from: URL(fileURLWithPath: a[1])) else { print("no puedo leer \(a[1])"); return 2 }
            img = d
        }
        let engine = Engine(prewarming: false)
        if a.contains("warm") {
            Settings.shared.model = choice   // solo en memoria: no se guarda
            engine.prewarm(force: true)
            print("precalentando 6 s…")
            spin(6)
        }
        let c = Catalog.find(choice)
        var prefix = ""
        if a.contains("kb") {
            if let kb = KnowledgeCommands.context(for: img) {
                prefix = kb.block + "\n"
                print("kb=\(kb.count) \(kb.mode) ocr=\(kb.ocrMs)ms [\(kb.sources.joined(separator: " | "))]")
            } else {
                print("kb=0")
            }
        }
        print("→ \(c.label) [\(c.id)]\(deep ? " a fondo" : "") imagen \(img.count / 1024) KB")
        var out: ProviderProbe.Outcome?
        ProviderProbe.run(engine: engine, choiceID: choice, image: img, deep: deep, timeout: deep ? 120 : 60,
                          prefix: prefix) { out = $0 }
        while out == nil { spin(0.05) }
        engine.shutdown()
        guard let o = out else { return 1 }
        let w = o.warm ? "precalentado" : "frío"
        switch o.result {
        case .success(let t):
            print("ok \(o.label) \(w) primera=\(o.firstMs)ms total=\(o.totalMs)ms")
            print("«\(t)»")
            return 0
        case .failure(let e):
            print("error \(o.label) \(w) total=\(o.totalMs)ms: \(e.short)\(e.isLimit ? " [límite]" : "")")
            if !e.detail.isEmpty { print("  detalle: \(e.detail.prefix(300))") }
            return 1
        }
    }

    /// `--providers-watch <proveedor> [segundos]`: prueba el sondeo de después de Instalar/Conectar sin abrir Terminal.
    /// Vigila hasta «Conectado» (cada 3 s, como mucho `segundos`) y enseña cada comprobación. Sale con 0 si paró solo.
    static func watchTest(_ a: [String]) -> Int32 {
        guard let k = a.first.flatMap(ProviderKind.parse) else { print("uso: --providers-watch <proveedor> [segundos]"); return 2 }
        let secs = a.dropFirst().first.flatMap(Double.init) ?? 10
        let center = ProviderStatusCenter.shared
        ProviderStatusCenter.pollFor = secs
        let t0 = Date()
        func t() -> String { String(format: "%5.1f s", Date().timeIntervalSince(t0)) }
        center.watch(k, for: .connect)
        print("\(t())  vigilando \(k.name) hasta «Conectado» (cada \(Int(ProviderStatusCenter.pollEvery)) s, \(Int(secs)) s como mucho)")
        var last: Date?
        while center.watching[k] != nil, Date().timeIntervalSince(t0) < secs + 20 {
            spin(0.1)
            if let st = center.status[k], st.checked != last, !center.checking.contains(k) {
                last = st.checked
                print("\(t())  \(st.summary)")
            }
        }
        spin(0.2)
        let stopped = center.watching[k] == nil
        print("\(t())  " + (stopped ? "deja de vigilar" : "FALLO: sigue vigilando"))
        return stopped ? 0 : 1
    }

    /// `--render-providers <salida.png> [dark] [tests]`: pinta la pestaña a 2x con el estado real de este Mac.
    static func render(_ a: [String]) -> Int32 {
        guard let outPath = a.first else { print("uso: --render-providers <salida.png>"); return 2 }
        _ = NSApplication.shared
        var st: [ProviderKind: ProviderStatus] = [:]
        for k in ProviderKind.allCases { st[k] = ProviderRegistry.status(k, force: true) }
        spin(0.1)
        let model = ProvidersModel(preloaded: st)
        if a.contains("tests") { model.tests[.claude] = "«b) 42» · 0.9 s"; model.tests[.grok] = "Error: sin sesión de Grok" }
        let h = a.first { $0.hasPrefix("h=") }.flatMap { Double($0.dropFirst(2)) } ?? 400
        let size = NSSize(width: 600, height: h)
        let host = NSHostingView(rootView: ProvidersSettingsView(model: model).frame(width: size.width, height: size.height))
        host.frame = NSRect(origin: .zero, size: size)
        let win = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
        win.appearance = NSAppearance(named: a.contains("dark") ? .darkAqua : .aqua)
        win.contentView = host
        host.layoutSubtreeIfNeeded()
        spin(0.5)
        host.layoutSubtreeIfNeeded()
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return 1 }
        rep.size = size
        host.cacheDisplay(in: host.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else { return 1 }
        do { try png.write(to: URL(fileURLWithPath: outPath)) } catch { print("\(error)"); return 1 }
        print("→ \(outPath)")
        return 0
    }
}
