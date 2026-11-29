import AppKit
import ImageIO
import ScreenCaptureKit

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}

struct CaptureFailure: Error, CustomStringConvertible {
    let reason: String
    var description: String { reason }
}

@MainActor
enum Capture {
    struct Shot {
        let jpeg: Data
        let size: CGSize
        let screen: NSScreen
        let ms: Int
    }

    static func hasPermission() -> Bool { CGPreflightScreenCaptureAccess() }
    static func requestPermission() { _ = CGRequestScreenCaptureAccess() }
    static func openPermissionSettings() {
        if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(u)
        }
    }

    static func mouseScreen() -> NSScreen {
        let p = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(p, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    /// Coordenadas CG (origen arriba a la izquierda) → Cocoa (origen abajo a la izquierda).
    static func cocoa(_ r: CGRect) -> CGRect {
        let h = NSScreen.screens.first?.frame.height ?? r.maxY
        return CGRect(x: r.minX, y: h - r.maxY, width: r.width, height: r.height)
    }

    static func screen(for cgRect: CGRect) -> NSScreen {
        let c = cocoa(cgRect)
        let mid = NSPoint(x: c.midX, y: c.midY)
        return NSScreen.screens.first { $0.frame.contains(mid) } ?? mouseScreen()
    }

    /// Ventana activa (o pantalla del ratón), sin las ventanas de Vistazo, en memoria.
    static func grab(target: String, maxEdge: Int) async throws -> Shot {
        let t0 = Date()
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let me = ProcessInfo.processInfo.processIdentifier
        let filter: SCContentFilter
        let pts: CGSize
        let screen: NSScreen
        if target == "window", let w = frontWindow(content, me: me) {
            filter = SCContentFilter(desktopIndependentWindow: w)
            pts = w.frame.size
            screen = Capture.screen(for: w.frame)
        } else {
            screen = mouseScreen()
            let id = screen.displayID
            guard let d = content.displays.first(where: { $0.displayID == id }) ?? content.displays.first else {
                throw CaptureFailure(reason: "no encuentro la pantalla")
            }
            let mine = content.applications.filter { $0.processID == me }
            filter = SCContentFilter(display: d, excludingApplications: mine, exceptingWindows: [])
            pts = CGSize(width: d.width, height: d.height)
        }
        let scale = screen.backingScaleFactor
        let pw = pts.width * scale, ph = pts.height * scale
        let k = min(1.0, CGFloat(maxEdge) / max(pw, ph, 1))
        let cfg = SCStreamConfiguration()
        cfg.width = max(2, Int((pw * k).rounded()))
        cfg.height = max(2, Int((ph * k).rounded()))
        cfg.showsCursor = false
        cfg.ignoreShadowsSingleWindow = true
        let img = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
        guard let data = jpeg(img, maxEdge: maxEdge) else { throw CaptureFailure(reason: "no pude comprimir la captura") }
        return Shot(jpeg: data, size: CGSize(width: img.width, height: img.height), screen: screen,
                    ms: Int(Date().timeIntervalSince(t0) * 1000))
    }

    /// Zona elegida con el ratón (selector del sistema). Devuelve nil si se cancela con Esc.
    private static var zoneProc: Process?

    /// Cierra el selector de zona si está abierto (al ocultar o al lanzar otra pregunta).
    static func cancelZone() {
        if let p = zoneProc, p.isRunning { p.terminate() }
        zoneProc = nil
    }

    static func zone(maxEdge: Int) async throws -> Shot? {
        let t0 = Date()
        let url = Paths.cache.appendingPathComponent("z-\(UUID().uuidString).png")
        let screen = mouseScreen()
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-i", "-x", "-o", url.path]
        zoneProc = p
        let status: Int32 = await withCheckedContinuation { cont in
            p.terminationHandler = { cont.resume(returning: $0.terminationStatus) }
            do { try p.run() } catch { cont.resume(returning: -1) }
        }
        if zoneProc === p { zoneProc = nil }
        defer { try? FileManager.default.removeItem(at: url) }
        guard FileManager.default.fileExists(atPath: url.path) else {
            Log.w("zona cancelada (screencapture=\(status))")
            return nil
        }
        let s = try load(file: url, maxEdge: maxEdge, screen: screen)
        return Shot(jpeg: s.jpeg, size: s.size, screen: s.screen, ms: Int(Date().timeIntervalSince(t0) * 1000))
    }

    static func load(file: URL, maxEdge: Int, screen: NSScreen? = nil) throws -> Shot {
        guard let src = CGImageSourceCreateWithURL(file as CFURL, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            throw CaptureFailure(reason: "no pude leer \(file.lastPathComponent)")
        }
        guard let data = jpeg(img, maxEdge: maxEdge) else { throw CaptureFailure(reason: "no pude comprimir la imagen") }
        let k = min(1.0, Double(maxEdge) / Double(max(img.width, img.height, 1)))
        return Shot(jpeg: data, size: CGSize(width: Double(img.width) * k, height: Double(img.height) * k),
                    screen: screen ?? mouseScreen(), ms: 0)
    }

    nonisolated static func jpeg(_ cg: CGImage, maxEdge: Int) -> Data? {
        var img = cg
        let k = min(1.0, Double(maxEdge) / Double(max(cg.width, cg.height, 1)))
        if k < 1.0 {
            let w = max(1, Int(Double(cg.width) * k)), h = max(1, Int(Double(cg.height) * k))
            guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
            ctx.interpolationQuality = .high
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            guard let r = ctx.makeImage() else { return nil }
            img = r
        }
        let rep = NSBitmapImageRep(cgImage: img)
        return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.82])
    }

    /// Ventana de la app activa que está más al frente (orden real de CGWindowList).
    private static func frontWindow(_ content: SCShareableContent, me: pid_t) -> SCWindow? {
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != me else { return nil }
        let pid = app.processIdentifier
        guard let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return nil }
        for w in info {
            guard (w[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid,
                  (w[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let num = (w[kCGWindowNumber as String] as? NSNumber)?.uint32Value else { continue }
            if let b = w[kCGWindowBounds as String] as? [String: Any],
               let bw = (b["Width"] as? NSNumber)?.doubleValue, let bh = (b["Height"] as? NSNumber)?.doubleValue,
               bw < 120 || bh < 80 { continue }
            if let sw = content.windows.first(where: { $0.windowID == num }) { return sw }
        }
        return nil
    }
}
