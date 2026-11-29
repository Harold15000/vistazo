import AppKit

extension Notification.Name {
    /// «Probar ahora» en Primeros pasos: la app resuelve la pregunta de ejemplo integrada (`DemoQuestion`) con el flujo
    /// normal y enseña la respuesta en la cápsula de verdad.
    static let vistazoRunDemo = Notification.Name("VistazoRunDemo")
}

/// Pregunta de ejemplo integrada: una tarjeta de cuestionario neutra, dibujada en código (sin archivos).
/// La usan «Probar ahora» (Primeros pasos) y las fotos del README (`--render-demo`). Es vectorial: `image()` sale nítida a
/// cualquier escala y `jpeg()` es lo que recibe la IA (1280×800 píxeles).
enum DemoQuestion {
    static let size = NSSize(width: 1280, height: 800)
    static let header = "Repaso · Ciencias"
    static let question = "¿Cuál es el planeta más grande del sistema solar?"
    static let options = ["a) Marte", "b) Júpiter", "c) Venus", "d) Tierra"]
    /// Respuestas de muestra para las fotos (la normal y la «a fondo», de tres líneas).
    static let answer = "b) Júpiter"
    static let deepAnswer = "b) Júpiter\nEs el de más masa: más del doble que el resto de planetas juntos.\n"
        + "Su diámetro es unas 11 veces el de la Tierra."

    static func image() -> NSImage {
        NSImage(size: size, flipped: true) { r in
            DemoQuestion.draw(in: r)
            return true
        }
    }

    /// Lo que se manda a la IA: JPEG de 1280×800 píxeles.
    static func jpeg(quality: Double = 0.85) -> Data {
        bitmap(scale: 1)?.representation(using: .jpeg, properties: [.compressionFactor: quality]) ?? Data()
    }

    /// La tarjeta a `scale` píxeles por punto (2 = pantalla Retina).
    static func bitmap(scale: CGFloat) -> NSBitmapImageRep? {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale),
                                         pixelsHigh: Int(size.height * scale), bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0),
              let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        image().draw(in: NSRect(origin: .zero, size: size))
        ctx.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    // MARK: - Dibujo (coordenadas con el origen arriba a la izquierda)

    private static func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: a)
    }

    private static let ink = rgb(0x1D1D1F), muted = rgb(0x6E6E73), faint = rgb(0x8A8F98)
    private static let rule = rgb(0xE3E5E9), accent = rgb(0x4A6CF0)

    private static func attrs(_ size: CGFloat, _ weight: NSFont.Weight, _ color: NSColor,
                              align: NSTextAlignment = .left) -> [NSAttributedString.Key: Any] {
        let p = NSMutableParagraphStyle()
        p.alignment = align
        p.lineBreakMode = .byWordWrapping
        return [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color, .paragraphStyle: p]
    }

    /// Texto de una línea centrado en vertical dentro de `box`.
    private static func oneLine(_ s: String, _ a: [NSAttributedString.Key: Any], in box: NSRect) {
        let t = NSAttributedString(string: s, attributes: a)
        let h = t.boundingRect(with: NSSize(width: box.width, height: 1000), options: [.usesLineFragmentOrigin, .usesFontLeading]).height
        t.draw(with: NSRect(x: box.minX, y: box.midY - h / 2, width: box.width, height: h + 2),
               options: [.usesLineFragmentOrigin, .usesFontLeading])
    }

    /// Texto de varias líneas desde la esquina de arriba de `box`; devuelve la altura que ocupa.
    @discardableResult
    private static func block(_ s: String, _ a: [NSAttributedString.Key: Any], at p: NSPoint, width: CGFloat) -> CGFloat {
        let t = NSAttributedString(string: s, attributes: a)
        let h = ceil(t.boundingRect(with: NSSize(width: width, height: 10_000),
                                    options: [.usesLineFragmentOrigin, .usesFontLeading]).height)
        t.draw(with: NSRect(x: p.x, y: p.y, width: width, height: h), options: [.usesLineFragmentOrigin, .usesFontLeading])
        return h
    }

    static func draw(in r: NSRect) {
        let W = r.width, H = r.height
        rgb(0xF3F4F6).setFill()
        r.fill()

        // Cabecera neutra con el progreso del repaso.
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: W, height: 64).fill()
        rule.setFill()
        NSRect(x: 0, y: 64, width: W, height: 1).fill()
        let icon = NSRect(x: 40, y: 16, width: 32, height: 32)
        accent.setFill()
        NSBezierPath(roundedRect: icon, xRadius: 8, yRadius: 8).fill()
        let cfg = NSImage.SymbolConfiguration(pointSize: 17, weight: .semibold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
        if let sym = NSImage(systemSymbolName: "atom", accessibilityDescription: nil)?.withSymbolConfiguration(cfg) {
            let s = sym.size
            sym.draw(in: NSRect(x: icon.midX - s.width / 2, y: icon.midY - s.height / 2, width: s.width, height: s.height),
                     from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        Self.oneLine(header, attrs(17, .semibold, ink), in: NSRect(x: 86, y: 0, width: 400, height: 64))
        Self.oneLine("Pregunta 4 de 10", attrs(15, .regular, muted, align: .right), in: NSRect(x: W - 340, y: 0, width: 300, height: 64))
        rgb(0xE6E8EC).setFill()
        NSRect(x: 0, y: 65, width: W, height: 4).fill()
        accent.setFill()
        NSRect(x: 0, y: 65, width: W * 0.4, height: 4).fill()

        // Tarjeta con la pregunta.
        let cardW: CGFloat = 880, pad: CGFloat = 56, inner = cardW - pad * 2
        let qAttrs = attrs(32, .semibold, ink)
        let qH = ceil(NSAttributedString(string: question, attributes: qAttrs)
            .boundingRect(with: NSSize(width: inner, height: 1000), options: [.usesLineFragmentOrigin, .usesFontLeading]).height)
        let optH: CGFloat = 58, optGap: CGFloat = 12
        let cardH = 44 + 18 + 14 + qH + 30 + (optH * 4 + optGap * 3) + 30 + 44 + 40
        let card = NSRect(x: (W - cardW) / 2, y: 69 + (H - 69 - cardH) / 2, width: cardW, height: cardH)
        let cardPath = NSBezierPath(roundedRect: card, xRadius: 20, yRadius: 20)
        NSGraphicsContext.saveGraphicsState()
        let sh = NSShadow()
        sh.shadowColor = NSColor(white: 0, alpha: 0.07)
        sh.shadowBlurRadius = 24
        sh.shadowOffset = NSSize(width: 0, height: -6)
        sh.set()
        NSColor.white.setFill()
        cardPath.fill()
        NSGraphicsContext.restoreGraphicsState()
        rgb(0xE4E6EA).setStroke()
        cardPath.lineWidth = 1
        cardPath.stroke()

        var y = card.minY + 44
        let x = card.minX + pad
        block("Pregunta 4 · Opción única", attrs(14, .medium, faint), at: NSPoint(x: x, y: y), width: inner)
        y += 18 + 14
        block(question, qAttrs, at: NSPoint(x: x, y: y), width: inner)
        y += qH + 30
        for o in options {
            let box = NSRect(x: x, y: y, width: inner, height: optH)
            let p = NSBezierPath(roundedRect: box.insetBy(dx: 0.75, dy: 0.75), xRadius: 12, yRadius: 12)
            NSColor.white.setFill()
            p.fill()
            rgb(0xDADDE3).setStroke()
            p.lineWidth = 1.5
            p.stroke()
            let dot = NSBezierPath(ovalIn: NSRect(x: box.minX + 20, y: box.midY - 11, width: 22, height: 22).insetBy(dx: 0.75, dy: 0.75))
            rgb(0xB3B9C3).setStroke()
            dot.lineWidth = 1.5
            dot.stroke()
            Self.oneLine(o, attrs(20, .regular, ink), in: NSRect(x: box.minX + 58, y: box.minY, width: box.width - 80, height: optH))
            y += optH + optGap
        }
        y += 30 - optGap
        let button = NSRect(x: card.maxX - pad - 150, y: y, width: 150, height: 44)
        accent.setFill()
        NSBezierPath(roundedRect: button, xRadius: 10, yRadius: 10).fill()
        Self.oneLine("Comprobar", attrs(16, .semibold, .white, align: .center), in: button)
        Self.oneLine("Elige una respuesta", attrs(14, .regular, faint), in: NSRect(x: x, y: y, width: 300, height: 44))
    }
}

// MARK: - Fotos del README

@MainActor
enum DemoCommands {
    static let all: [String: CLI.Handler] = [
        "render-demo": { a in renderDemo(a) },
    ]

    /// `--render-demo <salida.png> ["respuesta"] [deep]`: la pregunta de ejemplo con la cápsula de verdad encima, como
    /// una pantalla de 1280×800 puntos a 2x (2560×1600 píxeles). Sin respuesta, la de muestra (`deep`: la de tres líneas);
    /// con "" (vacía), solo la pregunta, al mismo tamaño (sirve de fotograma). «\n» en el texto = salto de línea.
    static func renderDemo(_ a: [String]) -> Int32 {
        guard let out = a.first else {
            print("uso: --render-demo <salida.png> [\"respuesta\" | \"\"] [deep]")
            return 2
        }
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let rest = Array(a.dropFirst())
        let deep = rest.contains("deep")
        let given = rest.first { $0 != "deep" }
        let text = (given ?? (deep ? DemoQuestion.deepAnswer : DemoQuestion.answer)).replacingOccurrences(of: "\\n", with: "\n")
        guard let rep = Overlay.render(text, over: DemoQuestion.image(), scale: 2),
              let png = rep.representation(using: .png, properties: [:]) else {
            print("no se pudo pintar")
            return 1
        }
        do { try png.write(to: URL(fileURLWithPath: out)) } catch { print("\(error)"); return 1 }
        print("→ \(out) \(rep.pixelsWide)x\(rep.pixelsHigh) px" + (text.isEmpty ? " (sin cápsula)" : ""))
        return 0
    }
}
