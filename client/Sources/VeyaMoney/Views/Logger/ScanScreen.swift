import AVFoundation
import PhotosUI
import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit
import Vision

// The camera for "Scan bill" (Log a payment) and "Scan receipt" (Add to a group), after the Scan design.
// The app hunts for the paper: a loose outline wanders and closes onto the page's four corners while a
// line sweeps inside it; when it holds still the corners snap to brackets, what it can read lights up
// on the paper, and the ring round the shutter fills (Auto). Then a flash, a shutter click, and the
// page lifts, flattens and flies into the stack while what it read comes up above the shutter.
// "Use" hands the flattened page and what was read back to the form.
//
// The camera is the back wide camera watched with Vision's document segmentation (rectangles as a
// fallback). In the simulator there is no camera, so a bundled photo of a café bill stands in and goes
// through the same detection and reading.

/// What a scan hands back: the flattened page and what was read off it.
struct ScanResult {
    let image: UIImage
    let data: Data
    let found: ReceiptReader.Found
}

/// What you're scanning. Only changes the words; detection and reading are the same.
enum ScanKind: Int, CaseIterable, Identifiable {
    case invoice, bill, receipt

    var id: Int { rawValue }
    var title: String { ["Invoice", "Bill", "Receipt"][rawValue] }
    /// Room for each word in the mode row, so the picked one can sit in the middle.
    var width: CGFloat { [74, 40, 74][rawValue] }
}

// MARK: - Geometry

/// A page's four corners in Vision's space: 0…1 of the upright picture, origin bottom-left.
struct ScanQuad: Sendable, Equatable {
    var tl: CGPoint
    var tr: CGPoint
    var br: CGPoint
    var bl: CGPoint

    init(tl: CGPoint, tr: CGPoint, br: CGPoint, bl: CGPoint) {
        self.tl = tl
        self.tr = tr
        self.br = br
        self.bl = bl
    }

    init(_ observation: VNRectangleObservation) {
        self.init(tl: observation.topLeft, tr: observation.topRight, br: observation.bottomRight, bl: observation.bottomLeft)
    }

    var points: [CGPoint] { [tl, tr, br, bl] }

    var bounds: CGRect {
        let xs = points.map(\.x), ys = points.map(\.y)
        return CGRect(x: xs.min() ?? 0, y: ys.min() ?? 0, width: (xs.max() ?? 0) - (xs.min() ?? 0), height: (ys.max() ?? 0) - (ys.min() ?? 0))
    }

    /// How far the furthest corner moved.
    func distance(to other: ScanQuad) -> CGFloat {
        zip(points, other.points).map { hypot($0.x - $1.x, $0.y - $1.y) }.max() ?? 1
    }

    /// The whole picture, for a manual shot with no page found.
    static let whole = ScanQuad(tl: CGPoint(x: 0, y: 1), tr: CGPoint(x: 1, y: 1), br: CGPoint(x: 1, y: 0), bl: CGPoint(x: 0, y: 0))
}

/// Puts the upright picture's points on the screen, for a picture drawn aspect-fill like the preview.
struct ScanFit {
    var image: CGSize
    var view: CGSize

    func point(_ p: CGPoint) -> CGPoint {
        guard image.width > 0, image.height > 0 else { return .zero }
        let scale = max(view.width / image.width, view.height / image.height)
        let w = image.width * scale, h = image.height * scale
        return CGPoint(x: (view.width - w) / 2 + p.x * w, y: (view.height - h) / 2 + (1 - p.y) * h)
    }

    func points(_ quad: ScanQuad) -> [CGPoint] { quad.points.map(point) }
}

// MARK: - Camera

/// The back camera, looking for a page about ten times a second. Everything here runs on its own
/// queue and reports to the main actor.
final class ScanCamera: NSObject, @unchecked Sendable, AVCaptureVideoDataOutputSampleBufferDelegate {
    enum Access: Sendable { case unknown, live, sample, denied }

    /// A shot: the frame as the screen showed it (for the flight) and the page flattened.
    struct Shot: @unchecked Sendable {
        let frame: UIImage
        let page: UIImage
    }

    /// Something worth lighting up on the paper while it holds still: the shop, the date, the total.
    struct Mark: Sendable {
        let label: String
        let quad: ScanQuad
    }

    let session = AVCaptureSession()
    typealias Look = @MainActor @Sendable (ScanQuad?, CGSize) -> Void
    /// Each look at the frame: the page, if there is one, and the upright frame's size. Only touched on `queue`.
    private var onLook: Look?

    private let queue = DispatchQueue(label: "veyamoney.scan.camera", qos: .userInitiated)
    private let output = AVCaptureVideoDataOutput()
    private let context = CIContext(options: [.cacheIntermediates: false])
    private var device: AVCaptureDevice?
    private var configured = false
    private var looking = true
    private var lastLook: CFTimeInterval = 0
    private var latest: CIImage?
    private var sampleTimer: DispatchSourceTimer?
    private var sample: CIImage?
    private var sampleQuad: ScanQuad?
    private var huntFrom: CFTimeInterval = 0
    private var wasLooking = true

    /// The simulator's stand-in picture, and where its bill's corners are if Vision can't run there.
    static let sampleName = "ScanSample"
    static let sampleCorners = ScanQuad(tl: CGPoint(x: 0.3348, y: 0.7778), tr: CGPoint(x: 0.7667, y: 0.7479),
                                        br: CGPoint(x: 0.6652, y: 0.2827), bl: CGPoint(x: 0.2333, y: 0.3125))

    /// On the camera's queue, where it's read: set from the main thread it could be freed in the middle of a look.
    func watch(_ look: Look?) {
        queue.async { self.onLook = look }
    }

    func start(_ done: @escaping @MainActor @Sendable (Access) -> Void) {
        #if targetEnvironment(simulator)
        queue.async {
            self.startSample()
            Task { @MainActor in done(.sample) }
        }
        #else
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            queue.async {
                // A phone never shows the simulator's stand-in bill: if the camera won't start, it's off.
                let ok = self.configure()
                if ok { self.session.startRunning() }
                Task { @MainActor in done(ok ? .live : .denied) }
            }
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                if granted {
                    self.start(done)
                } else {
                    Task { @MainActor in done(.denied) }
                }
            }
        default:
            Task { @MainActor in done(.denied) }
        }
        #endif
    }

    func stop() {
        queue.async {
            self.sampleTimer?.cancel()
            self.sampleTimer = nil
            self.applyTorch(false)
            if self.session.isRunning { self.session.stopRunning() }
            self.latest = nil
        }
    }

    /// Stops looking while a shot is taken and read, and starts again for the next one.
    func setLooking(_ on: Bool) {
        queue.async { self.looking = on }
    }

    func setTorch(_ on: Bool) {
        queue.async { self.applyTorch(on) }
    }

    private func applyTorch(_ on: Bool) {
        guard let device, device.hasTorch, (try? device.lockForConfiguration()) != nil else { return }
        device.torchMode = on ? .on : .off
        device.unlockForConfiguration()
    }

    private func configure() -> Bool {
        if configured { return true }
        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: camera) else { return false }
        session.beginConfiguration()
        // 4K gives the reader enough pixels on a small bill; frames come in about 9:16 upright.
        session.sessionPreset = session.canSetSessionPreset(.hd4K3840x2160) ? .hd4K3840x2160 : .hd1920x1080
        guard session.canAddInput(input), session.canAddOutput(output) else {
            session.commitConfiguration()
            return false
        }
        session.addInput(input)
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        session.addOutput(output)
        session.commitConfiguration()
        if (try? camera.lockForConfiguration()) != nil {
            if camera.isFocusModeSupported(.continuousAutoFocus) { camera.focusMode = .continuousAutoFocus }
            if camera.isExposureModeSupported(.continuousAutoExposure) { camera.exposureMode = .continuousAutoExposure }
            camera.unlockForConfiguration()
        }
        device = camera
        configured = true
        return true
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        // The sensor is landscape; turned right it's the portrait the preview shows.
        let frame = CIImage(cvPixelBuffer: buffer).oriented(.right)
        guard looking else { return }
        latest = frame
        let now = CACurrentMediaTime()
        guard now - lastLook > 0.09 else { return }
        lastLook = now
        let quad = Self.findPage(in: frame)
        report(quad, frame.extent.size)
    }

    private func report(_ quad: ScanQuad?, _ size: CGSize) {
        guard let onLook else { return }
        Task { @MainActor in onLook(quad, size) }
    }

    /// No camera (the simulator): the bundled photo, looked at as if it were live.
    private func startSample() {
        guard sampleTimer == nil, let cg = UIImage(named: Self.sampleName)?.cgImage else { return }
        let still = CIImage(cgImage: cg)
        sample = still
        latest = still
        sampleQuad = Self.findPage(in: still) ?? Self.sampleCorners
        huntFrom = CACurrentMediaTime()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: 0.1)
        timer.setEventHandler { [weak self] in self?.sampleTick() }
        timer.resume()
        sampleTimer = timer
    }

    private func sampleTick() {
        guard let sample else { return }
        guard looking else {
            wasLooking = false
            return
        }
        if !wasLooking {
            wasLooking = true
            huntFrom = CACurrentMediaTime()
        }
        latest = sample
        // Hunt for a moment first, as the camera would.
        report(CACurrentMediaTime() - huntFrom > 0.7 ? sampleQuad : nil, sample.extent.size)
    }

    /// The page in a frame: Vision's document segmentation, or the strongest rectangle if that can't run.
    static func findPage(in image: CIImage) -> ScanQuad? {
        let handler = VNImageRequestHandler(ciImage: image, options: [:])
        let page = VNDetectDocumentSegmentationRequest()
        if (try? handler.perform([page])) != nil, let found = page.results?.first, found.confidence > 0.6 {
            return ScanQuad(found)
        }
        let rectangle = VNDetectRectanglesRequest()
        rectangle.minimumAspectRatio = 0.2
        rectangle.maximumAspectRatio = 1
        rectangle.minimumSize = 0.2
        rectangle.quadratureTolerance = 25
        rectangle.minimumConfidence = 0.6
        rectangle.maximumObservations = 1
        if (try? handler.perform([rectangle])) != nil, let found = rectangle.results?.first {
            return ScanQuad(found)
        }
        return nil
    }

    /// A quick read of the held page, for the marks: where the shop's name, the date and the total are.
    func readMarks(on page: ScanQuad, _ done: @escaping @MainActor @Sendable ([Mark]) -> Void) {
        queue.async {
            guard let frame = self.latest else { return }
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .fast
            request.usesLanguageCorrection = false
            try? VNImageRequestHandler(ciImage: frame, options: [:]).perform([request])
            let box = page.bounds
            let seen = (request.results ?? [])
                .filter { box.contains(CGPoint(x: $0.boundingBox.midX, y: $0.boundingBox.midY)) }
                .sorted { $0.boundingBox.minY > $1.boundingBox.minY }
            let lines = seen.map { $0.topCandidates(1).first?.string ?? "" }
            let marks = ReceiptReader.marks(in: lines).map { Mark(label: $0.label, quad: ScanQuad(seen[$0.index])) }
            Task { @MainActor in done(marks) }
        }
    }

    /// Takes the latest frame: the frame itself (half size, for the flight) and the page flattened to a rectangle.
    func shoot(_ quad: ScanQuad?, _ done: @escaping @MainActor @Sendable (Shot?) -> Void) {
        queue.async {
            guard let frame = self.latest else {
                Task { @MainActor in done(nil) }
                return
            }
            let size = frame.extent.size
            var page = frame
            if let quad, quad != .whole {
                let flatten = CIFilter.perspectiveCorrection()
                flatten.inputImage = frame
                flatten.topLeft = CGPoint(x: quad.tl.x * size.width, y: quad.tl.y * size.height)
                flatten.topRight = CGPoint(x: quad.tr.x * size.width, y: quad.tr.y * size.height)
                flatten.bottomRight = CGPoint(x: quad.br.x * size.width, y: quad.br.y * size.height)
                flatten.bottomLeft = CGPoint(x: quad.bl.x * size.width, y: quad.bl.y * size.height)
                // A page seen nearly edge-on flattens to something huge (or endless): keep the plain frame then.
                if let out = flatten.outputImage, !out.extent.isInfinite, !out.extent.isEmpty,
                   out.extent.width <= size.width * 1.5, out.extent.height <= size.height * 1.5 { page = out }
            }
            let small = frame.transformed(by: CGAffineTransform(scaleX: 0.5, y: 0.5))
            guard let still = self.context.createCGImage(small, from: small.extent),
                  let flat = self.context.createCGImage(page, from: page.extent) else {
                Task { @MainActor in done(nil) }
                return
            }
            let shot = Shot(frame: UIImage(cgImage: still), page: UIImage(cgImage: flat))
            Task { @MainActor in done(shot) }
        }
    }
}

/// The live camera picture.
private struct ScanPreview: UIViewRepresentable {
    let session: AVCaptureSession

    final class Host: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    func makeUIView(context: Context) -> Host {
        let host = Host()
        host.backgroundColor = .black
        host.preview.session = session
        host.preview.videoGravity = .resizeAspectFill
        upright(host)
        return host
    }

    func updateUIView(_ host: Host, context: Context) { upright(host) }

    private func upright(_ host: Host) {
        if let connection = host.preview.connection, connection.isVideoRotationAngleSupported(90), connection.videoRotationAngle != 90 {
            connection.videoRotationAngle = 90
        }
    }
}

// MARK: - The flow

@MainActor @Observable
final class ScanFlow {
    enum Phase: Equatable { case search, lock, flash, fly, reading, read }

    let camera = ScanCamera()
    var access: ScanCamera.Access = .unknown
    var phase: Phase = .search
    var kind: ScanKind = .bill
    var auto = true
    var torch = false
    var flash = false
    /// The page as last seen, and the size of the picture it was seen in.
    var quad: ScanQuad?
    var frameSize = CGSize(width: 2160, height: 3840)
    var lockedAt = Date.distantPast
    var marks: [ScanCamera.Mark] = []
    var shot: ScanCamera.Shot?
    var shotQuad: ScanQuad?
    var pages: [UIImage] = []
    var found: ReceiptReader.Found?
    var result: ScanResult?

    @ObservationIgnored private var searchStart = Date()
    @ObservationIgnored private var steadySince: Date?
    @ObservationIgnored private var lostSince: Date?
    @ObservationIgnored private var firstShot = true
    @ObservationIgnored private var landed = false
    @ObservationIgnored private var ring: Task<Void, Never>?

    /// The ring fills slower the first time, so it's clear what it's doing.
    var ringDuration: Double { firstShot ? 2.2 : 1.5 }

    var canShoot: Bool {
        switch phase {
        case .lock, .read: return true
        case .search: return !auto && (access == .live || access == .sample)
        default: return false
        }
    }

    func begin(_ kind: ScanKind) {
        self.kind = kind
        camera.watch { [weak self] quad, size in self?.see(quad, size: size) }
        camera.start { [weak self] access in
            self?.access = access
            self?.searchStart = Date()
        }
    }

    func end() {
        ring?.cancel()
        camera.watch(nil)
        camera.stop()
    }

    /// Each look: closes in on a page that holds still, and lets go of one that moves or goes.
    private func see(_ seen: ScanQuad?, size: CGSize) {
        frameSize = size
        let now = Date()
        switch phase {
        case .search:
            guard let seen else {
                quad = nil
                steadySince = nil
                return
            }
            if let quad, quad.distance(to: seen) < 0.02 {
                if steadySince == nil { steadySince = now }
            } else {
                steadySince = nil
            }
            quad = seen
            if let steadySince, now.timeIntervalSince(steadySince) > 0.5, now.timeIntervalSince(searchStart) > 1.4 { lock() }
        case .lock:
            guard let seen else {
                if let lostSince {
                    if now.timeIntervalSince(lostSince) > 0.5 { unlock() }
                } else {
                    lostSince = now
                }
                return
            }
            lostSince = nil
            if let quad, quad.distance(to: seen) > 0.06 {
                unlock()
            }
            quad = seen
        default:
            break
        }
    }

    private func lock() {
        phase = .lock
        lockedAt = Date()
        lostSince = nil
        marks = []
        Blip.shared.play([.init(f: 1250, d: 0.022, g: 0.03, wave: .triangle)])
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
        if let quad {
            camera.readMarks(on: quad) { [weak self] marks in
                guard let self, self.phase == .lock else { return }
                self.marks = marks
            }
        }
        arm()
    }

    private func unlock() {
        ring?.cancel()
        phase = .search
        marks = []
        steadySince = nil
        lostSince = nil
        // Let it lock again quickly: it has already hunted.
        searchStart = Date().addingTimeInterval(-1)
    }

    /// In Auto, the ring fills and then it takes the picture.
    private func arm() {
        ring?.cancel()
        guard auto, phase == .lock else { return }
        let wait = max(0, ringDuration - Date().timeIntervalSince(lockedAt))
        ring = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard let self, !Task.isCancelled, self.phase == .lock, self.auto else { return }
            self.capture()
        }
    }

    func setAuto(_ on: Bool) {
        guard on != auto else { return }
        auto = on
        Blip.shared.play([.init(f: 1700, d: 0.012, g: 0.025, noise: true)])
        guard phase == .lock else { return }
        lockedAt = Date()
        if on { arm() } else { ring?.cancel() }
    }

    func setTorch(_ on: Bool) {
        torch = on
        camera.setTorch(on)
        Blip.shared.play([.init(f: 2200, d: 0.015, g: 0.025, noise: true)])
    }

    func pick(_ next: ScanKind) {
        guard next != kind else { return }
        kind = next
        Blip.shared.play([.init(f: 1900, d: 0.012, g: 0.025, noise: true)])
    }

    /// The shutter: takes it, or after a read, starts over for another go.
    func shutter() {
        if phase == .read { retake() } else { capture() }
    }

    private func capture() {
        guard phase == .lock || (phase == .search && !auto) else { return }
        ring?.cancel()
        firstShot = false
        shotQuad = phase == .lock ? quad : nil
        marks = []
        landed = false
        found = nil
        result = nil
        shot = nil
        camera.setLooking(false)
        // The shutter: a bright click, then the curtain.
        Blip.shared.play([.init(f: 3200, d: 0.02, g: 0.05, noise: true), .init(f: 900, d: 0.03, g: 0.04, at: 0.05, noise: true)])
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        flash = true
        withAnimation(.timingCurve(0.3, 1.35, 0.5, 1, duration: 0.25)) { phase = .flash }

        camera.shoot(shotQuad) { [weak self] shot in
            guard let self else { return }
            guard let shot else {
                self.retake()
                return
            }
            self.shot = shot
            let page = shot.page
            Task {
                let data = page.jpegData(compressionQuality: 0.8) ?? Data()
                let found = await ReceiptReader.read(data)
                self.finish(found, data: data, page: page)
            }
        }

        Task {
            try? await Task.sleep(for: .milliseconds(110))
            withAnimation(.easeOut(duration: 0.3)) { self.flash = false }
            try? await Task.sleep(for: .milliseconds(150))
            guard self.phase == .flash else { return }
            withAnimation(.timingCurve(0.55, 0, 0.25, 1, duration: 0.62)) { self.phase = .fly }
            try? await Task.sleep(for: .milliseconds(620))
            guard self.phase == .fly else { return }
            self.land()
        }
    }

    private func land() {
        landed = true
        if let page = shot?.page { pages.append(page) }
        if found != nil { show() } else { phase = .reading }
    }

    private func finish(_ read: ReceiptReader.Found, data: Data, page: UIImage) {
        var read = read
        // A shop the app already knows beats a guess from the words on the bill.
        if let title = read.title, let known = MerchantNames.category(for: title) { read.category = known }
        found = read
        result = ScanResult(image: page, data: data, found: read)
        if landed { show() }
    }

    private func show() {
        withAnimation(.spring(response: 0.55, dampingFraction: 0.72)) { phase = .read }
        Blip.shared.play([.init(f: 1046, d: 0.04, g: 0.03), .init(f: 1568, d: 0.05, g: 0.028, at: 0.06)])
        UINotificationFeedbackGenerator().notificationOccurred(found?.amount == nil ? .warning : .success)
    }

    func retake() {
        withAnimation(.snappy) { phase = .search }
        quad = nil
        steadySince = nil
        shot = nil
        shotQuad = nil
        found = nil
        result = nil
        marks = []
        searchStart = Date()
        camera.setLooking(true)
    }

    /// How full the shutter ring is.
    func ringFill(at now: Date) -> Double {
        switch phase {
        case .search: return 0
        case .lock: return auto ? min(1, max(0, now.timeIntervalSince(lockedAt) / ringDuration)) : 0
        default: return 1
        }
    }
}

// MARK: - The outline

/// The outline on screen: eases toward the page (or wanders round a loose frame while there's none)
/// and jitters while it hunts, breathing a little once it holds.
@MainActor
final class ScanOutline {
    private var shown: [CGPoint] = []
    private var amp = 9.0
    private var last: Date?

    func step(now: Date, goal: [CGPoint], searching: Bool, found: Bool, reduced: Bool) -> [CGPoint] {
        let dt = min(0.05, max(0, last.map { now.timeIntervalSince($0) } ?? 0.016))
        last = now
        guard goal.count == 4 else { return shown }
        if shown.count != 4 || reduced {
            shown = goal
        } else {
            let k = 1 - exp(-dt * (found ? 9 : 2.5))
            shown = zip(shown, goal).map { CGPoint(x: $0.x + ($1.x - $0.x) * k, y: $0.y + ($1.y - $0.y) * k) }
        }
        let want = reduced ? 0 : searching ? (found ? 1.6 : 9) : 0.7
        amp += (want - amp) * (1 - exp(-dt * 4))
        let t = now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 10_000)
        return shown.enumerated().map { i, p in
            let n = Double(i)
            return searching
                ? CGPoint(x: p.x + sin(t * 5.3 + n * 1.7) * amp, y: p.y + cos(t * 4.1 + n * 2.3) * amp)
                : CGPoint(x: p.x + sin(t * 2.2 + n) * amp, y: p.y + cos(t * 1.9 + n) * amp)
        }
    }
}

/// One frame of the overlay: the dimmed room with the page cut out, the tint, the sweep, the edge,
/// the corner brackets and the marks. Plain values, so the Canvas can draw it anywhere.
private struct ScanDraw {
    struct Mark {
        let label: String
        let points: [CGPoint]
        let alpha: Double
    }

    var points: [CGPoint]
    var dim: Double
    var hole: Bool
    var locked: Bool
    var sweep: Double?
    var marks: [Mark]
    var tone: Color

    func render(_ ctx: inout GraphicsContext, _ size: CGSize) {
        var page = Path()
        if points.count == 4 {
            page.addLines(points)
            page.closeSubpath()
        }
        var room = Path(CGRect(origin: .zero, size: size))
        if hole { room.addPath(page) }
        ctx.fill(room, with: .color(.black.opacity(dim)), style: FillStyle(eoFill: true))
        guard hole, points.count == 4 else { return }

        ctx.fill(page, with: .color(tone.opacity(locked ? 0.14 : 0.06)))
        if let sweep {
            let box = page.boundingRect
            let band = CGRect(x: box.minX, y: box.minY - 90 + (box.height + 90) * sweep, width: box.width, height: 90)
            var inside = ctx
            inside.clip(to: page)
            inside.fill(Path(band), with: .linearGradient(
                Gradient(stops: [.init(color: tone.opacity(0), location: 0), .init(color: tone.opacity(0.28), location: 0.85), .init(color: tone.opacity(0.9), location: 1)]),
                startPoint: CGPoint(x: band.midX, y: band.minY), endPoint: CGPoint(x: band.midX, y: band.maxY)))
        }
        ctx.stroke(page, with: .color(tone.opacity(locked ? 0.9 : 0.55)), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))

        var brackets = Path()
        for i in 0..<4 {
            let p = points[i]
            let a = unit(p, points[(i + 3) % 4]), b = unit(p, points[(i + 1) % 4])
            brackets.move(to: CGPoint(x: p.x + a.x * 22, y: p.y + a.y * 22))
            brackets.addLine(to: p)
            brackets.addLine(to: CGPoint(x: p.x + b.x * 22, y: p.y + b.y * 22))
        }
        ctx.stroke(brackets, with: .color(tone), style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round))

        for mark in marks where mark.alpha > 0 && mark.points.count == 4 {
            var layer = ctx
            layer.opacity = mark.alpha
            // A little room round the words.
            let c = CGPoint(x: mark.points.map(\.x).reduce(0, +) / 4, y: mark.points.map(\.y).reduce(0, +) / 4)
            let grown = mark.points.map { CGPoint(x: c.x + ($0.x - c.x) * 1.12, y: c.y + ($0.y - c.y) * 1.25) }
            var box = Path()
            box.addLines(grown)
            box.closeSubpath()
            layer.fill(box, with: .color(tone.opacity(0.16)))
            layer.stroke(box, with: .color(tone), lineWidth: 1.2)
            let text = layer.resolve(Text(mark.label).font(.system(size: 9.5, weight: .semibold, design: .monospaced)).foregroundStyle(.white))
            let width = text.measure(in: CGSize(width: 300, height: 30)).width + 14
            let tl = grown[0], tr = grown[1]
            layer.translateBy(x: tl.x, y: tl.y)
            layer.rotate(by: .radians(atan2(tr.y - tl.y, tr.x - tl.x)))
            layer.fill(Path(roundedRect: CGRect(x: 0, y: -19, width: width, height: 15), cornerRadius: 7.5), with: .color(tone))
            layer.draw(text, at: CGPoint(x: 7, y: -11.5), anchor: .leading)
        }
    }

    private func unit(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
        let dx = b.x - a.x, dy = b.y - a.y
        let length = max(hypot(dx, dy), 1)
        return CGPoint(x: dx / length, y: dy / length)
    }
}

private struct ScanQuadShape: Shape {
    var points: [CGPoint]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard points.count == 4 else { return path }
        path.addLines(points)
        path.closeSubpath()
        return path
    }
}

// MARK: - The screen

/// "Choose a photo" on the no-camera screen. (A PhotosPicker label has to be a plain view.)
private struct ScanPhotoLabel: View {
    let tone: Color
    let busy: Bool

    var body: some View {
        HStack(spacing: 8) {
            if busy { ProgressView().controlSize(.small).tint(.white) } else { Image(systemName: "photo.on.rectangle") }
            Text(busy ? "Reading\u{2026}" : "Choose a photo")
        }
        .font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
        .padding(.horizontal, 18).frame(height: 40)
        .background(Capsule().fill(tone))
    }
}

/// The library, beside the shutter.
private struct ScanLibraryLabel: View {
    let busy: Bool

    var body: some View {
        VStack(spacing: 5) {
            ZStack {
                if busy {
                    ProgressView().tint(.white)
                } else {
                    Image(systemName: "photo.on.rectangle").font(.system(size: 18, weight: .semibold))
                }
            }
            .frame(width: 48, height: 48)
            .background(TillGlass(shape: Circle()))
            Text(busy ? "Reading\u{2026}" : "Photos").font(.system(size: 11.5, weight: .semibold))
        }
        .foregroundStyle(.white)
        .frame(width: 76, height: 72)
        .contentShape(Rectangle())
    }
}

struct ScanScreen: View {
    var start: ScanKind
    /// The page and what it says, or nil for Cancel.
    var onFinish: (ScanResult?) -> Void

    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.openURL) private var openURL
    @State private var flow = ScanFlow()
    @State private var outline = ScanOutline()
    /// A photo picked instead of taking one.
    @State private var photo: PhotosPickerItem?
    @State private var readingPhoto = false
    @Namespace private var segment

    private let tone = Till.toneColor
    private static let sample = UIImage(named: ScanCamera.sampleName)

    var body: some View {
        GeometryReader { outer in
            let top = outer.safeAreaInsets.top
            let bottom = outer.safeAreaInsets.bottom
            GeometryReader { inner in
                screen(size: inner.size, top: top, bottom: bottom)
            }
            .ignoresSafeArea()
        }
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .onAppear { flow.begin(start) }
        .onDisappear { flow.end() }
        .onChange(of: photo) { _, item in
            if let item { read(item) }
        }
    }

    /// A photo from the library goes through the same reading as a page from the camera.
    private func read(_ item: PhotosPickerItem) {
        readingPhoto = true
        flow.camera.setLooking(false)
        Task { @MainActor in
            defer {
                readingPhoto = false
                photo = nil
            }
            guard let data = await PhotoIntake.load(item), let image = UIImage(data: data) else {
                flow.retake()
                store.showToast(PhotoIntake.failed)
                return
            }
            let found = await ReceiptReader.read(data)
            flow.end()
            onFinish(ScanResult(image: image, data: data, found: found))
        }
    }

    private func screen(size: CGSize, top: CGFloat, bottom: CGFloat) -> some View {
        let fit = ScanFit(image: flow.frameSize, view: size)
        let shutterY = size.height - max(bottom, 20) - 46
        let stack = CGPoint(x: 54, y: shutterY)
        return ZStack(alignment: .topLeading) {
            viewfinder(size)
            flyingPage(size: size, fit: fit, stack: stack)
            if flow.access != .denied { overlay(size: size, fit: fit) }
            Color.white.opacity(flow.flash ? 0.85 : 0).allowsHitTesting(false)
            LinearGradient(colors: [.black.opacity(0.55), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: top + 96)
                .allowsHitTesting(false)
            if flow.access == .denied { cameraOff(size) }
            toolbar.frame(width: size.width - 32).position(x: size.width / 2, y: top + 26)
            statusPill.position(x: size.width / 2, y: top + 82)
            readCard(width: size.width - 24)
                .position(x: size.width / 2, y: size.height * 0.47 + 62)
            bottomArea(size: size, shutterY: shutterY)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    // MARK: Viewfinder

    @ViewBuilder private func viewfinder(_ size: CGSize) -> some View {
        Group {
            switch flow.access {
            case .live:
                ScanPreview(session: flow.camera.session)
            case .sample:
                if let sample = Self.sample {
                    Image(uiImage: sample).resizable().scaledToFill()
                } else {
                    Color.black
                }
            case .unknown, .denied:
                Color.black
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .overlay {
            // A soft pool of light when the torch is on (the live camera has a real one).
            if flow.access == .sample && flow.torch {
                RadialGradient(colors: [Color(red: 1, green: 0.98, blue: 0.92).opacity(0.32), .clear], center: UnitPoint(x: 0.5, y: 0.48), startRadius: 0, endRadius: size.width * 0.8)
                    .blendMode(.softLight)
            }
        }
        .animation(.easeOut(duration: 0.4), value: flow.torch)
        .allowsHitTesting(false)
    }

    // MARK: Overlay

    private func overlay(size: CGSize, fit: ScanFit) -> some View {
        let loose = [CGPoint(x: 56, y: 178), CGPoint(x: 338, y: 170), CGPoint(x: 346, y: 650), CGPoint(x: 48, y: 664)]
            .map { CGPoint(x: $0.x / 393 * size.width, y: $0.y / 852 * size.height) }
        let paused = flow.phase == .read || flow.phase == .reading
        return TimelineView(.animation(minimumInterval: nil, paused: paused)) { timeline in
            let now = timeline.date
            let searching = flow.phase == .search
            let holding = flow.phase == .lock
            let goal = flow.quad.map(fit.points) ?? loose
            let points = outline.step(now: now, goal: goal, searching: searching, found: flow.quad != nil, reduced: reduced)
            let t = now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.5) / 1.5
            let since = now.timeIntervalSince(flow.lockedAt)
            let marks = holding ? flow.marks.enumerated().map { i, mark in
                ScanDraw.Mark(label: mark.label, points: fit.points(mark.quad), alpha: min(1, max(0, (since - 0.15 - Double(i) * 0.22) / 0.25)))
            } : []
            let draw = ScanDraw(points: points,
                                dim: searching ? 0.34 : holding ? 0.52 : 0.6,
                                hole: searching || holding,
                                locked: holding,
                                sweep: searching && !reduced ? 0.5 - cos(.pi * t) / 2 : nil,
                                marks: marks,
                                tone: tone)
            Canvas { ctx, canvas in draw.render(&ctx, canvas) }
        }
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
    }

    /// The page, lifting off the table and flying into the stack.
    @ViewBuilder private func flyingPage(size: CGSize, fit: ScanFit, stack: CGPoint) -> some View {
        if !reduced, let shot = flow.shot, flow.phase == .flash || flow.phase == .fly {
            let points = fit.points(flow.shotQuad ?? .whole)
            let c = CGPoint(x: points.map(\.x).reduce(0, +) / 4, y: points.map(\.y).reduce(0, +) / 4)
            let anchor = UnitPoint(x: c.x / max(size.width, 1), y: c.y / max(size.height, 1))
            let flying = flow.phase == .fly
            Image(uiImage: shot.frame)
                .resizable()
                .scaledToFill()
                .frame(width: size.width, height: size.height)
                .clipped()
                .brightness(0.1)
                .contrast(1.08)
                .mask(ScanQuadShape(points: points))
                .shadow(color: .black.opacity(0.6), radius: 12, y: 18)
                .scaleEffect(flying ? 0.15 : 1.03, anchor: anchor)
                .rotationEffect(.degrees(flying ? -6 : 0), anchor: anchor)
                .offset(x: flying ? stack.x - c.x : 0, y: flying ? stack.y - c.y : -6)
                .allowsHitTesting(false)
        }
    }

    /// No camera to scan with: switched off for the app (Settings can turn it on), or none that works on
    /// this device. Either way a photo of the bill goes through the same reading.
    private func cameraOff(_ size: CGSize) -> some View {
        let switchedOff = AVCaptureDevice.authorizationStatus(for: .video) == .denied
            || AVCaptureDevice.authorizationStatus(for: .video) == .restricted
        return VStack(spacing: 10) {
            Image(systemName: "camera.fill").font(.system(size: 28, weight: .semibold)).foregroundStyle(.white.opacity(0.5))
            Text(switchedOff ? "Camera is off for Veya Money" : "No camera to scan with").font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
            Text(switchedOff ? "Turn it on in Settings, or pick a photo of the bill." : "Pick a photo of the bill instead.")
                .font(.system(size: 14)).foregroundStyle(.white.opacity(0.6))
            PhotosPicker(selection: $photo, matching: .images) { ScanPhotoLabel(tone: tone, busy: readingPhoto) }
                .disabled(readingPhoto)
                .buttonStyle(.plain)
                .padding(.top, 6)
            if switchedOff {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                } label: {
                    Text("Open Settings").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 18).frame(height: 40)
                }
                .buttonStyle(.plain)
            }
        }
        .multilineTextAlignment(.center)
        .frame(width: size.width, height: size.height)
    }

    // MARK: Top

    private var toolbar: some View {
        HStack {
            Button {
                flow.end()
                onFinish(nil)
            } label: {
                Text("Cancel").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 16).frame(height: 40)
                    .background(TillGlass(shape: Capsule()))
            }
            .buttonStyle(TillPress(scale: 0.93))
            .frame(maxWidth: .infinity, alignment: .leading)

            Button { flow.setTorch(!flow.torch) } label: {
                Image(systemName: flow.torch ? "bolt.fill" : "bolt")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background {
                        if flow.torch { Circle().fill(tone) } else { TillGlass(shape: Circle()) }
                    }
            }
            .buttonStyle(TillPress(scale: 0.93))
            .accessibilityLabel("Torch")
            .accessibilityAddTraits(flow.torch ? .isSelected : [])
            .disabled(flow.access == .denied)

            captureSwitch.frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    /// Auto | Manual, the white thumb sliding between them.
    private var captureSwitch: some View {
        HStack(spacing: 0) {
            ForEach([true, false], id: \.self) { auto in
                let on = flow.auto == auto
                Button { flow.setAuto(auto) } label: {
                    Text(auto ? "Auto" : "Manual")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(on ? Till.ground : .white.opacity(0.8))
                        .frame(width: 71, height: 34)
                        .background {
                            if on { Capsule().fill(.white.opacity(0.92)).matchedGeometryEffect(id: "thumb", in: segment) }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(TillGlass(shape: Capsule()))
        .animation(.timingCurve(0.3, 1.35, 0.5, 1, duration: 0.4), value: flow.auto)
    }

    private var status: String {
        let thing = flow.kind.title.lowercased()
        switch flow.access {
        case .denied: return "Camera is off"
        case .unknown: return "Starting the camera"
        default: break
        }
        if readingPhoto { return "Reading your photo" }
        switch flow.phase {
        case .search: return flow.auto ? "Looking for a \(thing)" : flow.quad == nil ? "Tap to scan" : "Looking for a \(thing)"
        case .lock: return flow.auto ? "Hold still" : "Ready · tap to scan"
        case .flash, .fly: return "Scanning"
        case .reading: return "Reading the \(thing)"
        case .read: return flow.found?.amount == nil ? "Couldn't find a total" : "Ready to fill in"
        }
    }

    private var statusPill: some View {
        let holding = flow.phase == .lock
        let done = flow.phase == .read
        let blinking = !holding && !done && !reduced
        return HStack(spacing: 8) {
            Circle()
                .fill(holding ? Color.white : done ? tone : .white.opacity(0.5))
                .frame(width: 7, height: 7)
                .phaseAnimator(blinking ? [1.0, 0.3] : [1.0]) { dot, value in dot.opacity(value) } animation: { _ in .easeInOut(duration: 0.5) }
            Text(status)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(.white)
                .contentTransition(.opacity)
        }
        .padding(.leading, 12)
        .padding(.trailing, 14)
        .frame(height: 32)
        .background {
            if holding {
                Capsule().fill(tone)
            } else {
                Capsule().fill(.black.opacity(0.5)).background(.ultraThinMaterial, in: Capsule())
            }
        }
        .fixedSize()
        .animation(.easeOut(duration: 0.3), value: status)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
    }

    // MARK: What it read

    private func readCard(width: CGFloat) -> some View {
        let shown = flow.phase == .read
        let found = flow.found ?? ReceiptReader.Found()
        let amount = found.amount.map { store.inr($0).replacingOccurrences(of: "₹", with: "") } ?? "—"
        let fields: [(String, String)] = [
            ("Date", found.when ?? "Today"),
            ("GST", found.tax.map { store.inr($0) } ?? "—"),
            ("Category", (found.category ?? .other).label),
        ]
        return Button {
            if let result = flow.result { use(result) }
        } label: {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Image(systemName: found.amount == nil ? "exclamationmark" : "checkmark")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(found.amount == nil ? Till.bad : tone))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(found.title ?? "Your \(flow.kind.title.lowercased())")
                            .font(.system(size: 17, weight: .semibold))
                            .tracking(-0.17)
                            .foregroundStyle(.white)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(found.place ?? "Check the details before you save")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.white.opacity(0.6))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text("₹").font(.system(size: 15)).foregroundStyle(.white.opacity(0.6))
                        Text(amount)
                            .font(.system(size: 24, weight: .medium, design: .monospaced))
                            .tracking(-0.72)
                            .monospacedDigit()
                            .foregroundStyle(.white)
                    }
                    .lineLimit(1)
                    .fixedSize()
                }
                Rectangle().fill(.white.opacity(0.1)).frame(height: 1).padding(.top, 14)
                HStack(alignment: .top, spacing: 0) {
                    ForEach(Array(fields.enumerated()), id: \.offset) { i, field in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(field.0).font(.system(size: 11.5, weight: .medium)).foregroundStyle(.white.opacity(0.55))
                            Text(field.1)
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(.white)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(width: (width - 32) * (i == 0 ? 0.43 : 0.285), alignment: .leading)
                        // Types itself in, one field after another.
                        .mask(alignment: .leading) {
                            Rectangle().scaleEffect(x: shown || reduced ? 1 : 0, anchor: .leading)
                                .animation(shown ? Animation.linear(duration: 0.4).delay(0.2 + Double(i) * 0.12) : nil, value: shown)
                        }
                    }
                }
                .padding(.top, 12)
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 14)
            .frame(width: width)
            .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Color(red: 20 / 255, green: 20 / 255, blue: 22 / 255).opacity(0.9)))
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(.white.opacity(0.14), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.8), radius: 25, y: 20)
        }
        .buttonStyle(TillPress(scale: 0.98))
        .opacity(shown ? 1 : 0)
        .scaleEffect(shown ? 1 : 0.96)
        .offset(y: shown ? 0 : 30)
        .allowsHitTesting(shown)
        .accessibilityHidden(!shown)
        .accessibilityHint("Fills in the payment")
    }

    // MARK: Bottom

    private func bottomArea(size: CGSize, shutterY: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(stops: [.init(color: .black.opacity(0), location: 0), .init(color: .black.opacity(0.72), location: 0.3), .init(color: .black, location: 0.7)],
                           startPoint: .top, endPoint: .bottom)
                .frame(width: size.width, height: size.height - shutterY + 130)
                .position(x: size.width / 2, y: shutterY - 130 + (size.height - shutterY + 130) / 2)
                .allowsHitTesting(false)
            modeRow(width: size.width).position(x: size.width / 2, y: shutterY - 73)
            // The library until a page is taken (and again while looking for another), then the pages.
            if flow.pages.isEmpty || flow.phase == .search {
                PhotosPicker(selection: $photo, matching: .images) { ScanLibraryLabel(busy: readingPhoto) }
                    .buttonStyle(.plain)
                    .disabled(readingPhoto)
                    .accessibilityLabel(readingPhoto ? "Reading the photo" : "Choose a photo")
                    .position(x: 54, y: shutterY + 6)
                    .opacity(flow.access == .denied ? 0 : 1)
            } else {
                pageStack.position(x: 54, y: shutterY)
            }
            shutterButton.position(x: size.width / 2, y: shutterY)
            useButton.position(x: size.width - 28 - 44, y: shutterY)
        }
        .frame(width: size.width, height: size.height)
    }

    /// INVOICE · BILL · RECEIPT, the picked one in the middle.
    private func modeRow(width: CGFloat) -> some View {
        let gap: CGFloat = 18
        let index = flow.kind.rawValue
        let before = ScanKind.allCases.prefix(index).reduce(0) { $0 + $1.width + gap }
        let middle = before + flow.kind.width / 2
        return HStack(spacing: gap) {
            ForEach(ScanKind.allCases) { kind in
                Button { flow.pick(kind) } label: {
                    Text(kind.title.uppercased())
                        .font(.system(size: 13, weight: .semibold))
                        .tracking(0.78)
                        .foregroundStyle(kind == flow.kind ? tone : .white.opacity(0.62))
                        .frame(width: kind.width, height: 34)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(kind == flow.kind ? .isSelected : [])
            }
        }
        .fixedSize()
        .offset(x: width / 2 - middle)
        .frame(width: width, height: 34, alignment: .leading)
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.22), .init(color: .black, location: 0.78), .init(color: .clear, location: 1)],
                             startPoint: .leading, endPoint: .trailing))
        .animation(reduced ? .easeOut(duration: 0.2) : .timingCurve(0.3, 1.35, 0.5, 1, duration: 0.5), value: flow.kind)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("What you're scanning")
    }

    /// The pages taken so far, fanned, the newest on top.
    private var pageStack: some View {
        let count = flow.pages.count
        let thumb = RoundedRectangle(cornerRadius: 6, style: .continuous)
        return ZStack(alignment: .topTrailing) {
            ZStack {
                thumb.fill(Color(hex: 0xBFB9AE)).frame(width: 44, height: 58)
                    .overlay(thumb.strokeBorder(.white.opacity(0.9), lineWidth: 1.5))
                    .rotationEffect(.degrees(-9)).offset(x: -3, y: 1)
                thumb.fill(Color(hex: 0xCFC9BE)).frame(width: 44, height: 58)
                    .overlay(thumb.strokeBorder(.white.opacity(0.9), lineWidth: 1.5))
                    .rotationEffect(.degrees(5))
                ZStack {
                    thumb.fill(Color(hex: 0xD9D4CB))
                    if let last = flow.pages.last {
                        Image(uiImage: last).resizable().scaledToFill()
                    }
                }
                .frame(width: 44, height: 58)
                .clipShape(thumb)
                .overlay(thumb.strokeBorder(.white.opacity(0.9), lineWidth: 1.5))
                .keyframeAnimator(initialValue: 0.0, trigger: count) { view, land in
                    view.scaleEffect(1 + 0.4 * land).rotationEffect(.degrees(-8 * land))
                } keyframes: { _ in
                    KeyframeTrack {
                        MoveKeyframe(count == 0 || reduced ? 0.0 : 1.0)
                        SpringKeyframe(0.0, duration: 0.45, spring: Spring(response: 0.45, dampingRatio: 0.55))
                    }
                }
            }
            .opacity(count == 0 ? 0.3 : 1)
            .frame(width: 52, height: 62)
            if count > 0 {
                Text("\(count)")
                    .font(.system(size: 12, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .frame(minWidth: 22, minHeight: 22)
                    .background(Circle().fill(tone))
                    .background(Circle().fill(.black).padding(-2))
                    .offset(x: 6, y: -6)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(count == 1 ? "1 page scanned" : "\(count) pages scanned")
    }

    private var shutterButton: some View {
        TimelineView(.animation(minimumInterval: nil, paused: flow.phase != .lock || !flow.auto)) { timeline in
            let fill = flow.ringFill(at: timeline.date)
            Button { flow.shutter() } label: {
                ZStack {
                    Circle().strokeBorder(.white, lineWidth: 4)
                    Circle()
                        .inset(by: 2.25)
                        .trim(from: 0, to: fill)
                        .stroke(tone, style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .opacity(fill > 0 ? 1 : 0)
                    Circle()
                        .fill(.white)
                        .frame(width: 66, height: 66)
                        .scaleEffect(flow.phase == .flash ? 0.86 : 1)
                        .overlay {
                            if flow.phase == .read {
                                Image(systemName: "arrow.counterclockwise").font(.system(size: 20, weight: .semibold)).foregroundStyle(Till.ground)
                            }
                        }
                }
                .frame(width: 84, height: 84)
                .contentShape(Circle())
            }
            .buttonStyle(TillPress(scale: 0.92))
            .disabled(!flow.canShoot)
            .accessibilityLabel(flow.phase == .read ? "Scan again" : "Take scan")
        }
    }

    private var useButton: some View {
        let ready = flow.phase == .read && flow.result != nil
        return Button {
            if let result = flow.result { use(result) }
        } label: {
            HStack(spacing: 8) {
                Text("Use").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                Image(systemName: "arrow.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(ready ? .white : Till.ground)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(ready ? tone : .white))
            }
            .padding(.leading, 16)
            .padding(.trailing, 8)
            .frame(height: 44)
            .background(Capsule().fill(.white.opacity(0.14)))
        }
        .buttonStyle(TillPress(scale: 0.94))
        .opacity(ready ? 1 : 0.45)
        .disabled(!ready)
        .fixedSize()
        .animation(.snappy, value: ready)
        .accessibilityHint("Fills in the payment from this scan")
    }

    private func use(_ result: ScanResult) {
        flow.end()
        onFinish(result)
    }
}

// MARK: - Reading the page

/// Reads a bill or receipt on the phone with Vision: the shop, where it is, when, the total, the GST
/// and a best guess at the category.
enum ReceiptReader {
    struct Found: Sendable {
        var title: String? = nil
        var amount: Int? = nil
        var place: String? = nil
        var when: String? = nil
        var tax: Int? = nil
        var category: Category? = nil
    }

    static func read(_ data: Data) async -> Found {
        await Task.detached(priority: .userInitiated) { () -> Found in
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            let handler = VNImageRequestHandler(data: data, options: [:])
            do { try handler.perform([request]) } catch { return Found() }
            // Top of the receipt first.
            let observations = (request.results ?? []).sorted { $0.boundingBox.minY > $1.boundingBox.minY }
            return parse(observations.compactMap { $0.topCandidates(1).first?.string })
        }.value
    }

    private nonisolated static let skip = ["invoice", "receipt", "bill", "gst", "tax", "welcome", "order", "date", "table", "phone", "tel", "cashier"]

    /// Prefers the amount next to "grand total", "total" and similar; otherwise the largest money-looking number.
    nonisolated static func parse(_ lines: [String]) -> Found {
        let numbers = lines.map(amounts(in:))
        var best: Int?
        let keys = ["grand total", "net payable", "amount payable", "total amount", "to pay", "net amount", "total", "amount due", "amount"]
        search: for key in keys {
            for (index, line) in lines.enumerated() {
                let lower = line.lowercased()
                guard lower.contains(key), !lower.contains("subtotal"), !lower.contains("sub total") else { continue }
                // The figure is often on the same line, or the next one when the receipt is in columns.
                let nearby = numbers[index] + (index + 1 < lines.count ? numbers[index + 1] : [])
                if let value = nearby.map(\.value).filter({ $0 > 0 && $0 < 1_000_000 }).max() {
                    best = value
                    break search
                }
            }
        }
        if best == nil {
            let all = numbers.flatMap { $0 }.filter { $0.value > 0 && $0.value < 1_000_000 }
            best = (all.filter(\.money).map(\.value).max()) ?? all.map(\.value).filter { $0 < 100_000 }.max()
        }
        let titleIndex = lines.prefix(6).firstIndex { line in
            let letters = line.filter(\.isLetter).count
            let lower = line.lowercased()
            return letters >= 3 && Double(letters) / Double(max(1, line.count)) > 0.6 && !skip.contains { lower.contains($0) }
        }
        // The address is usually the line or two under the name.
        let place = titleIndex.flatMap { index in
            lines.dropFirst(index + 1).prefix(3).first { line in
                let lower = line.lowercased()
                return line.filter(\.isLetter).count >= 6 && !skip.contains { lower.contains($0) } && !lower.contains("gstin")
            }
        }
        let text = lines.joined(separator: "  ")
        return Found(title: titleIndex.map { lines[$0].trimmingCharacters(in: .whitespaces).capitalized },
                     amount: best,
                     place: place?.trimmingCharacters(in: .whitespaces),
                     when: when(in: text),
                     tax: tax(in: lines),
                     category: category(in: text))
    }

    /// The lines worth marking on the paper while it holds still, with their labels.
    nonisolated static func marks(in lines: [String]) -> [(index: Int, label: String)] {
        let found = parse(lines)
        var marks: [(index: Int, label: String)] = []
        if let title = found.title, let i = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces).capitalized == title }) {
            marks.append((i, String(title.prefix(18))))
        }
        if let i = lines.firstIndex(where: { day(in: $0) != nil }), let d = day(in: lines[i]) {
            marks.append((i, "\(d.day) \(months[d.month - 1])"))
        }
        if let total = found.amount, let i = lines.lastIndex(where: { line in amounts(in: line).contains { $0.value == total } }) {
            marks.append((i, "₹\(total)"))
        }
        return marks
    }

    /// Numbers in a line, flagging the ones that look like money (decimals or a rupee sign).
    nonisolated static func amounts(in line: String) -> [(value: Int, money: Bool)] {
        guard let regex = try? NSRegularExpression(pattern: #"(\d{1,3}(?:,\d{2,3})+|\d+)(?:\.(\d{1,2}))?"#) else { return [] }
        let text = line as NSString
        let hasRupee = line.contains("₹") || line.lowercased().contains("rs") || line.lowercased().contains("inr")
        return regex.matches(in: line, range: NSRange(location: 0, length: text.length)).compactMap { match in
            let whole = text.substring(with: match.range(at: 1)).replacingOccurrences(of: ",", with: "")
            // A long run of digits is a GSTIN, an invoice or a bank reference, never an amount (and is too big for one).
            guard whole.count <= 9, let base = Double(whole) else { return nil }
            var fraction = 0.0
            let decimals = match.range(at: 2)
            if decimals.location != NSNotFound, let value = Double("0." + text.substring(with: decimals)) { fraction = value }
            return (value: Int((base + fraction).rounded()), money: decimals.location != NSNotFound || hasRupee)
        }
    }

    private nonisolated static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    /// A date as 22/11/2026, 22-11-26 or 22 Nov 2026 (day first, as Indian bills print it).
    nonisolated static func day(in text: String) -> (day: Int, month: Int, year: Int?)? {
        let ns = text as NSString
        let all = NSRange(location: 0, length: ns.length)
        if let regex = try? NSRegularExpression(pattern: #"(?<!\d)(\d{1,2})[/\-.](\d{1,2})[/\-.](\d{2,4})(?!\d)"#),
           let m = regex.firstMatch(in: text, range: all),
           let d = Int(ns.substring(with: m.range(at: 1))), let mo = Int(ns.substring(with: m.range(at: 2))),
           let y = Int(ns.substring(with: m.range(at: 3))), (1...31).contains(d), (1...12).contains(mo) {
            return (d, mo, y < 100 ? 2000 + y : y)
        }
        if let regex = try? NSRegularExpression(pattern: #"(?<!\d)(\d{1,2})[\s\-]*(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\.?[\s\-,']*(\d{4}|\d{2}(?!\d))?"#, options: .caseInsensitive),
           let m = regex.firstMatch(in: text, range: all),
           let d = Int(ns.substring(with: m.range(at: 1))), (1...31).contains(d) {
            let name = ns.substring(with: m.range(at: 2)).lowercased()
            guard let mo = months.firstIndex(where: { $0.lowercased() == name }) else { return nil }
            let yearRange = m.range(at: 3)
            let y = yearRange.location == NSNotFound ? nil : Int(ns.substring(with: yearRange)).map { $0 < 100 ? 2000 + $0 : $0 }
            return (d, mo + 1, y)
        }
        return nil
    }

    /// "22 Nov 2026 · 21:48", from whatever date and time the bill prints.
    nonisolated static func when(in text: String) -> String? {
        guard let d = day(in: text) else { return nil }
        var out = "\(d.day) \(months[d.month - 1])"
        if let y = d.year { out += " \(y)" }
        let ns = text as NSString
        if let regex = try? NSRegularExpression(pattern: #"(?<![\d.])([01]?\d|2[0-3]):([0-5]\d)(?!\d)"#),
           let m = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) {
            out += " · \(ns.substring(with: m.range(at: 1))):\(ns.substring(with: m.range(at: 2)))"
        }
        return out
    }

    /// The tax on the bill: CGST and SGST (or IGST, GST, VAT) added up, skipping the GSTIN and the rates.
    nonisolated static func tax(in lines: [String]) -> Int? {
        guard let regex = try? NSRegularExpression(pattern: #"(\d+\.\d{1,2})(?!\d*\s*%)"#) else { return nil }
        var sum = 0.0
        var any = false
        for line in lines {
            let lower = line.lowercased()
            guard ["gst", "vat", "tax"].contains(where: lower.contains),
                  !lower.contains("gstin"), !lower.contains("total"), !lower.contains("incl") else { continue }
            let ns = line as NSString
            if let last = regex.matches(in: line, range: NSRange(location: 0, length: ns.length)).last,
               let value = Double(ns.substring(with: last.range(at: 1))) {
                sum += value
                any = true
            }
        }
        return any && sum > 0 && sum < 1_000_000 ? Int(sum.rounded()) : nil
    }

    private nonisolated static let kinds: [(Category, [String])] = [
        (.fuel, ["petrol", "diesel", "fuel", "filling station", "hpcl", "bpcl", "indian oil"]),
        (.health, ["pharma", "medical", "chemist", "clinic", "hospital", "diagnostic"]),
        (.groceries, ["supermarket", "grocer", "kirana", "provision", "vegetable", "mart"]),
        (.drinks, ["beer", "wine", "pub ", "brewery", "taproom", "cocktail", "whisky"]),
        (.stay, ["hotel", "resort", "hostel", "room charge", "homestay"]),
        (.travel, ["taxi", "toll", "parking", "metro", "railway", "airline"]),
        (.food, ["cafe", "café", "coffee", "chai", "restaurant", "kitchen", "bistro", "bakery", "biryani", "pizza", "burger", "thali", "dosa", "meal", "croissant"]),
        (.shopping, ["fashion", "apparel", "footwear", "garments", "retail"]),
    ]

    /// A guess from the words on the bill, when the shop isn't one the app knows.
    nonisolated static func category(in text: String) -> Category? {
        let lower = text.lowercased()
        return kinds.first { $0.1.contains { lower.contains($0) } }?.0
    }
}
