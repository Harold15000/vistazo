import AppKit
import Carbon

final class MenuAction: NSObject {
    let f: () -> Void
    init(_ f: @escaping () -> Void) { self.f = f }
    @objc func run() { f() }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    static weak var shared: AppDelegate?
    static let versionString = "0.3.1"
    var overlay: Overlay!
    var engine: Engine!
    var status: NSStatusItem?
    var menuActions: [MenuAction] = []
    var busy = false
    var lastAnswer = ""
    var gen = 0
    var askedPermission = false
    var lockFD: Int32 = -1
    var version: String { AppDelegate.versionString }

    // MARK: - Arranque

    /// Abrir la app otra vez estando en marcha (doble clic, Spotlight, Launchpad) enseña Ajustes, como en cualquier
    /// app de barra de menús: sin icono en el Dock, es la forma más obvia de llegar al panel.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        SettingsWindow.shared.show()
        return false
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let firstRun = !FileManager.default.fileExists(atPath: Settings.shared.file.path)
        Paths.ensure()
        // ¿Ya hay una abierta? Si es de un binario anterior (se acaba de instalar una versión nueva encima), se le pide
        // que salga; si es la misma, se le pide que salude y esta se va.
        let me = ProcessInfo.processInfo.processIdentifier
        let bid = Bundle.main.bundleIdentifier ?? "com.nexus.vistazo"
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: bid).filter { $0.processIdentifier != me }
        if !others.isEmpty {
            let built = Bundle.main.executableURL
                .flatMap { try? FileManager.default.attributesOfItem(atPath: $0.path)[.modificationDate] as? Date }
            let stale = others.contains { ($0.launchDate ?? .distantPast) < (built ?? .distantPast) }
            Log.w(stale ? "hay una versión anterior abierta: le pido que salga" : "ya estaba abierta: le pido que salude")
            Remote.send(stale ? "quit" : "hello")
        }
        // Una sola instancia: cerrojo del sistema, que se suelta solo al morir el proceso (O_CLOEXEC: los claude
        // hijos no lo heredan). Si otra se está cerrando (reinicio o actualización), se espera hasta 6 s.
        let fd = Darwin.open(Paths.support.appendingPathComponent("vistazo.lock").path,
                             O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        var waited = 0.0
        while fd >= 0 && flock(fd, LOCK_EX | LOCK_NB) != 0 {
            if waited >= 6 {
                Log.w("ya hay otra instancia; salgo")
                Log.flush()
                exit(0)
            }
            Thread.sleep(forTimeInterval: 0.25)
            waited += 0.25
        }
        lockFD = fd
        Paths.cleanTemp()
        Settings.shared.ensureFiles()
        Settings.shared.load()
        overlay = Overlay()
        engine = Engine()
        applyHotKeys()
        Remote.listen { [weak self] cmd in self?.remote(cmd) }
        NotificationCenter.default.addObserver(forName: .vistazoSettingsChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.settingsChanged() }
        }
        NotificationCenter.default.addObserver(forName: .vistazoRunDemo, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.solve(demo: true) }
        }
        NotificationCenter.default.addObserver(forName: .vistazoShowSample, object: nil, queue: .main) { [weak self] n in
            MainActor.assumeIsolated {
                guard let self, !NSScreen.screens.isEmpty else { return }
                self.overlay.apply()
                self.overlay.flash(n.userInfo?["text"] as? String ?? "Así se verá la respuesta", on: Capture.mouseScreen(), seconds: 4)
            }
        }
        refreshStatusItem()
        if !Capture.hasPermission() {
            Log.w("sin permiso de grabación de pantalla")
            // VISTAZO_NO_PROMPT: pruebas por SSH de un .dmg sin que salte el aviso de permiso en la pantalla.
            if ProcessInfo.processInfo.environment["VISTAZO_NO_PROMPT"] == nil {
                Capture.requestPermission()
                watchPermission()
            }
        }
        engine.prewarm()
        Autostart.ensureDefault()
        Knowledge.shared.seedFromBundle()
        Knowledge.shared.reload()
        if firstRun, ProcessInfo.processInfo.environment["VISTAZO_NO_PROMPT"] == nil {
            // Primera vez: aviso en la cápsula y la ventana de Ajustes abierta en Primeros pasos.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                self?.note("Vistazo está listo · pulsa \(HotKeys.displayName(for: "toggle")) sobre una pregunta", seconds: 6)
                SettingsWindow.shared.show(tab: "start")
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(didWake),
                                                          name: NSWorkspace.didWakeNotification, object: nil)
        Log.w("arranque v\(version) modelo=\(Settings.shared.model) claude=\(Paths.claude() ?? "no") "
              + "chatgpt=\(Paths.codex() ?? "no") permiso=\(Capture.hasPermission())")
    }

    func applicationWillTerminate(_ notification: Notification) {
        engine?.shutdown()
    }

    @objc func didWake() {
        engine.prewarm(force: true)
    }

    /// Atajos según Ajustes (por defecto los de siempre). Con Vistazo desactivado, HotKeys solo deja «Ajustes» e «icono».
    func applyHotKeys() {
        let taken = HotKeys.apply([
            "toggle": { [weak self] in self?.toggle() },
            "deep": { [weak self] in self?.solve(deep: true) },
            "zone": { [weak self] in self?.solve(zone: true) },
            "copy": { [weak self] in self?.copyAnswer() },
            "cycle": { [weak self] in self?.cycleModel() },
            "icon": { [weak self] in self?.toggleIcon() },
            "settings": { SettingsWindow.shared.show() },
        ])
        Log.w(taken.isEmpty ? "atajos OK" : "atajos ocupados por otra app: \(taken.joined(separator: ", "))")
        if !taken.isEmpty { note("atajos ocupados por otra app: " + taken.joined(separator: ", "), seconds: 4) }
    }

    /// Algo cambió en Ajustes: se reaplica todo lo que depende de ellos.
    func settingsChanged() {
        overlay.apply()
        refreshStatusItem()
        applyHotKeys()
        engine.prewarm(force: true)
        if !Settings.shared.enabled { stop() }
    }

    // MARK: - Órdenes

    func remote(_ cmd: String) {
        Log.w("orden: \(cmd)")
        guard !NSScreen.screens.isEmpty || ["reload", "relaunch", "quit"].contains(cmd) else {
            Log.w("sin pantallas: ignoro la orden")
            return
        }
        switch cmd {
        case "toggle": toggle()
        case "deep": solve(deep: true)
        case "zone": solve(zone: true)
        case "copy": copyAnswer()
        case "cycle": cycleModel()
        case "icon": toggleIcon()
        case "test": solve(test: true)
        case "testdeep": solve(deep: true, test: true)
        case "demo": solve(demo: true)
        case "probe": probe()
        case "snapshot": snapshot()
        case "reload":
            Settings.shared.load()
            overlay.apply()
            refreshStatusItem()
            engine.prewarm(force: true)
            Knowledge.shared.reload()
        case "kbreload": Knowledge.shared.reload()
        case "settings": SettingsWindow.shared.show()
        case "hello":
            // Se ha vuelto a abrir la app (Spotlight, Aplicaciones, Launchpad) estando ya en marcha: se enseña Ajustes.
            SettingsWindow.shared.show()
        case "relaunch": relaunch()
        case "quit": NSApp.terminate(nil)
        default: break
        }
    }

    /// El atajo principal: si hay algo en pantalla (o pensando), lo quita; si no, resuelve.
    func toggle() {
        guard !NSScreen.screens.isEmpty, Settings.shared.enabled else { return }
        if overlay.isShown || busy { stop() } else { solve() }
    }

    func stop() {
        Capture.cancelZone()
        gen += 1
        busy = false
        engine.cancel()
        overlay.hide()
        engine.prewarm()
    }

    func solve(deep: Bool = false, zone: Bool = false, test: Bool = false, demo: Bool = false) {
        guard !NSScreen.screens.isEmpty else { Log.w("sin pantallas"); return }
        guard Settings.shared.enabled || test || demo else { note("Vistazo está desactivado", seconds: 1.5); return }
        Capture.cancelZone()
        if overlay.isShown || busy {
            engine.cancel()
            overlay.hide(animated: false)
        }
        gen += 1
        let g = gen
        busy = true
        let s = Settings.shared
        Task { [weak self] in
            guard let self else { return }
            do {
                let shot: Capture.Shot
                if demo {
                    // Pregunta de ejemplo integrada (Primeros pasos › Probar ahora): sin captura ni archivos.
                    shot = Capture.Shot(jpeg: DemoQuestion.jpeg(), size: DemoQuestion.size, screen: Capture.mouseScreen(), ms: 0)
                } else if test {
                    guard let f = Paths.testImage() else { throw VError(short: "no hay imagen de prueba") }
                    shot = try Capture.load(file: f, maxEdge: s.maxEdge)
                } else if zone {
                    // Sin permiso, screencapture solo ve el fondo de escritorio: mejor el aviso del permiso.
                    guard Capture.hasPermission() else {
                        throw CaptureFailure(reason: "TCC: sin permiso de grabación de pantalla")
                    }
                    guard let z = try await Capture.zone(maxEdge: s.maxEdge) else {
                        if g == self.gen { self.busy = false }
                        return
                    }
                    shot = z
                } else {
                    shot = try await Capture.grab(target: s.target, maxEdge: s.maxEdge)
                }
                guard g == self.gen else { return }
                self.overlay.thinking(on: shot.screen)
                let kb = await Knowledge.shared.context(for: shot.jpeg)
                guard g == self.gen else { return }
                self.ask(shot, deep: deep, test: test || demo, g: g, choiceID: deep ? s.deepModel : s.model, model: nil, kb: kb)
            } catch let e as VError {
                guard g == self.gen else { return }
                self.busy = false
                self.showError(e.short, on: Capture.mouseScreen())
            } catch {
                guard g == self.gen else { return }
                self.busy = false
                self.captureFailed(error)
            }
        }
    }

    private func ask(_ shot: Capture.Shot, deep: Bool, test: Bool, g: Int, choiceID: String, model: String?,
                     kb: KBContext? = nil) {
        let s = Settings.shared
        overlay.thinking(on: shot.screen)
        let job: Job
        do {
            job = try engine.start(choiceID: choiceID, deep: deep, model: model)
        } catch let e as VError {
            busy = false
            showError(e.short, on: shot.screen)
            return
        } catch {
            busy = false
            showError("\(error)", on: shot.screen)
            return
        }
        let tSend = Date()
        var first: Date?
        job.onText = { [weak self] txt in
            guard let self, g == self.gen else { return }
            if first == nil { first = Date() }
            let t = AnswerText.clean(txt)
            if !t.isEmpty { self.overlay.show(t, on: shot.screen) }
        }
        job.onDone = { [weak self] r in
            guard let self, g == self.gen else { return }
            func ms(_ d: Date?) -> Int { d.map { Int($0.timeIntervalSince(tSend) * 1000) } ?? -1 }
            switch r {
            case .success(let txt):
                self.busy = false
                let t = AnswerText.clean(txt)
                self.lastAnswer = t
                self.overlay.show(t.isEmpty ? "—" : t, on: shot.screen)
                self.overlay.scheduleAutoHide()
                let warm = self.engine.lastWasWarm ? "precalentado(\(Int(self.engine.lastWarmAge))s)" : "frío"
                var line = "ok \(job.label)\(deep ? " a fondo" : "") captura=\(shot.ms)ms "
                    + "\(Int(shot.size.width))x\(Int(shot.size.height)) \(shot.jpeg.count / 1024)KB \(warm) "
                    + "primera=\(ms(first))ms total=\(ms(Date()))ms"
                if let kb { line += " kb=\(kb.count) \(kb.mode)\(kb.ocrMs > 0 ? " ocr=\(kb.ocrMs)ms" : "")" }
                if let kb, test || s.logAnswers, !kb.sources.isEmpty { line += " [\(kb.sources.joined(separator: " | "))]" }
                if test || s.logAnswers { line += " «\(t)»" }
                Log.w(line)
                self.engine.prewarm()
            case .failure(let e):
                let c = Catalog.find(choiceID)
                let fb = s.fallback
                let fbID = fb.contains(":") || fb == "chatgpt" ? fb : "claude:" + fb
                if e.isLimit, model == nil, !fb.isEmpty, fbID != c.id {
                    Log.w("límite en \(job.label): repito con \(fb)")
                    self.ask(shot, deep: deep, test: test, g: g, choiceID: choiceID, model: fb, kb: kb)
                    return
                }
                self.busy = false
                self.showError(e.short, on: shot.screen)
                Log.w("error \(job.label): \(e.short) | \(e.detail.prefix(400))")
                self.engine.prewarm()
            }
        }
        // Si el CLI se cuelga (red caída, API saturada), la cápsula no se queda pensando para siempre.
        let limit: Double = deep ? max(120, s.timeout) : s.timeout
        if limit > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + limit) { [weak self, weak job] in
                guard let self, let job, g == self.gen, self.busy, self.engine.active === job else { return }
                Log.w("sin respuesta de \(job.label) en \(Int(limit)) s: cancelo")
                self.engine.cancel()
                self.busy = false
                self.showError("sin respuesta en \(Int(limit)) s", on: shot.screen)
                self.engine.prewarm()
            }
        }
        let task = deep ? "Resuélvelo y explica brevemente el porqué." : "Resuelve."
        job.send(image: shot.jpeg, prompt: (kb.map { $0.block + "\n" } ?? "") + task)
    }

    private func showError(_ msg: String, on screen: NSScreen) {
        overlay.show("× " + msg, on: screen, error: true)
        overlay.scheduleAutoHide(seconds: 6)
    }

    private func captureFailed(_ error: Error) {
        let screen = Capture.mouseScreen()
        Log.w("captura falló: \(error) permiso=\(Capture.hasPermission())")
        let tcc = "\(error)".contains("TCC") || "\(error)".contains("-3801") || !Capture.hasPermission()
        if tcc {
            // Si el permiso se dio con la app abierta, macOS no lo aplica hasta reiniciarla: se reinicia sola
            // (como mucho una vez cada 5 min) cuando ya está concedido o cuando ya se le abrieron los Ajustes.
            let last = UserDefaults.standard.double(forKey: "lastPermissionRelaunch")
            if (Capture.hasPermission() || askedPermission), Date().timeIntervalSince1970 - last > 300 {
                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "lastPermissionRelaunch")
                overlay.flash("aplicando el permiso… vuelve a pulsar en 2 s", on: screen, seconds: 2)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in self?.relaunch() }
                return
            }
            showError("falta el permiso de grabación de pantalla", on: screen)
            if !askedPermission {
                askedPermission = true
                Capture.openPermissionSettings()
            }
        } else {
            showError("no pude capturar la pantalla", on: screen)
        }
    }

    /// Mientras no haya permiso, mira cada 3 s; en cuanto se concede, se reinicia para que macOS lo aplique.
    private func watchPermission() {
        Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] t in
            MainActor.assumeIsolated {
                guard Capture.hasPermission() else { return }
                t.invalidate()
                Log.w("permiso de grabación concedido: reinicio")
                self?.relaunch()
            }
        }
    }

    /// Reinicio limpio. Con el LaunchAgent cargado, `kickstart -k` mata esta instancia y arranca otra; si no lo
    /// está (app abierta a mano), se relanza con LaunchServices y esta sale (la nueva espera al cerrojo).
    func relaunch() {
        Log.w("reinicio")
        engine?.shutdown()
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        p.arguments = ["kickstart", "-k", "gui/\(getuid())/com.nexus.vistazo"]
        p.terminationHandler = { proc in
            let st = proc.terminationStatus
            DispatchQueue.main.async {
                if st == 0 { Log.flush(); exit(0) }
                Log.w("kickstart falló (\(st)): me relanzo con LaunchServices")
                let c = NSWorkspace.OpenConfiguration()
                c.createsNewApplicationInstance = true
                NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: c) { _, err in
                    if let err { Log.w("no pude relanzarme: \(err)") }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { Log.flush(); exit(0) }
            }
        }
        do { try p.run() } catch { Log.flush(); exit(1) }  // salida ≠ 0: si viene de launchd, KeepAlive la relanza
    }

    func copyAnswer() {
        guard !lastAnswer.isEmpty else {
            note("nada que copiar", seconds: 0.9)
            return
        }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(lastAnswer, forType: .string)
        note("copiado", seconds: 0.9)
    }

    /// Aviso breve en la cápsula (si no hay ninguna pantalla, no se pinta nada).
    private func note(_ msg: String, seconds: Double? = nil) {
        guard !NSScreen.screens.isEmpty else { return }
        if let seconds { overlay.flash(msg, on: Capture.mouseScreen(), seconds: seconds) }
        else { overlay.flash(msg, on: Capture.mouseScreen()) }
    }

    func cycleModel() {
        let list = Catalog.available
        guard !list.isEmpty else { return }
        let i = list.firstIndex { $0.id == Settings.shared.model } ?? -1
        let next = list[(i + 1) % list.count]
        setModel(next.id)
        note("Modelo: \(next.label)")
    }

    func setModel(_ id: String) {
        Settings.shared.model = id
        Settings.shared.save()
        engine.prewarm(force: true)
        Log.w("modelo → \(id)")
    }

    func toggleIcon() {
        let s = Settings.shared
        s.menuIcon.toggle()
        s.save()
        refreshStatusItem()
        note(s.menuIcon ? "icono visible" : "icono oculto · \(HotKeys.displayName(for: "icon")) lo recupera")
    }

    private func probe() {
        Task {
            do {
                let s = try await Capture.grab(target: Settings.shared.target, maxEdge: Settings.shared.maxEdge)
                Log.w("probe OK \(Int(s.size.width))x\(Int(s.size.height)) \(s.jpeg.count / 1024)KB \(s.ms)ms "
                      + "permiso=\(Capture.hasPermission())")
            } catch {
                Log.w("probe falló: \(error) permiso=\(Capture.hasPermission())")
            }
        }
    }

    private func snapshot() {
        let url = Paths.cache.appendingPathComponent("capsula.png")
        guard let png = overlay.renderPNG(over: Paths.testImage()) else {
            Log.w("snapshot: nada que pintar")
            return
        }
        try? png.write(to: url)
        Log.w("snapshot → \(url.path)")
    }

    // MARK: - Menú de la barra (opcional)

    private func refreshStatusItem() {
        if Settings.shared.menuIcon {
            guard status == nil else { return }
            let it = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            let img = NSImage(systemSymbolName: "eye", accessibilityDescription: "Vistazo")
            img?.isTemplate = true
            it.button?.image = img
            let m = NSMenu()
            m.autoenablesItems = false
            m.delegate = self
            it.menu = m
            status = it
        } else if let st = status {
            NSStatusBar.system.removeStatusItem(st)
            status = nil
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menuActions.removeAll()
        let s = Settings.shared
        func k(_ id: String) -> String { let n = HotKeys.displayName(for: id); return n.isEmpty ? "" : "      " + n }
        menu.addItem(item(s.enabled ? "Vistazo activado" : "Vistazo desactivado", on: s.enabled) {
            s.enabled.toggle(); s.save()
            NotificationCenter.default.post(name: .vistazoSettingsChanged, object: nil)
        })
        menu.addItem(.separator())
        let acts: [NSMenuItem] = [
            item("Resolver" + k("toggle")) { [weak self] in self?.later { $0.solve() } },
            item("A fondo" + k("deep")) { [weak self] in self?.later { $0.solve(deep: true) } },
            item("Elegir zona" + k("zone")) { [weak self] in self?.later { $0.solve(zone: true) } },
        ]
        acts.forEach { $0.isEnabled = s.enabled; menu.addItem($0) }
        menu.addItem(.separator())
        let models = Catalog.available
        menu.addItem(sub("Modelo", models.map { c in
            item(c.label, on: s.model == c.id) { [weak self] in self?.setModel(c.id) }
        }))
        menu.addItem(sub("Modelo a fondo", models.map { c in
            item(c.label, on: s.deepModel == c.id) { s.deepModel = c.id; s.save() }
        }))
        menu.addItem(sub("Capturar", [
            item("Ventana activa", on: s.target == "window") { s.target = "window"; s.save() },
            item("Pantalla entera", on: s.target == "screen") { s.target = "screen"; s.save() },
        ]))
        menu.addItem(.separator())
        let ops: [(String, Double)] = [("Casi invisible", 0.2), ("Discreta", 0.4), ("Normal", 0.6), ("Opaca", 0.85)]
        menu.addItem(sub("Transparencia", ops.map { (n, v) in
            item(n, on: abs(s.opacity - v) < 0.01) { [weak self] in s.opacity = v; s.save(); self?.preview() }
        }))
        let sizes: [Double] = [11, 12, 13, 14, 16]
        menu.addItem(sub("Letra", sizes.map { v in
            item("\(Int(v)) pt", on: s.fontSize == v) { [weak self] in s.fontSize = v; s.save(); self?.preview() }
        }))
        let corners: [(String, String)] = [("Abajo a la derecha", "bottomRight"), ("Abajo a la izquierda", "bottomLeft"),
                                           ("Arriba a la derecha", "topRight"), ("Arriba a la izquierda", "topLeft")]
        menu.addItem(sub("Posición", corners.map { (n, v) in
            item(n, on: s.corner == v) { [weak self] in s.corner = v; s.save(); self?.preview() }
        }))
        let hides: [(String, Double)] = [("Nunca", 0), ("A los 10 s", 10), ("A los 20 s", 20), ("A los 45 s", 45)]
        menu.addItem(sub("Ocultar sola", hides.map { (n, v) in
            item(n, on: s.autoHide == v) { s.autoHide = v; s.save() }
        }))
        menu.addItem(.separator())
        let copy = item("Copiar última respuesta" + k("copy")) { [weak self] in self?.copyAnswer() }
        copy.isEnabled = !lastAnswer.isEmpty
        menu.addItem(copy)
        menu.addItem(item("Cambiar de modelo" + k("cycle")) { [weak self] in self?.cycleModel() })
        menu.addItem(item("Instrucciones y memoria…") { SettingsWindow.shared.show(tab: "instructions") })
        let info = NSMenuItem(title: Knowledge.shared.summary, action: nil, keyEquivalent: "")
        info.isEnabled = false
        menu.addItem(sub("Base de conocimiento", [
            item("Usar base de conocimiento", on: s.kbEnabled) {
                s.kbEnabled.toggle(); s.save()
                NotificationCenter.default.post(name: .vistazoSettingsChanged, object: nil)
            },
            info,
            .separator(),
            item("Gestionar colecciones…") { SettingsWindow.shared.show(tab: "knowledge") },
            item("Añadir documentos…") { [weak self] in self?.later { $0.importKB() } },
            item("Abrir carpeta") { NSWorkspace.shared.open(Paths.kb) },
            item("Recargar") { Knowledge.shared.reload() },
        ]))
        menu.addItem(.separator())
        menu.addItem(item("Ajustes…" + k("settings")) { SettingsWindow.shared.show() })
        menu.addItem(item("Ocultar este icono" + k("icon")) { [weak self] in self?.toggleIcon() })
        menu.addItem(item("Salir de Vistazo") { NSApp.terminate(nil) })
    }

    private func item(_ title: String, on: Bool = false, _ f: @escaping () -> Void) -> NSMenuItem {
        let a = MenuAction(f)
        menuActions.append(a)
        let it = NSMenuItem(title: title, action: #selector(MenuAction.run), keyEquivalent: "")
        it.target = a
        it.state = on ? .on : .off
        return it
    }

    private func sub(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
        let it = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let m = NSMenu()
        m.autoenablesItems = false
        items.forEach { m.addItem($0) }
        it.submenu = m
        return it
    }

    /// Las acciones del menú esperan a que se cierre, para no capturarlo.
    private func later(_ f: @escaping (AppDelegate) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            if let self { f(self) }
        }
    }

    private func preview() {
        overlay.apply()
        note("Así se verá la respuesta", seconds: 1.8)
    }

    /// "Añadir documentos…": PDF, Word, RTF, Markdown, texto, carpetas o un .zip con todo.
    func importKB() {
        NSApp.activate(ignoringOtherApps: true)
        let p = NSOpenPanel()
        p.title = "Añadir a la base de conocimiento"
        p.message = "PDF, PowerPoint, Word, Excel, imágenes, texto, una carpeta o un .zip (van a la colección General)"
        p.prompt = "Añadir"
        p.canChooseFiles = true
        p.canChooseDirectories = true
        p.allowsMultipleSelection = true
        guard p.runModal() == .OK else { return }
        let n = Knowledge.shared.importItems(p.urls)
        Log.w("conocimiento: importados \(n) documentos")
        note(n == 0 ? "no encontré documentos que pueda leer" : "añadiendo \(n) documentos…", seconds: 2)
        Knowledge.shared.reload { [weak self] in
            guard n > 0 else { return }
            self?.note("Base de conocimiento: \(Knowledge.shared.summary)", seconds: 3)
        }
    }

    private func edit(_ url: URL) {
        let textEdit = URL(fileURLWithPath: "/System/Applications/TextEdit.app")
        NSWorkspace.shared.open([url], withApplicationAt: textEdit, configuration: NSWorkspace.OpenConfiguration())
    }
}
