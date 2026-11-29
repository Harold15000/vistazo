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
        label.frame = NSRect(x: padX, y: padY, width: w, height: h)
        let fs = NSSize(width: w + padX * 2, height: h + padY * 2)
        let vf = screen.visibleFrame
        let m: CGFloat = 12
        var o = NSPoint(x: vf.maxX - fs.width - m, y: vf.minY + m)
        switch s.corner {
        case "bottomLeft": o = NSPoint(x: vf.minX + m, y: vf.minY + m)
        case "topRight": o = NSPoint(x: vf.maxX - fs.width - m, y: vf.maxY - fs.height - m)
        case "topLeft": o = NSPoint(x: vf.minX + m, y: vf.maxY - fs.height - m)
        default: break
        }
        panel.setFrame(NSRect(origin: o, size: fs), display: true)
        view.frame = NSRect(origin: .zero, size: fs)
        view.needsDisplay = true
    }
}
