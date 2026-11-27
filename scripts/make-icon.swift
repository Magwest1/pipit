import AppKit
let root = CommandLine.arguments[1]
let fm = FileManager.default
try fm.createDirectory(atPath: root, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let image = NSImage(size: NSSize(width: pixels, height: pixels))
        image.lockFocus()
        let bounds = NSRect(x: 0, y: 0, width: pixels, height: pixels)
        NSColor(srgbRed: 0.16, green: 0.38, blue: 0.36, alpha: 1).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: Double(pixels) * 0.06, dy: Double(pixels) * 0.06),
                     xRadius: Double(pixels) * 0.22, yRadius: Double(pixels) * 0.22).fill()
        if let symbol = NSImage(systemSymbolName: "bird.fill", accessibilityDescription: nil) {
            let configured = symbol.withSymbolConfiguration(.init(paletteColors: [.white])) ?? symbol
            configured.draw(in: bounds.insetBy(dx: Double(pixels) * 0.19, dy: Double(pixels) * 0.19))
        }
        image.unlockFocus()
        let bitmap = NSBitmapImageRep(data: image.tiffRepresentation!)!
        let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: root).appendingPathComponent(name))
    }
}
