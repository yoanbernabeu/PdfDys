// Dessine l'icône de l'app : une feuille, une ligne à compléter, du texte bleu et le curseur.
//   swift scripts/icon.swift
import AppKit

let folder = "App/Resources/Assets.xcassets/AppIcon.appiconset/"

func icon(_ side: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let c = NSGraphicsContext.current!.cgContext
    c.scaleBy(x: CGFloat(side) / 1024, y: CGFloat(side) / 1024)
    let blue = CGColor(srgbRed: 0.13, green: 0.25, blue: 0.75, alpha: 1), gray = CGColor(srgbRed: 0.70, green: 0.73, blue: 0.80, alpha: 1)
    func box(_ r: CGRect, _ radius: CGFloat, _ color: CGColor) {
        c.setFillColor(color); c.addPath(CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)); c.fillPath()
    }
    box(CGRect(x: 100, y: 100, width: 824, height: 824), 185, blue)
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -10), blur: 30, color: CGColor(gray: 0, alpha: 0.3))
    box(CGRect(x: 262, y: 196, width: 500, height: 632), 36, .white)
    c.restoreGState()
    box(CGRect(x: 326, y: 706, width: 300, height: 34), 17, gray)
    box(CGRect(x: 326, y: 630, width: 372, height: 34), 17, gray)
    for x in stride(from: CGFloat(326), to: 700, by: 38) { box(CGRect(x: x, y: 400, width: 18, height: 18), 9, gray) } // la ligne à compléter
    box(CGRect(x: 326, y: 446, width: 190, height: 52), 26, blue) // ce que l'élève écrit
    box(CGRect(x: 548, y: 402, width: 26, height: 150), 13, blue) // le curseur
    box(CGRect(x: 326, y: 288, width: 250, height: 34), 17, gray)
    return rep.representation(using: .png, properties: [:])!
}

var images: [[String: String]] = []
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icone-\(points)@\(scale)x.png"
        try! icon(points * scale).write(to: URL(fileURLWithPath: folder + name))
        images.append(["idiom": "mac", "size": "\(points)x\(points)", "scale": "\(scale)x", "filename": name])
    }
}
let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
try! JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys]).write(to: URL(fileURLWithPath: folder + "Contents.json"))
try! icon(256).write(to: URL(fileURLWithPath: "docs/icone.png"))
