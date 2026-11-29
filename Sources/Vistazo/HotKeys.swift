import Carbon
import Foundation

/// Atajos globales con Carbon (no piden permiso de Accesibilidad).
enum HotKeys {
    private static var handlers: [UInt32: () -> Void] = [:]
    private static var refs: [EventHotKeyRef] = []
    private static var installed = false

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
}

/// Órdenes por notificación Darwin: `notifyutil -p com.nexus.vistazo.<orden>` (sirve para probar por SSH).
/// Las notificaciones Darwin las puede mandar cualquier proceso, así que solo se obedece si el mando `vistazo`
/// acaba de dejar el testigo ~/.config/vistazo/.remote (una app con sandbox u otro usuario no pueden escribir ahí).
enum Remote {
    static let commands = ["toggle", "deep", "zone", "copy", "cycle", "icon", "test", "testdeep",
                           "probe", "snapshot", "reload", "relaunch", "quit", "hello", "kbreload"]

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
