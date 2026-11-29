import Carbon
import Foundation

/// Un atajo: código de tecla físico (independiente de la distribución del teclado) + modificadores Carbon.
struct Shortcut: Equatable, Hashable {
    var keyCode: UInt32
    var mods: UInt32

    static let cmd = UInt32(cmdKey), shift = UInt32(shiftKey), opt = UInt32(optionKey), ctrl = UInt32(controlKey)

    /// Texto estable que se guarda en config.json: «ctrl+opt+cmd+shift+space» (modificadores en orden fijo).
    var text: String {
        var p: [String] = []
        if mods & Shortcut.ctrl != 0 { p.append("ctrl") }
        if mods & Shortcut.opt != 0 { p.append("opt") }
        if mods & Shortcut.cmd != 0 { p.append("cmd") }
        if mods & Shortcut.shift != 0 { p.append("shift") }
        p.append(KeyNames.token(keyCode))
        return p.joined(separator: "+")
    }

    init(keyCode: UInt32, mods: UInt32) {
        self.keyCode = keyCode
        self.mods = mods & (Shortcut.cmd | Shortcut.shift | Shortcut.opt | Shortcut.ctrl)
    }

    init?(text: String) {
        let parts = text.lowercased().split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let last = parts.last, let code = KeyNames.code(last) else { return nil }
        var m: UInt32 = 0
        for p in parts.dropLast() {
            switch p {
            case "ctrl", "control": m |= Shortcut.ctrl
            case "opt", "option", "alt": m |= Shortcut.opt
            case "cmd", "command": m |= Shortcut.cmd
            case "shift": m |= Shortcut.shift
            default: return nil
            }
        }
        self.init(keyCode: code, mods: m)
    }

    /// Nombre visible, con el mismo orden que usa la app: ⌃⌥⌘⇧ + tecla («⌘⇧Espacio», «⌃⌘⇧C»).
    var display: String {
        var s = ""
        if mods & Shortcut.ctrl != 0 { s += "⌃" }
        if mods & Shortcut.opt != 0 { s += "⌥" }
        if mods & Shortcut.cmd != 0 { s += "⌘" }
        if mods & Shortcut.shift != 0 { s += "⇧" }
        return s + KeyNames.display(keyCode)
    }

    /// Necesita ⌘, ⌃ o ⌥ (⇧ sola no basta), salvo las teclas de función.
    var isValid: Bool {
        mods & (Shortcut.cmd | Shortcut.opt | Shortcut.ctrl) != 0 || KeyNames.isFunctionKey(keyCode)
    }
}

/// Tabla de teclas por código físico (posición ANSI/ISO) y nombres visibles según la distribución activa.
enum KeyNames {
    static let tokens: [UInt32: String] = [
        0: "a", 1: "s", 2: "d", 3: "f", 4: "h", 5: "g", 6: "z", 7: "x", 8: "c", 9: "v", 10: "section", 11: "b",
        12: "q", 13: "w", 14: "e", 15: "r", 16: "y", 17: "t", 18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5",
        24: "equal", 25: "9", 26: "7", 27: "minus", 28: "8", 29: "0", 30: "rbracket", 31: "o", 32: "u",
        33: "lbracket", 34: "i", 35: "p", 36: "return", 37: "l", 38: "j", 39: "quote", 40: "k", 41: "semicolon",
        42: "backslash", 43: "comma", 44: "slash", 45: "n", 46: "m", 47: "period", 48: "tab", 49: "space",
        50: "grave", 51: "delete", 53: "escape", 76: "enter", 117: "forwarddelete", 115: "home", 119: "end",
        116: "pageup", 121: "pagedown", 123: "left", 124: "right", 125: "down", 126: "up",
        122: "f1", 120: "f2", 99: "f3", 118: "f4", 96: "f5", 97: "f6", 98: "f7", 100: "f8", 101: "f9",
        109: "f10", 103: "f11", 111: "f12", 105: "f13", 107: "f14", 113: "f15", 106: "f16", 64: "f17",
        79: "f18", 80: "f19", 90: "f20",
    ]
    private static let codes: [String: UInt32] = Dictionary(uniqueKeysWithValues: tokens.map { ($1, $0) })
    private static let special: [UInt32: String] = [
        49: "Espacio", 36: "↩", 76: "⌤", 48: "⇥", 51: "⌫", 117: "⌦", 53: "⎋", 115: "↖", 119: "↘",
        116: "⇞", 121: "⇟", 123: "←", 124: "→", 125: "↓", 126: "↑",
    ]

    static func token(_ code: UInt32) -> String { tokens[code] ?? "key\(code)" }

    static func code(_ token: String) -> UInt32? {
        if let c = codes[token] { return c }
        if token.hasPrefix("key"), let n = UInt32(token.dropFirst(3)) { return n }
        return nil
    }

    static func isFunctionKey(_ code: UInt32) -> Bool {
        guard let t = tokens[code], t.hasPrefix("f"), t.count <= 3 else { return false }
        return Int(t.dropFirst()) != nil
    }

    static func display(_ code: UInt32) -> String {
        if let s = special[code] { return s }
        if let t = tokens[code], isFunctionKey(code) { return t.uppercased() }
        if let c = translate(code), !c.isEmpty { return c.uppercased() }
        return tokens[code]?.uppercased() ?? "Tecla \(code)"
    }

    /// Carácter que produce la tecla en la distribución actual (p. ej. en el teclado español, 41 → «Ñ»).
    private static func translate(_ code: UInt32) -> String? {
        guard let src = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let ptr = TISGetInputSourceProperty(src, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(ptr).takeUnretainedValue() as Data
        var dead: UInt32 = 0
        var chars = [UniChar](repeating: 0, count: 4)
        var len = 0
        let st = data.withUnsafeBytes { raw -> OSStatus in
            guard let layout = raw.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return -1 }
            return UCKeyTranslate(layout, UInt16(code), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                  OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 4, &len, &chars)
        }
        guard st == noErr, len > 0 else { return nil }
        let s = String(utf16CodeUnits: chars, count: len).trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? nil : s
    }
}

/// Atajos globales con Carbon (no piden permiso de Accesibilidad).
enum HotKeys {
    private static var handlers: [UInt32: () -> Void] = [:]
    private static var refs: [EventHotKeyRef] = []
    private static var installed = false
    private static var lastActions: [String: () -> Void] = [:]

    /// Acciones configurables, en el orden en que salen en Ajustes. Los valores por defecto son los de siempre.
    struct Action { let id: String; let title: String; let defaultText: String? }
    static let actions: [Action] = [
        Action(id: "toggle", title: "Resolver / ocultar", defaultText: "cmd+shift+space"),
        Action(id: "deep", title: "A fondo", defaultText: "ctrl+cmd+shift+space"),
        Action(id: "zone", title: "Elegir zona", defaultText: "opt+cmd+shift+space"),
        Action(id: "copy", title: "Copiar respuesta", defaultText: "ctrl+cmd+shift+c"),
        Action(id: "cycle", title: "Cambiar de modelo", defaultText: "ctrl+cmd+shift+m"),
        Action(id: "icon", title: "Mostrar u ocultar el icono", defaultText: "ctrl+cmd+shift+v"),
        Action(id: "settings", title: "Abrir Ajustes", defaultText: nil),
    ]
    /// Acciones que siguen funcionando con Vistazo desactivado (para poder volver a activarlo).
    static let alwaysOn: Set<String> = ["settings", "icon"]

    /// Atajo efectivo de una acción: el guardado en Ajustes ("" = sin atajo) o el de por defecto.
    static func shortcut(for id: String) -> Shortcut? {
        let t = Settings.shared.hotkeys[id] ?? actions.first { $0.id == id }?.defaultText
        guard let t, !t.isEmpty else { return nil }
        return Shortcut(text: t)
    }

    /// Nombre visible del atajo de una acción («⌘⇧Espacio») o "" si no tiene. Útil para los títulos del menú.
    static func displayName(for id: String) -> String { shortcut(for: id)?.display ?? "" }

    static func install() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            guard let event else { return OSStatus(eventNotHandledErr) }
            var hk = EventHotKeyID()
            let st = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                       nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            guard st == noErr else { return st }
            let id = hk.id
            DispatchQueue.main.async { HotKeys.fire(id) }
            return noErr
        }, 1, &spec, nil, nil)
    }

    static func fire(_ id: UInt32) { handlers[id]?() }

    @discardableResult
    static func register(id: UInt32, key: UInt32, mods: UInt32, _ f: @escaping () -> Void) -> Bool {
        var ref: EventHotKeyRef?
        let hid = EventHotKeyID(signature: OSType(0x5653_5A4F), id: id)  // 'VSZO'
        let st = RegisterEventHotKey(key, mods, hid, GetApplicationEventTarget(), 0, &ref)
        guard st == noErr, let ref else { return false }
        handlers[id] = f
        refs.append(ref)
        return true
    }

    static func unregisterAll() {
        for r in refs { UnregisterEventHotKey(r) }
        refs.removeAll()
        handlers.removeAll()
    }

    /// Quita todos los atajos y registra los de Ajustes. `actions`: id de acción → qué hacer.
    /// Con Vistazo desactivado solo actúan las acciones de `alwaysOn`. Devuelve los atajos que otra app ya usa.
    @discardableResult
    static func apply(_ actions: [String: () -> Void]) -> [String] {
        install()
        unregisterAll()
        lastActions = actions
        var taken: [String] = []
        for (i, a) in self.actions.enumerated() {
            guard let f = actions[a.id], let sc = shortcut(for: a.id) else { continue }
            let id = a.id
            let wrapped = {
                guard Settings.shared.enabled || HotKeys.alwaysOn.contains(id) else { return }
                f()
            }
            if !register(id: UInt32(i + 1), key: sc.keyCode, mods: sc.mods, wrapped) { taken.append(sc.display) }
        }
        Log.w(taken.isEmpty ? "atajos OK" : "atajos ocupados por otra app: \(taken.joined(separator: ", "))")
        return taken
    }

    /// Mientras se graba un atajo en Ajustes se sueltan todos (si no, Carbon se tragaría la combinación).
    static func suspend() { unregisterAll() }
    static func resume() { if !lastActions.isEmpty { apply(lastActions) } }

    /// Comprueba que los atajos por defecto dan la vuelta texto → código → texto y su nombre visible.
    static func selftest() -> Bool {
        let cs = Shortcut.cmd | Shortcut.shift
        let expected: [String: (UInt32, UInt32, String)] = [
            "toggle": (49, cs, "⌘⇧Espacio"),
            "deep": (49, cs | Shortcut.ctrl, "⌃⌘⇧Espacio"),
            "zone": (49, cs | Shortcut.opt, "⌥⌘⇧Espacio"),
            "copy": (8, cs | Shortcut.ctrl, "⌃⌘⇧C"),
            "cycle": (46, cs | Shortcut.ctrl, "⌃⌘⇧M"),
            "icon": (9, cs | Shortcut.ctrl, "⌃⌘⇧V"),
        ]
        var ok = true
        for a in actions {
            guard let t = a.defaultText else { print("OK    \(a.id): sin atajo por defecto"); continue }
            let sc = Shortcut(text: t)
            var good = false
            if let sc, let e = expected[a.id] {
                good = sc.text == t && sc.keyCode == e.0 && sc.mods == e.1 && sc.display == e.2 && sc.isValid
            }
            ok = ok && good
            print("\(good ? "OK   " : "FALLO") \(a.id): \(t) → key=\(sc?.keyCode ?? 999) mods=\(sc?.mods ?? 0) "
                  + "«\(sc?.display ?? "?")» → \(sc?.text ?? "?")")
        }
        let roundTrip = KeyNames.tokens.allSatisfy { Shortcut(text: "cmd+" + $0.value)?.keyCode == $0.key }
        print("\(roundTrip ? "OK   " : "FALLO") ida y vuelta de las \(KeyNames.tokens.count) teclas de la tabla")
        let rejects = Shortcut(text: "shift+a")?.isValid == false && Shortcut(text: "cmd+nada") == nil
            && Shortcut(text: "f5")?.isValid == true && Shortcut(text: "hyper+a") == nil
            && Shortcut(text: "cmd+f")?.isValid == true && !KeyNames.isFunctionKey(3)
        print("\(rejects ? "OK   " : "FALLO") validación (⇧A no vale, F5 sí, nombres desconocidos fuera)")
        print("info  distribución actual: tecla 41 → «\(KeyNames.display(41))», tecla 39 → «\(KeyNames.display(39))»")
        return ok && roundTrip && rejects
    }
}

/// Órdenes por notificación Darwin: `notifyutil -p com.nexus.vistazo.<orden>` (sirve para probar por SSH).
/// Las notificaciones Darwin las puede mandar cualquier proceso, así que solo se obedece si el mando `vistazo`
/// acaba de dejar el testigo ~/.config/vistazo/.remote (una app con sandbox u otro usuario no pueden escribir ahí).
enum Remote {
    static let commands = ["toggle", "deep", "zone", "copy", "cycle", "icon", "test", "testdeep",
                           "probe", "snapshot", "reload", "relaunch", "quit", "hello", "kbreload", "settings", "demo"]

    /// Manda una orden a la instancia que esté corriendo (deja el testigo y publica la notificación).
    static func send(_ cmd: String) {
        FileManager.default.createFile(atPath: tokenFile.path, contents: nil, attributes: [.posixPermissions: 0o600])
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFNotificationName("com.nexus.vistazo.\(cmd)" as CFString), nil, nil, true)
    }
    private static var handler: ((String) -> Void)?
    private static let token = NSObject()
    static var tokenFile: URL { Paths.config.appendingPathComponent(".remote") }

    /// El testigo vale una sola vez y durante 15 s.
    static func authorized() -> Bool {
        let fm = FileManager.default
        guard let a = try? fm.attributesOfItem(atPath: tokenFile.path),
              let m = a[.modificationDate] as? Date else { return false }
        try? fm.removeItem(at: tokenFile)
        return abs(m.timeIntervalSinceNow) < 15
    }

    static func listen(_ h: @escaping (String) -> Void) {
        handler = h
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        let observer = UnsafeRawPointer(Unmanaged.passUnretained(token).toOpaque())
        for c in commands {
            CFNotificationCenterAddObserver(center, observer, { _, _, name, _, _ in
                guard let raw = name?.rawValue else { return }
                let full = raw as String
                let cmd = String(full.split(separator: ".").last ?? "")
                DispatchQueue.main.async {
                    guard Remote.authorized() else { Log.w("orden \(cmd) ignorada: sin testigo"); return }
                    Remote.handler?(cmd)
                }
            }, "com.nexus.vistazo.\(c)" as CFString, nil, .deliverImmediately)
        }
    }
}
