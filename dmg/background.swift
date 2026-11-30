// Dessine le fond de la fenêtre du DMG (600 × 380 pt) : flèche pixel orange de l'app vers Applications.
// Usage : swift dmg/background.swift dmg   → dmg/bg.png et dmg/bg@2x.png
import AppKit

let W: CGFloat = 600, H: CGFloat = 380
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."
let orange = NSColor(srgbRed: 0.851, green: 0.467, blue: 0.341, alpha: 1)

func render(scale: CGFloat) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W * scale), pixelsHigh: Int(H * scale),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: W, height: H)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.imageInterpolation = .none

    // Fond clair et chaud : les noms d'icônes du Finder restent lisibles.
    NSColor(srgbRed: 0.973, green: 0.957, blue: 0.941, alpha: 1).setFill()
    NSRect(x: 0, y: 0, width: W, height: H).fill()

    // Quelques pixels épars, comme le ciel du site, en très léger (pas sur la flèche ni le texte).
    var seed: UInt64 = 7
    func rnd() -> CGFloat { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return CGFloat(seed >> 33) / CGFloat(1 << 31) }
    let calm = [NSRect(x: 220, y: 120, width: 160, height: 150), NSRect(x: 130, y: 30, width: 340, height: 70)]
    for _ in 0..<40 {
        let x = (rnd() * W / 4).rounded() * 4, y = (rnd() * H / 4).rounded() * 4
        let a = 0.08 + rnd() * 0.10
        if calm.contains(where: { $0.contains(NSPoint(x: x, y: y)) }) { continue }
        orange.withAlphaComponent(a).setFill()
        NSRect(x: x, y: y, width: 4, height: 4).fill()
    }

    // Flèche pleine en gros pixels (6 pt), entre les deux icônes (centre Finder y = 190).
    let p: CGFloat = 6, cy: CGFloat = H - 190
    orange.setFill()
    let x0: CGFloat = 258
    NSRect(x: x0, y: cy - p, width: 9 * p, height: 2 * p).fill()        // tige, 2 pixels d'épaisseur
    for c in 0..<5 {                                                      // pointe en triangle plein
        let half = CGFloat(5 - c)
        NSRect(x: x0 + 9 * p + CGFloat(c) * p, y: cy - half * p, width: p, height: 2 * half * p).fill()
    }

    // Consigne, en français et en anglais.
    let para = NSMutableParagraphStyle(); para.alignment = .center
    let main: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 15, weight: .semibold),
                                               .foregroundColor: NSColor(white: 0.16, alpha: 1), .paragraphStyle: para]
    let sub: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12, weight: .regular),
                                              .foregroundColor: NSColor(white: 0.45, alpha: 1), .paragraphStyle: para]
    NSAttributedString(string: "Drag Clawdping into Applications", attributes: main)
        .draw(in: NSRect(x: 0, y: 64, width: W, height: 22))
    NSAttributedString(string: "Glisse Clawdping dans Applications", attributes: sub)
        .draw(in: NSRect(x: 0, y: 44, width: W, height: 18))

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

try! render(scale: 1).write(to: URL(fileURLWithPath: "\(out)/bg.png"))
try! render(scale: 2).write(to: URL(fileURLWithPath: "\(out)/bg@2x.png"))
