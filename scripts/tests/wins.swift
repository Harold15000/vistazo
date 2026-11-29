import CoreGraphics
import Foundation

// Lista las ventanas en pantalla de un proceso (nombre del dueño y tamaño; el título puede salir vacío sin permiso).
let owner = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Vistazo"
let list = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
for w in list where (w[kCGWindowOwnerName as String] as? String) == owner {
    let b = w[kCGWindowBounds as String] as? [String: Any] ?? [:]
    let title = w[kCGWindowName as String] as? String ?? ""
    let layer = w[kCGWindowLayer as String] as? Int ?? -1
    print("ventana «\(title)» capa=\(layer) \(b["Width"] ?? "?")x\(b["Height"] ?? "?") en (\(b["X"] ?? "?"),\(b["Y"] ?? "?"))")
}
