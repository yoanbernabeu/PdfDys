import CoreImage
import CoreImage.CIFilterBuiltins
import PDFKit
import Vision

/// Nettoie un scan ou une photo de feuille : recadre, redresse, blanchit le papier. Tout se fait sur le Mac.
public enum PageCleaner {
    public static func clean(_ page: PDFPage) -> Data? {
        let size = page.displaySize
        guard let image = PageRendering.image(page: page, items: [], width: size.width / 72 * 300) else { return nil }
        return clean(image, size: size)
    }

    /// Rafale d'une même feuille, la plus nette en premier.
    public static func clean(burst frames: [CGImage]) -> Data? {
        if let merged = FrameMerger.merge(frames) { return clean(merged.image, enlargement: 2) }
        return frames.first.flatMap { clean($0) }
    }

    /// - Parameter size: taille de la page si la feuille remplit déjà l'image ; sinon, on vise l'A4.
    public static func clean(_ image: CGImage, size wanted: CGSize? = nil, enlargement: CGFloat = 1) -> Data? {
        var result = CIImage(cgImage: image)
        // Sur un scan, on ne recadre que si l'on voit autre chose que du papier autour de la feuille.
        let flat = flattened(image, result, isScan: wanted != nil)
        if let flat { result = flat.image }
        let context = CIContext()
        if let current = context.createCGImage(result, from: result.extent) {
            let angle = tilt(of: current)
            if abs(angle) > 0.002 {
                let extent = result.extent
                result = result.clampedToExtent()
                    .transformed(by: CGAffineTransform(translationX: extent.midX, y: extent.midY).rotated(by: angle)
                        .translatedBy(x: -extent.midX, y: -extent.midY))
                    .cropped(to: extent)
            }
        }
        result = sharpened(whitened(result, grain: enlargement > 1 ? 1 : 2.5), enlargement: enlargement)
        guard var final = context.createCGImage(result, from: result.extent) else { return nil }
        if let flat, let trimmed = withoutBorder(final, sides: flat.cuts) { final = trimmed }
        // Un scan garde ses vraies dimensions, même s'il ne montre qu'un morceau de page.
        let size: CGSize = if let wanted {
            flat == nil ? wanted : scanSize(final, pointsPerPixel: wanted.width / CGFloat(image.width))
        } else { sheetSize(final) }
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: size)
        guard let consumer = CGDataConsumer(data: data), let c = CGContext(consumer: consumer, mediaBox: &box, nil) else { return nil }
        c.beginPDFPage(nil)
        c.interpolationQuality = .high
        c.draw(compressed(final) ?? final, in: box)
        c.endPDFPage()
        c.closePDF()
        return data as Data
    }

    /// Une feuille aux proportions proches de l'A4 est une A4 : les centimètres redeviennent justes.
    private static func sheetSize(_ image: CGImage) -> CGSize {
        let w = CGFloat(image.width), h = CGFloat(image.height), long = max(w, h), short = min(w, h)
        let isA4 = abs(long / short / 1.4142 - 1) < 0.08
        let size = CGSize(width: isA4 ? 595.28 : short / long * 841.89, height: 841.89)
        return w > h ? CGSize(width: size.height, height: size.width) : size
    }

    private static func scanSize(_ image: CGImage, pointsPerPixel k: CGFloat) -> CGSize {
        let size = CGSize(width: CGFloat(image.width) * k, height: CGFloat(image.height) * k)
        for a4 in [CGSize(width: 595.28, height: 841.89), CGSize(width: 841.89, height: 595.28)]
        where abs(size.width / a4.width - 1) < 0.04 && abs(size.height / a4.height - 1) < 0.04 { return a4 }
        return size
    }

    /// Netteté d'une image, pour comparer celles d'une même rafale.
    public static func sharpness(of image: CGImage) -> Double {
        // Le centre suffit, à la résolution d'origine.
        let w = min(image.width, 900), h = min(image.height, 900)
        guard let crop = image.cropping(to: CGRect(x: (image.width - w) / 2, y: (image.height - h) / 2, width: w, height: h)) else { return 0 }
        var pixels = [UInt8](repeating: 0, count: w * h)
        pixels.withUnsafeMutableBytes {
            CGContext(data: $0.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                      bitmapInfo: CGImageAlphaInfo.none.rawValue)?.draw(crop, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        var total = 0
        pixels.withUnsafeBufferPointer { p in
            for y in stride(from: 2, to: h - 2, by: 2) {
                for x in stride(from: 2, to: w - 2, by: 2) {
                    let i = y * w + x
                    let edge = 4 * Int(p[i]) - Int(p[i - 2]) - Int(p[i + 2]) - Int(p[i - 2 * w]) - Int(p[i + 2 * w])
                    total += edge * edge
                }
            }
        }
        return Double(total) / Double(w * h)
    }

    /// Photo prise de biais : retrouve les quatre coins de la feuille.
    private static func flattened(_ image: CGImage, _ input: CIImage, isScan: Bool) -> (image: CIImage, cuts: [Bool])? {
        let request = VNDetectDocumentSegmentationRequest()
        try? VNImageRequestHandler(cgImage: image).perform([request])
        guard let quad = request.results?.first, quad.confidence > 0.85 else { return nil }
        let box = quad.boundingBox
        // Une feuille qui remplit déjà l'image, ou une détection douteuse : on ne recadre pas.
        guard box.width * box.height > 0.15, box.width < 0.97 || box.height < 0.97 else { return nil }
        var c = [quad.topLeft, quad.topRight, quad.bottomRight, quad.bottomLeft]
        var cuts = [true, true, true, true]
        if isScan {
            guard let kept = corners(of: quad, in: image) else { return nil }
            (c, cuts) = kept
        }
        func p(_ q: CGPoint) -> CGPoint { CGPoint(x: q.x * input.extent.width, y: q.y * input.extent.height) }
        let filter = CIFilter.perspectiveCorrection()
        filter.inputImage = input
        filter.topLeft = p(c[0])
        filter.topRight = p(c[1])
        filter.bottomLeft = p(c[3])
        filter.bottomRight = p(c[2])
        guard let output = filter.outputImage else { return nil }
        return (output.transformed(by: CGAffineTransform(translationX: -output.extent.minX, y: -output.extent.minY)), cuts)
    }

    /// Sur un scan, la feuille dépasse souvent d'un côté : on ne coupe que les côtés où l'on voit la table, plus sombre que le papier.
    /// Coins dans l'ordre haut gauche, haut droite, bas droite, bas gauche ; côtés dans l'ordre gauche, droite, haut, bas ; `nil` s'il n'y a rien à couper.
    private static func corners(of quad: VNRectangleObservation, in image: CGImage) -> (corners: [CGPoint], cuts: [Bool])? {
        let w = 400, h = max(1, image.height * w / image.width)
        var pixels = [UInt8](repeating: 0, count: w * h)
        pixels.withUnsafeMutableBytes {
            CGContext(data: $0.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                      bitmapInfo: CGImageAlphaInfo.none.rawValue)?.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        func pixel(_ x: CGFloat, _ y: CGFloat) -> Int { // de 0 à 1, origine en bas
            Int(pixels[min(max(Int((1 - y) * CGFloat(h)), 0), h - 1) * w + min(max(Int(x * CGFloat(w)), 0), w - 1)])
        }
        var c = [quad.topLeft, quad.topRight, quad.bottomRight, quad.bottomLeft]
        let grid = stride(from: 0.05, through: 0.95, by: 0.03).map { CGFloat($0) }
        func mix(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint { CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t) }
        var inside = grid.flatMap { u in grid.map { v in let p = mix(mix(c[0], c[1], u), mix(c[3], c[2], u), v); return pixel(p.x, p.y) } }
        inside.sort()
        let limit = inside[inside.count * 6 / 10] * 85 / 100
        /// Part de table entre un côté de la feuille et le bord de l'image.
        func isTable(_ a: CGPoint, _ b: CGPoint, _ border: (CGPoint) -> CGPoint) -> Bool {
            let values = grid.flatMap { t -> [Int] in
                let p = mix(a, b, t), q = border(p)
                return [0.35, 0.5, 0.65, 0.8, 0.95].map { let m = mix(p, q, $0); return pixel(m.x, m.y) }
            }
            return values.filter { $0 < limit }.count > values.count * 6 / 10
        }
        let left: (CGPoint) -> CGPoint = { CGPoint(x: 0, y: $0.y) }, right: (CGPoint) -> CGPoint = { CGPoint(x: 1, y: $0.y) }
        let top: (CGPoint) -> CGPoint = { CGPoint(x: $0.x, y: 1) }, bottom: (CGPoint) -> CGPoint = { CGPoint(x: $0.x, y: 0) }
        let cuts = [isTable(c[0], c[3], left), isTable(c[1], c[2], right), isTable(c[0], c[1], top), isTable(c[3], c[2], bottom)]
        guard cuts.contains(true) else { return nil }
        if !cuts[0] { c[0].x = 0; c[3].x = 0 }
        if !cuts[1] { c[1].x = 1; c[2].x = 1 }
        if !cuts[2] { c[0].y = 1; c[1].y = 1 }
        if !cuts[3] { c[2].y = 0; c[3].y = 0 }
        return (c, cuts)
    }

    /// Efface les filets de table restés le long des bords coupés, sans toucher à ce qui est séparé du bord par du blanc.
    private static func withoutBorder(_ image: CGImage, sides: [Bool]) -> CGImage? {
        let w = image.width, h = image.height
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue), let raw = c.data else { return nil }
        c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let p = raw.assumingMemoryBound(to: UInt8.self), reach = max(w, h) / 40, gap = max(4, max(w, h) / 350)
        func sweep(_ start: Int, _ step: Int) {
            var last = -1
            for i in 0..<reach {
                let o = start + i * step
                if min(p[o], p[o + 1], p[o + 2]) < 225 { last = i } else if i - last > gap { break }
            }
            guard last >= 0 else { return }
            for i in 0...min(last + 2, reach) { let o = start + i * step; (p[o], p[o + 1], p[o + 2]) = (255, 255, 255) }
        }
        for y in 0..<h {
            if sides[0] { sweep(y * w * 4, 4) }
            if sides[1] { sweep((y * w + w - 1) * 4, -4) }
        }
        for x in 0..<w {
            if sides[2] { sweep(x * 4, w * 4) }
            if sides[3] { sweep(((h - 1) * w + x) * 4, -w * 4) }
        }
        return c.makeImage()
    }

    /// Le PDF garde l'image en JPEG : une page reste assez légère pour l'ENT.
    private static func compressed(_ image: CGImage) -> CGImage? {
        let data = NSMutableData()
        guard let out = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(out, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        guard CGImageDestinationFinalize(out), let provider = CGDataProvider(data: data) else { return nil }
        return CGImage(jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// Angle (radians) à appliquer pour remettre les lignes à l'horizontale.
    static func tilt(of image: CGImage) -> CGFloat {
        let w = 700, h = max(1, image.height * w / image.width)
        var pixels = [UInt8](repeating: 255, count: w * h)
        pixels.withUnsafeMutableBytes { raw in
            CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)?
                .draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        let paper = Int(pixels.sorted()[pixels.count * 7 / 10])
        var ink: [(x: Double, y: Double)] = []
        let margin = w / 20
        for y in margin..<max(margin + 1, h - margin) {
            for x in margin..<(w - margin) where Int(pixels[y * w + x]) < paper * 7 / 10 { ink.append((Double(x - w / 2), Double(y))) }
        }
        guard ink.count > 200 else { return 0 }
        func score(_ slope: Double) -> Double {
            var rows = [Double](repeating: 0, count: h + w)
            for p in ink { rows[min(max(Int((p.y - slope * p.x).rounded()) + w / 2, 0), h + w - 1)] += 1 }
            return zip(rows.dropFirst(), rows).reduce(0) { $0 + ($1.0 - $1.1) * ($1.0 - $1.1) }
        }
        var best = (slope: 0.0, score: score(0) * 1.03)
        for step in -28...28 where step != 0 {
            let slope = Double(step) * 0.0035 // jusqu'à 5,6°
            let value = score(slope)
            if value > best.score { best = (slope, value) }
        }
        return CGFloat(atan(best.slope)) // y vers le bas dans l'image, vers le haut dans Core Image
    }

    /// Divise par l'éclairage du papier : les ombres disparaissent, l'encre reste.
    private static func whitened(_ image: CIImage, grain: Double) -> CIImage {
        // Lissé d'abord : un grain clair n'est pas la couleur du papier.
        let light = image.clampedToExtent().applyingGaussianBlur(sigma: grain)
            .applyingFilter("CIMorphologyMaximum", parameters: ["inputRadius": 12])
            .applyingGaussianBlur(sigma: 24).cropped(to: image.extent)
        // Le papier devient blanc ; un texte pâle est foncé au lieu d'être effacé.
        return light.applyingFilter("CIDivideBlendMode", parameters: ["inputBackgroundImage": image])
            .applyingFilter("CIColorClamp")
            .applyingFilter("CIToneCurve", parameters: ["inputPoint0": CIVector(x: 0, y: 0), "inputPoint1": CIVector(x: 0.4, y: 0.2),
                                                        "inputPoint2": CIVector(x: 0.7, y: 0.52), "inputPoint3": CIVector(x: 0.9, y: 0.94),
                                                        "inputPoint4": CIVector(x: 1, y: 1)])
            .applyingFilter("CIColorClamp").cropped(to: image.extent)
    }

    /// Une petite photo est agrandie puis accentuée, pour que les lettres se détachent.
    private static func sharpened(_ image: CIImage, enlargement: CGFloat) -> CIImage {
        // Une rafale réunie est déjà agrandie, et assez peu bruitée pour être accentuée davantage.
        if enlargement > 1 {
            return image.clampedToExtent().applyingFilter("CIUnsharpMask", parameters: ["inputRadius": 1.5 * enlargement, "inputIntensity": 0.9]).cropped(to: image.extent)
        }
        let scale = min(3, max(1, 2600 / max(image.extent.width, image.extent.height)))
        guard scale > 1.05 else { return image.applyingFilter("CIUnsharpMask", parameters: ["inputRadius": 1.5, "inputIntensity": 0.4]).cropped(to: image.extent) }
        let large = image.clampedToExtent().applyingFilter("CILanczosScaleTransform", parameters: ["inputScale": scale, "inputAspectRatio": 1])
        let extent = CGRect(x: 0, y: 0, width: (image.extent.width * scale).rounded(.down), height: (image.extent.height * scale).rounded(.down))
        return large.applyingFilter("CIUnsharpMask", parameters: ["inputRadius": 1.3 * scale, "inputIntensity": 0.9]).cropped(to: extent)
    }
}
