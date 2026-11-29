import AppKit
import SwiftUI

extension Notification.Name {
    /// «Ver ejemplo» en Ajustes › Apariencia: la app enseña la cápsula real con `userInfo["text"]`.
    static let vistazoShowSample = Notification.Name("VistazoShowSample")
}

extension Settings {
    /// Vistazo activado: si no, los atajos no hacen nada (salvo Abrir Ajustes y el icono) y la cápsula no sale.
    var enabled: Bool {
        get { raw["enabled"] as? Bool ?? true }
        set { raw["enabled"] = newValue }
    }

    /// Atajos personalizados: acción → «ctrl+cmd+shift+space» ("" = sin atajo). Lo que falta usa el de por defecto.
    var hotkeys: [String: String] {
        get { raw["hotkeys"] as? [String: String] ?? [:] }
        set { raw["hotkeys"] = newValue.isEmpty ? nil : newValue }
    }
}

/// Valores por defecto de la apariencia (los mismos que trae `Settings`).
enum AppearanceDefaults {
    static let opacity = 0.4, textOpacity = 0.92, fontSize = 12.0, maxWidth = 440.0
    static let corner = "bottomRight", autoHide = 0.0
}

/// Puente entre las vistas SwiftUI y `Settings.shared`: cada cambio se guarda y se avisa a la app.
@MainActor
final class SettingsStore: ObservableObject {
    static let shared = SettingsStore()

    @Published var tab: SettingsTab = .general
    @Published var recording: String?
    @Published var shortcutError: String?
    @Published var permission = Capture.hasPermission()
    /// Guías «Cómo conectar» abiertas en Proveedores (se conservan al cambiar de pestaña).
    @Published var openGuides: Set<ProviderKind> = []
    /// Y, dentro de cada guía, el apartado «Si prefieres hacerlo a mano».
    @Published var openManual: Set<ProviderKind> = []
    /// Solo para las fotos del README (`--render-settings` con VISTAZO_RENDER_DEMO=1): se pinta el permiso concedido y el
    /// arranque activado, sin tocar nada de verdad.
    static var renderDemo = false
    /// Lo que haya que guardar antes de cerrar (p. ej. el texto del editor de instrucciones).
    var flushers: [String: () -> Void] = [:]
    private var monitor: Any?
    private var pending: Timer?

    var s: Settings { Settings.shared }

    /// Binding a una propiedad de Settings que guarda (agrupando los cambios seguidos de un deslizador) y avisa.
    func bind<T>(_ kp: ReferenceWritableKeyPath<Settings, T>) -> Binding<T> {
        Binding(get: { Settings.shared[keyPath: kp] },
                set: { [weak self] v in
                    self?.objectWillChange.send()
                    Settings.shared[keyPath: kp] = v
                    self?.scheduleCommit()
                })
    }

    func scheduleCommit() {
        pending?.invalidate()
        pending = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.commit() }
        }
    }

    func commit() {
        pending?.invalidate()
        pending = nil
        Settings.shared.save()
        NotificationCenter.default.post(name: .vistazoSettingsChanged, object: nil)
    }

    func refresh() {
        permission = SettingsStore.renderDemo || Capture.hasPermission()
        objectWillChange.send()
    }

    /// Mira el permiso de grabación (Primeros pasos lo hace cada 2 s) y solo avisa si ha cambiado.
    func recheckPermission() {
        let p = SettingsStore.renderDemo || Capture.hasPermission()
        if p != permission { permission = p }
    }

    // MARK: Abrir al iniciar sesión

    var autostartOn: Bool { SettingsStore.renderDemo || Autostart.isInstalled }

    func setAutostart(_ on: Bool) {
        guard !SettingsStore.renderDemo else { return }
        objectWillChange.send()
        if on { Autostart.install() } else { Autostart.remove() }
        commit()
    }

    func flush() {
        stopRecording()
        flushers.values.forEach { $0() }
        if pending != nil { commit() }
    }

    // MARK: Apariencia

    func resetAppearance() {
        objectWillChange.send()
        let d = AppearanceDefaults.self
        s.opacity = d.opacity; s.textOpacity = d.textOpacity; s.fontSize = d.fontSize
        s.maxWidth = d.maxWidth; s.corner = d.corner; s.autoHide = d.autoHide
        commit()
    }

    func showSample() {
        if pending != nil { commit() }
        NotificationCenter.default.post(name: .vistazoShowSample, object: nil, userInfo: ["text": SettingsStore.sample])
    }

    static let sample = "b) La mitocondria produce la mayor parte del ATP de la célula"

    // MARK: Atajos

    func shortcut(_ id: String) -> Shortcut? { HotKeys.shortcut(for: id) }

    func setShortcut(_ id: String, _ sc: Shortcut?) {
        objectWillChange.send()
        var h = s.hotkeys
        h[id] = sc?.text ?? ""
        // Lo que coincide con el valor por defecto no se guarda: así una versión futura puede cambiarlo.
        if let def = HotKeys.actions.first(where: { $0.id == id })?.defaultText, h[id] == def { h[id] = nil }
        if HotKeys.actions.first(where: { $0.id == id })?.defaultText == nil, h[id] == "" { h[id] = nil }
        s.hotkeys = h
        commit()
    }

    func resetShortcuts() {
        stopRecording()
        objectWillChange.send()
        s.hotkeys = [:]
        shortcutError = nil
        commit()
    }

    func startRecording(_ id: String) {
        stopRecording(resume: false)
        shortcutError = nil
        recording = id
        HotKeys.suspend()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            MainActor.assumeIsolated { self?.handle(e) }
            return nil
        }
    }

    func stopRecording(resume: Bool = true) {
        if let m = monitor { NSEvent.removeMonitor(m) }
        let was = monitor != nil
        monitor = nil
        recording = nil
        if was && resume { HotKeys.resume() }
    }

    private func handle(_ e: NSEvent) {
        guard let id = recording else { return }
        let f = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var mods: UInt32 = 0
        if f.contains(.command) { mods |= Shortcut.cmd }
        if f.contains(.shift) { mods |= Shortcut.shift }
        if f.contains(.option) { mods |= Shortcut.opt }
        if f.contains(.control) { mods |= Shortcut.ctrl }
        let code = UInt32(e.keyCode)
        if mods == 0 && code == 53 { shortcutError = nil; stopRecording(); return }      // Esc: cancelar
        if mods == 0 && (code == 51 || code == 117) {                                    // ⌫: sin atajo
            shortcutError = nil
            stopRecording(resume: false)
            setShortcut(id, nil)
            HotKeys.resume()
            return
        }
        let sc = Shortcut(keyCode: code, mods: mods)
        guard sc.isValid else {
            shortcutError = "\(sc.display) no vale: añade ⌘, ⌃ o ⌥ a la combinación."
            return
        }
        if let other = HotKeys.actions.first(where: { $0.id != id && shortcut($0.id) == sc }) {
            shortcutError = "\(sc.display) ya lo usa «\(other.title)». Elige otra combinación."
            return
        }
        shortcutError = nil
        stopRecording(resume: false)
        setShortcut(id, sc)
        HotKeys.resume()
    }
}
