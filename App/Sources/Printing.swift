import AppKit
import PDFKit
import PdfDysCore

enum Printing {
    static func info() -> NSPrintInfo {
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        info.paperSize = NSSize(width: 595.28, height: 841.89)
        info.orientation = .portrait
        info.topMargin = 0
        info.bottomMargin = 0
        info.leftMargin = 0
        info.rightMargin = 0
        info.isHorizontallyCentered = true
        info.isVerticallyCentered = true
        return info
    }

    /// Part du PDF rendu : le papier est donc identique au fichier.
    static func operation(pdf data: Data, title: String, info: NSPrintInfo = info()) -> NSPrintOperation? {
        guard let document = PDFDocument(data: data) else { return nil }
        // Taille réelle : en géométrie, 5 cm doivent mesurer 5 cm sur le papier.
        // On ne réduit que si une page dépasse le A4.
        let fitsA4 = (0..<document.pageCount).compactMap(document.page(at:)).allSatisfy {
            let size = $0.displaySize
            return min(size.width, size.height) <= 598 && max(size.width, size.height) <= 845
        }
        let operation = document.printOperation(for: info, scalingMode: fitsA4 ? .pageScaleNone : .pageScaleDownToFit,
                                                autoRotate: true)
        operation?.jobTitle = title
        return operation
    }
}
