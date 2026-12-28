import AVFoundation
import Observation
import PDFKit
import PdfDysCore
import SwiftUI
import Vision

/// Caméra du Mac, ou webcam branchée.
@MainActor @Observable
final class Camera {
    enum State { case waiting, ready, denied, missing }

    private(set) var state = State.waiting
    private(set) var devices: [AVCaptureDevice] = []
    private(set) var pages: [Data] = [] // un PDF d'une page par photo
    private(set) var isProcessing = false
    /// Feuille repérée dans l'image en direct.
    private(set) var sheet: SheetWatcher.Sheet?
    private(set) var frameSize = CGSize(width: 3, height: 4)
    var deviceID: String? { didSet { if oldValue != deviceID { connect() } } }
    @ObservationIgnored let session = AVCaptureSession()
    @ObservationIgnored private let output = AVCaptureVideoDataOutput()
    @ObservationIgnored private let watcher = SheetWatcher()
    @ObservationIgnored private let queue = DispatchQueue(label: "camera")

    /// La photo part seule quand la feuille ne bouge plus.
    var isAutomatic = UserDefaults.standard.object(forKey: "photoAutomatique") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(isAutomatic, forKey: "photoAutomatique")
            shutter.rearm()
        }
    }
    /// Rafale en cours : la feuille doit rester immobile.
    private(set) var isShooting = false
    private(set) var shutter = AutoShutter()

    var advice: String {
        if isShooting { return "Ne bouge plus…" }
        if isProcessing { return "C'est pris, tu peux baisser la feuille" }
        if shutter.isDone { return "Photo prise. Montre la page suivante, ou Terminer" }
        guard let sheet else { return "Montre toute la feuille, bien à plat" }
        if sheet.isCut { return "Recule un peu, la feuille dépasse" }
        if sheet.pixelHeight < frameSize.height * 0.7 { return "Rapproche la feuille" }
        if sheet.isMoving { return "Ne bouge plus" }
        return isAutomatic ? "Parfait, ne bouge plus…" : "C'est bon, prends la photo"
    }
    var isGood: Bool { sheet.map { !$0.isMoving && !$0.isCut && $0.pixelHeight >= frameSize.height * 0.7 } ?? false }

    func start() async {
        guard await AVCaptureDevice.requestAccess(for: .video) else { state = .denied; return }
        devices = AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera, .external],
                                                   mediaType: .video, position: .unspecified).devices.filter { !$0.isContinuityCamera }
        guard let first = devices.first else { state = .missing; return }
        watcher.onSheet = { [weak self] sheet, size in
            Task { @MainActor in
                guard let self else { return }
                self.sheet = sheet
                self.frameSize = size
                if self.shutter.update(corners: sheet?.corners, isGood: self.isGood && self.isAutomatic), !self.isProcessing { self.capture() }
            }
        }
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(watcher, queue: DispatchQueue(label: "frames", qos: .userInitiated))
        deviceID = first.uniqueID
        state = .ready
    }

    /// Une feuille est verticale : on prend le format qui lui donne le plus de pixels.
    nonisolated static func bestFormat(_ sizes: [CGSize]) -> Int? {
        sizes.indices.max { min(sizes[$0].height, sizes[$0].width * 1.414) < min(sizes[$1].height, sizes[$1].width * 1.414) }
    }

    private func connect() {
        guard let device = devices.first(where: { $0.uniqueID == deviceID }), let input = try? AVCaptureDeviceInput(device: device) else { return }
        sheet = nil
        shutter.rearm()
        let session = session, output = output
        queue.async {
            session.beginConfiguration()
            session.inputs.forEach(session.removeInput)
            if session.canAddInput(input) { session.addInput(input) }
            if session.outputs.isEmpty, session.canAddOutput(output) { session.addOutput(output) }
            session.commitConfiguration()
            let formats = device.formats
            let best = Self.bestFormat(formats.map {
                let size = CMVideoFormatDescriptionGetDimensions($0.formatDescription)
                return CGSize(width: Int(size.width), height: Int(size.height))
            })
            // Le verrou tient jusqu'au démarrage, sinon macOS remet son format par défaut.
            let isLocked = best != nil && (try? device.lockForConfiguration()) != nil
            if isLocked, let best { device.activeFormat = formats[best] }
            if !session.isRunning { session.startRunning() }
            if isLocked { device.unlockForConfiguration() }
        }
    }

    func stop() {
        let session = session
        queue.async { session.stopRunning() }
    }

    /// Une rafale d'une seconde, dont les images sont réunies en une seule.
    func capture() {
        guard state == .ready, !isProcessing else { return }
        isProcessing = true
        isShooting = true
        shutter.didShoot(sheet?.corners)
        watcher.collect(for: 1) { frames in
            Task { @MainActor in self.isShooting = false }
            let page = PageCleaner.clean(burst: frames)
            Task { @MainActor in
                self.isProcessing = false
                if let page { self.pages.append(page) } else { self.shutter.rearm() }
            }
        }
    }

    func removeLast() {
        _ = pages.popLast()
        shutter.rearm()
    }
}

/// Regarde passer les images : repère la feuille, et garde les plus nettes pendant une rafale.
final class SheetWatcher: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    struct Sheet: Equatable, Sendable {
        /// Coins, de 0 à 1, origine en bas à gauche.
        var corners: [CGPoint]
        var pixelHeight: CGFloat
        var isMoving: Bool
        /// La feuille touche le bord de l'image.
        var isCut: Bool { corners.contains { min($0.x, $0.y, 1 - $0.x, 1 - $0.y) < 0.004 } }
    }

    var onSheet: (@Sendable (Sheet?, CGSize) -> Void)?
    private let lock = NSLock()
    private let context = CIContext()
    private var deadline: Date?
    private var completion: (@Sendable ([CGImage]) -> Void)?
    private var best: [(image: CGImage, score: Double)] = [] // la plus nette en premier
    private var last: Sheet?
    private var count = 0

    func collect(for seconds: TimeInterval, completion: @escaping @Sendable ([CGImage]) -> Void) {
        lock.withLock {
            best = []
            deadline = Date().addingTimeInterval(seconds)
            self.completion = completion
        }
        // Si la caméra ne donne plus rien, on rend quand même la main.
        DispatchQueue.global().asyncAfter(deadline: .now() + seconds + 1) { [weak self] in self?.finish() }
    }

    private func finish() {
        let (done, frames) = lock.withLock { () -> ((@Sendable ([CGImage]) -> Void)?, [CGImage]) in
            defer { (completion, deadline, best) = (nil, nil, []) }
            // Une image bougée ferait perdre de la netteté à l'ensemble.
            return (completion, best.filter { $0.score > (best.first?.score ?? 0) * 0.6 }.map(\.image))
        }
        guard let done else { return }
        DispatchQueue.global(qos: .userInitiated).async { done(frames) }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        count += 1
        let image = CIImage(cvPixelBuffer: buffer)
        if let deadline = lock.withLock({ deadline }) {
            if let frame = context.createCGImage(image, from: image.extent) {
                let score = PageCleaner.sharpness(of: frame)
                lock.withLock {
                    best.insert((frame, score), at: best.firstIndex { $0.score < score } ?? best.count)
                    if best.count > 10 { best.removeLast() }
                }
            }
            if Date() > deadline { finish() }
            return
        }
        guard count % 5 == 0 else { return }
        let request = VNDetectDocumentSegmentationRequest()
        try? VNImageRequestHandler(cvPixelBuffer: buffer).perform([request])
        var sheet: Sheet?
        if let quad = request.results?.first, quad.confidence > 0.7, quad.boundingBox.width * quad.boundingBox.height > 0.1 {
            let corners = [quad.topLeft, quad.topRight, quad.bottomRight, quad.bottomLeft]
            let isMoving = last.map { old in zip(old.corners, corners).contains { hypot($0.x - $1.x, $0.y - $1.y) > 0.02 } } ?? true
            sheet = Sheet(corners: corners, pixelHeight: quad.boundingBox.height * image.extent.height, isMoving: isMoving)
        }
        last = sheet
        onSheet?(sheet, image.extent.size)
    }
}

private struct Preview: NSViewRepresentable {
    let session: AVCaptureSession

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspect
        layer.backgroundColor = .black
        view.layer = layer
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        // Pas d'effet miroir : le texte doit rester lisible.
        guard let connection = (view.layer as? AVCaptureVideoPreviewLayer)?.connection, connection.isVideoMirroringSupported else { return }
        connection.automaticallyAdjustsVideoMirroring = false
        connection.isVideoMirrored = false
    }
}

/// Contour de la feuille, posé sur l'image en direct.
private struct SheetOutline: Shape {
    let corners: [CGPoint]
    let frameSize: CGSize

    func path(in rect: CGRect) -> Path {
        let k = min(rect.width / frameSize.width, rect.height / frameSize.height)
        let w = frameSize.width * k, h = frameSize.height * k
        var path = Path()
        path.addLines(corners.map { CGPoint(x: rect.midX - w / 2 + $0.x * w, y: rect.midY + h / 2 - $0.y * h) })
        path.closeSubpath()
        return path
    }
}

struct CameraView: View {
    /// Un PDF par page photographiée.
    let onFinish: ([Data]) -> Void
    @State private var camera = Camera()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Scanner avec la caméra").font(Theme.font(24, .bold)).foregroundStyle(Theme.ink)
                    Text("Face à la lumière, la feuille verticale. Pour un petit texte, la scannette sera bien plus nette.")
                        .font(Theme.font(13)).foregroundStyle(Theme.quiet)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 8) {
                if camera.devices.count > 1 {
                    Picker("Caméra", selection: $camera.deviceID) {
                        ForEach(camera.devices, id: \.uniqueID) { Text($0.localizedName).tag(Optional($0.uniqueID)) }
                    }
                    .labelsHidden().frame(width: 200)
                }
                Toggle("Photo automatique", isOn: $camera.isAutomatic).toggleStyle(.switch).font(Theme.font(13)).foregroundStyle(Theme.ink)
                }
            }
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 12).fill(.black)
                switch camera.state {
                case .ready:
                    Preview(session: camera.session).clipShape(RoundedRectangle(cornerRadius: 12))
                    if let sheet = camera.sheet, !camera.isProcessing {
                        SheetOutline(corners: sheet.corners, frameSize: camera.frameSize)
                            .stroke(camera.isGood ? .green : .white, style: StrokeStyle(lineWidth: 3, lineJoin: .round))
                    }
                    Text(camera.advice).font(Theme.font(16, .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 18).padding(.vertical, 10)
                        .background(Capsule().fill((camera.isGood || camera.shutter.isDone) && !camera.isShooting ? Color(nsColor: Ink.green.color) : Theme.accent)).padding(.bottom, 14)
                case .waiting: ProgressView().frame(maxHeight: .infinity)
                case .missing: message("Aucune caméra trouvée.").frame(maxHeight: .infinity)
                case .denied:
                    VStack(spacing: 12) {
                        message("PdfDys n'a pas accès à la caméra.")
                        Button("Ouvrir les réglages") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")!)
                        }
                    }
                    .frame(maxHeight: .infinity)
                }
            }
            .frame(height: 480)
            HStack(spacing: 10) {
                ForEach(Array(camera.pages.enumerated()), id: \.offset) { _, data in
                    if let page = PDFDocument(data: data)?.page(at: 0) {
                        Image(nsImage: page.thumbnail(of: CGSize(width: 50, height: 60), for: .cropBox)).shadow(radius: 2)
                    }
                }
                if camera.isProcessing { ProgressView().controlSize(.small) }
                Spacer()
                if !camera.pages.isEmpty { Button("Refaire la dernière") { camera.removeLast() } }
                Button("Annuler") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(camera.pages.isEmpty ? "Prendre la photo" : "Page suivante") { camera.capture() }
                    .keyboardShortcut(.space, modifiers: []).disabled(camera.state != .ready || camera.isProcessing)
                Button("Terminer") {
                    let pages = camera.pages
                    dismiss()
                    onFinish(pages)
                }
                .keyboardShortcut(.defaultAction).disabled(camera.pages.isEmpty || camera.isProcessing)
            }
            .controlSize(.large).frame(height: 62)
        }
        .padding(24).frame(width: 760).background(Theme.bar)
        .task { await camera.start() }
        .onDisappear { camera.stop() }
    }

    private func message(_ text: String) -> some View { Text(text).font(Theme.font(16, .semibold)).foregroundStyle(.white) }
}
