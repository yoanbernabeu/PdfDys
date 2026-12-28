import CoreImage
import Vision
import simd

/// Réunit les images d'une rafale en une seule, deux fois plus grande et bien moins bruitée.
/// Les pixels viennent tous de vraies images : rien n'est inventé.
public enum FrameMerger {
    /// - Parameter frames: la plus nette en premier.
    /// - Returns: l'image réunie, et combien d'images y ont servi. `nil` si aucune ne se superpose à la première.
    public static func merge(_ frames: [CGImage]) -> (image: CGImage, count: Int)? {
        guard let first = frames.first, frames.count > 1 else { return nil }
        // On recale sur la feuille seule : derrière, le décor ne bouge pas comme elle.
        let full = CGRect(x: 0, y: 0, width: first.width, height: first.height)
        var area = full
        let request = VNDetectDocumentSegmentationRequest()
        try? VNImageRequestHandler(cgImage: first).perform([request])
        if let quad = request.results?.first, quad.confidence > 0.7 {
            let box = VNImageRectForNormalizedRect(quad.boundingBox, first.width, first.height).integral.intersection(full)
            if box.width > 200, box.height > 200 { area = box }
        }
        let crop = CGRect(x: area.minX, y: full.height - area.maxY, width: area.width, height: area.height) // origine en haut
        guard let target = first.cropping(to: crop) else { return nil }

        let output = CGRect(x: 0, y: 0, width: full.width * 2, height: full.height * 2)
        let base = enlarged(first).cropped(to: output)
        var layers = [base]
        for frame in frames.dropFirst() where frame.width == first.width && frame.height == first.height {
            guard let part = frame.cropping(to: crop) else { continue }
            let registration = VNHomographicImageRegistrationRequest(targetedCGImage: part)
            try? VNImageRequestHandler(cgImage: target).perform([registration])
            guard let matrix = registration.results?.first?.warpTransform else { continue }
            func move(_ p: CGPoint) -> CGPoint {
                let v = matrix * SIMD3<Float>(Float(p.x - area.minX), Float(p.y - area.minY), 1)
                return CGPoint(x: CGFloat(v.x / v.z) + area.minX, y: CGFloat(v.y / v.z) + area.minY)
            }
            // Un recalage qui déplace beaucoup la feuille est une erreur, ou un geste trop ample.
            let corners = [CGPoint(x: area.minX, y: area.minY), CGPoint(x: area.maxX, y: area.minY), CGPoint(x: area.minX, y: area.maxY), CGPoint(x: area.maxX, y: area.maxY)]
            guard corners.allSatisfy({ let q = move($0); return hypot(q.x - $0.x, q.y - $0.y) < full.height * 0.06 }) else { continue }
            func corner(_ x: CGFloat, _ y: CGFloat) -> CIVector { let q = move(CGPoint(x: x, y: y)); return CIVector(x: q.x * 2, y: q.y * 2) }
            let warped = enlarged(frame).cropped(to: output).applyingFilter("CIPerspectiveTransform", parameters: [
                "inputBottomLeft": corner(0, 0), "inputBottomRight": corner(full.width, 0),
                "inputTopLeft": corner(0, full.height), "inputTopRight": corner(full.width, full.height)])
                .composited(over: base).cropped(to: output)
            layers.append(blended(warped, over: base))
        }
        guard layers.count > 1 else { return nil }
        let share = 1 / CGFloat(layers.count)
        let sum = layers.map { $0.applyingFilter("CIColorMatrix", parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: share)]) }
            .reduce(nil as CIImage?) { total, layer in total.map { layer.applyingFilter("CIAdditionCompositing", parameters: ["inputBackgroundImage": $0]) } ?? layer }
        let context = CIContext(options: [.workingFormat: CIFormat.RGBAh])
        guard let sum, let image = context.createCGImage(sum, from: output) else { return nil }
        return (image, layers.count)
    }

    private static func enlarged(_ image: CGImage) -> CIImage {
        CIImage(cgImage: image).clampedToExtent().applyingFilter("CILanczosScaleTransform", parameters: ["inputScale": 2, "inputAspectRatio": 1])
    }

    /// Là où l'image diffère franchement (doigt, pli, recalage raté), on garde la première : pas de lettres en double.
    private static func blended(_ image: CIImage, over base: CIImage) -> CIImage {
        // On compare des versions lissées, sinon le bruit passerait pour une différence.
        func smooth(_ i: CIImage) -> CIImage { i.clampedToExtent().applyingGaussianBlur(sigma: 6).cropped(to: base.extent) }
        let difference = smooth(image).applyingFilter("CIDifferenceBlendMode", parameters: ["inputBackgroundImage": smooth(base)])
            .applyingFilter("CIMaximumComponent")
        let k: CGFloat = -14
        let mask = difference.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: k, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: k, z: 0, w: 0), "inputBVector": CIVector(x: 0, y: 0, z: k, w: 0),
            "inputBiasVector": CIVector(x: 2, y: 2, z: 2, w: 0)]).applyingFilter("CIColorClamp")
        return image.applyingFilter("CIBlendWithMask", parameters: ["inputBackgroundImage": base, "inputMaskImage": mask]).cropped(to: base.extent)
    }
}
