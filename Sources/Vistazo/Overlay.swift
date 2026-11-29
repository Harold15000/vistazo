import AppKit

/// Fondo de la cápsula: rectángulo redondeado semitransparente.
final class CapsuleView: NSView {
    var fill = NSColor.black.withAlphaComponent(0.4)
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        fill.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 7, yRadius: 7).fill()
    }
}

/// La cápsula: panel sin bordes, encima de todo, que no roba el foco y que los clics atraviesan.
@MainActor
final class Overlay {
    private let panel: NSPanel
    let view: CapsuleView
    private let label: NSTextField
    private(set) var isShown = false
    private var dots: Timer?
    private var hideTimer: Timer?
    private var hideGen = 0
    private let padX: CGFloat = 9
    private let padY: CGFloat = 5

    init() {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 60, height: 22),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        view = CapsuleView(frame: NSRect(x: 0, y: 0, width: 60, height: 22))
        label = NSTextField(wrappingLabelWithString: "")
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.becomesKeyOnlyIfNeeded = true
        panel.alphaValue = 0
        panel.contentView = view
        label.isEditable = false
        label.isSelectable = false
        label.isBordered = false
        label.drawsBackground = false
        label.maximumNumberOfLines = 0
        label.lineBreakMode = .byWordWrapping
        view.addSubview(label)
        apply()
    }

    func apply() {
        view.fill = NSColor.black.withAlphaComponent(CGFloat(Settings.shared.opacity))
        view.needsDisplay = true
    }

    func thinking(on screen: NSScreen) {
        cancelTimers()
        var n = 1
        set("·", on: screen, dim: true)
        dots = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                n = n % 3 + 1
                self?.set(String(repeating: "·", count: n), on: screen, dim: true)
            }
        }
        fadeIn()
    }

    func show(_ text: String, on screen: NSScreen, error: Bool = false) {
        cancelTimers()
        set(text, on: screen, dim: false, error: error)
        fadeIn()
    }

    func flash(_ text: String, on screen: NSScreen, seconds: Double = 1.2) {
        show(text, on: screen)
        scheduleAutoHide(seconds: seconds)
    }

    func scheduleAutoHide(seconds: Double? = nil) {
        let secs = seconds ?? Settings.shared.autoHide
        guard secs > 0 else { return }
        hideTimer?.invalidate()
        hideTimer = Timer.scheduledTimer(withTimeInterval: secs, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.hide() }
        }
    }

    func hide(animated: Bool = true) {
        cancelTimers()
        guard isShown else { return }
        isShown = false
        hideGen += 1
        let g = hideGen
        if !animated {
            panel.alphaValue = 0
            panel.orderOut(nil)
            return
        }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.12
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, g == self.hideGen, !self.isShown else { return }
                self.panel.orderOut(nil)
            }
        })
    }

    /// Pinta la cápsula actual (para comprobar su aspecto sin capturar la pantalla), opcionalmente sobre un fondo.
    func renderPNG(over background: URL?) -> Data? {
        guard view.bounds.width > 1, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let bgURL = background, let bg = NSImage(contentsOf: bgURL) else {
            return rep.representation(using: .png, properties: [:])
        }
        let capsule = NSImage(size: view.bounds.size)
        capsule.addRepresentation(rep)
        let size = bg.size
        let out = NSImage(size: size)
        out.lockFocus()
        bg.draw(in: NSRect(origin: .zero, size: size))
        let m: CGFloat = 12
        capsule.draw(in: NSRect(x: size.width - view.bounds.width - m, y: m,
                                width: view.bounds.width, height: view.bounds.height))
        out.unlockFocus()
        guard let tiff = out.tiffRepresentation, let r = NSBitmapImageRep(data: tiff) else { return nil }
        return r.representation(using: .png, properties: [:])
    }

    // MARK: - Interno

    private func fadeIn() {
        hideGen += 1
        if isShown && panel.alphaValue > 0.99 { return }
        isShown = true
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.12
            panel.animator().alphaValue = 1
        }
    }

    private func cancelTimers() {
        dots?.invalidate()
        dots = nil
        hideTimer?.invalidate()
        hideTimer = nil
    }

    private func set(_ text: String, on screen: NSScreen, dim: Bool, error: Bool = false) {
        let fs = Overlay.layout(label, in: view, text: text, padding: NSSize(width: padX, height: padY), dim: dim, error: error)
        let o = Overlay.origin(for: fs, in: screen.visibleFrame, corner: Settings.shared.corner)
        panel.setFrame(NSRect(origin: o, size: fs), display: true)
        view.frame = NSRect(origin: .zero, size: fs)
        view.needsDisplay = true
    }
}

// MARK: - Aspecto compartido y dibujo sin pantalla

extension Overlay {
    /// Pone `text` en la etiqueta con el estilo de la cápsula (letra, opacidad y sombra de Ajustes), la coloca dentro de
    /// `view` y devuelve el tamaño de la cápsula. Lo usan la cápsula de pantalla y las fotos (`render`).
    @discardableResult
    static func layout(_ label: NSTextField, in view: CapsuleView, text: String, padding: NSSize,
                       dim: Bool, error: Bool) -> NSSize {
        let s = Settings.shared
        var alpha = CGFloat(s.textOpacity)
        if dim { alpha *= 0.7 }
        let base = error ? NSColor(calibratedRed: 1, green: 0.66, blue: 0.62, alpha: 1) : NSColor.white
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.55)
        shadow.shadowBlurRadius = 1.5
        shadow.shadowOffset = NSSize(width: 0, height: -0.5)
        let para = NSMutableParagraphStyle()
        para.lineBreakMode = .byWordWrapping
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: CGFloat(s.fontSize), weight: .medium),
            .foregroundColor: base.withAlphaComponent(alpha),
            .shadow: shadow,
            .paragraphStyle: para,
        ]
        label.attributedStringValue = NSAttributedString(string: text, attributes: attrs)
        let maxW = CGFloat(s.maxWidth)
        let need = label.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: maxW, height: 10_000))
            ?? NSSize(width: 40, height: 16)
        let w = ceil(min(maxW, need.width)), h = ceil(need.height)
        label.frame = NSRect(x: padding.width, y: padding.height, width: w, height: h)
        let fs = NSSize(width: w + padding.width * 2, height: h + padding.height * 2)
        view.frame = NSRect(origin: .zero, size: fs)
        view.needsDisplay = true
        return fs
    }

    /// Esquina de la cápsula dentro de `vf` (coordenadas de Cocoa, origen abajo a la izquierda), a 12 pt del borde.
    static func origin(for fs: NSSize, in vf: NSRect, corner: String) -> NSPoint {
        let m: CGFloat = 12
        switch corner {
        case "bottomLeft": return NSPoint(x: vf.minX + m, y: vf.minY + m)
        case "topRight": return NSPoint(x: vf.maxX - fs.width - m, y: vf.maxY - fs.height - m)
        case "topLeft": return NSPoint(x: vf.minX + m, y: vf.maxY - fs.height - m)
        default: return NSPoint(x: vf.maxX - fs.width - m, y: vf.minY + m)
        }
    }

    /// Pinta la cápsula de verdad con `text` sobre `background`, como si el fondo fuera una pantalla de ese tamaño en puntos
    /// (esquina, letra, opacidad y ancho de Ajustes), a `scale` píxeles por punto. No abre ni enseña ninguna ventana.
    /// Con `text` vacío pinta solo el fondo, al mismo tamaño (para superponer fotogramas píxel a píxel).
    static func render(_ text: String, over background: NSImage, scale: CGFloat = 2) -> NSBitmapImageRep? {
        let size = background.size
        func bitmap(_ s: NSSize) -> NSBitmapImageRep? {
            let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int((s.width * scale).rounded(.up)),
                                     pixelsHigh: Int((s.height * scale).rounded(.up)), bitsPerSample: 8, samplesPerPixel: 4,
                                     hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
            r?.size = s
            return r
        }
        var capsule: (NSImage, NSRect)?
        if !text.isEmpty {
            let view = CapsuleView(frame: NSRect(x: 0, y: 0, width: 60, height: 22))
            view.fill = NSColor.black.withAlphaComponent(CGFloat(Settings.shared.opacity))
            let label = NSTextField(wrappingLabelWithString: "")
            label.isEditable = false
            label.isSelectable = false
            label.isBordered = false
            label.drawsBackground = false
            label.maximumNumberOfLines = 0
            label.lineBreakMode = .byWordWrapping
            view.addSubview(label)
            let fs = layout(label, in: view, text: text, padding: NSSize(width: 9, height: 5), dim: false, error: false)
            guard let rep = bitmap(fs) else { return nil }
            view.cacheDisplay(in: view.bounds, to: rep)
            let img = NSImage(size: fs)
            img.addRepresentation(rep)
            let o = origin(for: fs, in: NSRect(origin: .zero, size: size), corner: Settings.shared.corner)
            capsule = (img, NSRect(origin: o, size: fs))
        }
        guard let out = bitmap(size), let ctx = NSGraphicsContext(bitmapImageRep: out) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        background.draw(in: NSRect(origin: .zero, size: size))
        if let c = capsule { c.0.draw(in: c.1, from: .zero, operation: .sourceOver, fraction: 1) }
        ctx.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()
        return out
    }
}
