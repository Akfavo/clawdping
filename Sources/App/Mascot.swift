import AppKit

/// La petite mascotte de Claude Code, dessinée en pixel-art (même grille que le
/// logo affiché au lancement de `claude` dans le terminal).
enum Mascot {
    static let orange = NSColor(srgbRed: 0xD9 / 255, green: 0x77 / 255, blue: 0x57 / 255, alpha: 1)

    // 18 colonnes × 5 rangées, pixels 1:2 comme les demi-blocs du terminal.
    private static let body: [[Int]] = [
        Array(3...14),                       // tête
        [3, 4] + Array(6...11) + [13, 14],   // yeux en 5 et 12
        Array(1...16),                       // bras
        Array(3...14),                       // ventre
    ]
    private static let legsA = [4, 6, 11, 13]
    private static let legsB = [3, 5, 12, 14]

    static let px: CGFloat = 1.5   // largeur d'un pixel (pt)
    static let py: CGFloat = 3.0   // hauteur d'un pixel (pt)

    enum Badge: Equatable { case none, count(Int, NSColor), alert }

    /// - frame: 0/1 pour l'animation de marche ; dim: mascotte atténuée (repos).
    static func image(frame: Int = 0, badge: Badge = .none, dim: Bool = false) -> NSImage {
        let mascotW = 18 * px, mascotH = 5 * py
        let size = NSSize(width: mascotW + 5, height: 18)
        let img = NSImage(size: size, flipped: true) { _ in
            let oy = (size.height - mascotH) / 2 + 0.5
            (dim ? orange.withAlphaComponent(0.55) : orange).setFill()
            for (row, cols) in body.enumerated() {
                for c in cols {
                    NSRect(x: CGFloat(c) * px, y: oy + CGFloat(row) * py, width: px, height: py).fill()
                }
            }
            for c in (frame == 0 ? legsA : legsB) {
                NSRect(x: CGFloat(c) * px, y: oy + 4 * py, width: px, height: py).fill()
            }
            drawBadge(badge, in: size)
            return true
        }
        return rasterize(img)
    }

    /// Convertit en bitmap une fois pour toutes : sinon NSImage redessine à chaque affichage.
    private static func rasterize(_ img: NSImage) -> NSImage {
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(img.size.width * scale),
                                         pixelsHigh: Int(img.size.height * scale), bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return img }
        rep.size = img.size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        img.draw(in: NSRect(origin: .zero, size: img.size))
        NSGraphicsContext.restoreGraphicsState()
        let out = NSImage(size: img.size)
        out.addRepresentation(rep)
        return out
    }

    private static func drawBadge(_ badge: Badge, in size: NSSize) {
        let text: String, color: NSColor
        switch badge {
        case .none: return
        case .alert: text = "!"; color = .systemRed
        case let .count(n, c): text = n > 9 ? "9+" : "\(n)"; color = c
        }
        let font = NSFont.systemFont(ofSize: 8.5, weight: .heavy)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white]
        let tw = (text as NSString).size(withAttributes: attrs).width
        let d: CGFloat = 10.5
        let w = max(d, tw + 5)
        let r = NSRect(x: size.width - w, y: 0, width: w, height: d)
        // liseré pour détacher la pastille de la mascotte
        NSGraphicsContext.current?.compositingOperation = .clear
        NSBezierPath(roundedRect: r.insetBy(dx: -1, dy: -1), xRadius: (d + 2) / 2, yRadius: (d + 2) / 2).fill()
        NSGraphicsContext.current?.compositingOperation = .sourceOver
        color.setFill()
        NSBezierPath(roundedRect: r, xRadius: d / 2, yRadius: d / 2).fill()
        let ts = (text as NSString).size(withAttributes: attrs)
        (text as NSString).draw(at: NSPoint(x: r.midX - ts.width / 2, y: r.midY - ts.height / 2), withAttributes: attrs)
    }
}
