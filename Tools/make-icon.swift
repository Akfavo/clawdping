// Génère Resources/AppIcon.icns (mascotte Claude Code sur un carré arrondi macOS).
// Usage : swift Tools/make-icon.swift
import AppKit

let S: CGFloat = 1024
let orange = NSColor(srgbRed: 0xD9/255, green: 0x77/255, blue: 0x57/255, alpha: 1)

func render(frame legsB: Bool = false) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(S), pixelsHigh: Int(S), bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx
    let cg = ctx.cgContext
    // Fond : carré arrondi macOS (grille Apple : 824 px dans 1024, rayon ~185)
    let box = NSRect(x: 100, y: 100, width: 824, height: 824)
    let path = NSBezierPath(roundedRect: box, xRadius: 185, yRadius: 185)
    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: NSColor.black.withAlphaComponent(0.35).cgColor)
    NSColor(srgbRed: 0.16, green: 0.13, blue: 0.12, alpha: 1).setFill()
    path.fill()
    cg.restoreGState()
    path.addClip()
    NSGradient(colors: [NSColor(srgbRed: 0.24, green: 0.19, blue: 0.17, alpha: 1),
                        NSColor(srgbRed: 0.11, green: 0.09, blue: 0.08, alpha: 1)])!.draw(in: box, angle: -90)
    // Lueur orange derrière la mascotte
    NSGradient(colors: [orange.withAlphaComponent(0.28), orange.withAlphaComponent(0)])!
        .draw(fromCenter: NSPoint(x: 512, y: 500), radius: 0, toCenter: NSPoint(x: 512, y: 500), radius: 400, options: [])
    // Mascotte : 18 × 5 pixels, ratio 1:2
    let body: [[Int]] = [Array(3...14), [3, 4] + Array(6...11) + [13, 14], Array(1...16), Array(3...14)]
    let legs = legsB ? [3, 5, 12, 14] : [4, 6, 11, 13]
    let pw: CGFloat = 34, ph: CGFloat = 68
    let ox = (S - 18 * pw) / 2, top = (S + 5 * ph) / 2   // y vers le haut
    orange.setFill()
    func cell(_ c: Int, _ r: Int) { NSRect(x: ox + CGFloat(c) * pw, y: top - CGFloat(r + 1) * ph, width: pw + 0.5, height: ph + 0.5).fill() }
    for (r, cols) in body.enumerated() { for c in cols { cell(c, r) } }
    for c in legs { cell(c, 4) }
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
let set = root.appendingPathComponent("build.noindex/AppIcon.iconset")
try? FileManager.default.removeItem(at: set)
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
let master = render()
let png = root.appendingPathComponent("build.noindex/icon-1024.png")
try master.representation(using: .png, properties: [:])!.write(to: png)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = base * scale
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/sips")
        p.arguments = ["-z", "\(px)", "\(px)", png.path, "--out", set.appendingPathComponent(name).path]
        p.standardOutput = FileHandle.nullDevice
        try p.run(); p.waitUntilExit()
    }
}
let ic = Process()
ic.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
ic.arguments = ["-c", "icns", set.path, "-o", root.appendingPathComponent("Resources/AppIcon.icns").path]
try ic.run(); ic.waitUntilExit()
print(ic.terminationStatus == 0 ? "OK → Resources/AppIcon.icns" : "iconutil a échoué")
