import AppKit
import CoreImage
import GliderCore
import ScreenCaptureKit
import UniformTypeIdentifiers
import VideoToolbox
import Vision

struct Frame {
    let mapping: ScreenMapping
    let image: CGImage
    let display: CGDirectDisplayID
    var jpeg: Data? { ScreenCapturer.jpeg(image, quality: 0.65) }
    func jpeg(quality: Double) -> Data? { ScreenCapturer.jpeg(image, quality: quality) }
    func scaled(maxSide: Int) -> Frame {
        let curMax = max(image.width, image.height)
        guard curMax > maxSide else { return self }
        let (w, h) = ScreenMapping.imageSize(
            displayWidth: mapping.displayWidth, displayHeight: mapping.displayHeight, maxSide: maxSide)
        guard w > 0, h > 0,
            let ctx = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return self }
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let img = ctx.makeImage() else { return self }
        return Frame(
            mapping: ScreenMapping(
                displayX: mapping.displayX, displayY: mapping.displayY,
                displayWidth: mapping.displayWidth, displayHeight: mapping.displayHeight,
                imageWidth: img.width, imageHeight: img.height),
            image: img, display: display)
    }
    func crop(_ rect: CGRect?) throws -> Frame {
        guard let r = rect else { return self }
        let a = mapping.toImage(screenX: r.minX, screenY: r.minY)
        let b = mapping.toImage(screenX: r.maxX, screenY: r.maxY)
        let area = CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y).integral
            .intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard area.width >= 32, area.height >= 32, let img = image.cropping(to: area) else {
            throw CaptureError.noDisplay
        }
        let origin = mapping.toScreen(imageX: area.minX - 0.5, imageY: area.minY - 0.5)
        let end = mapping.toScreen(imageX: area.maxX - 0.5, imageY: area.maxY - 0.5)
        return Frame(
            mapping: ScreenMapping(
                displayX: origin.x, displayY: origin.y, displayWidth: end.x - origin.x,
                displayHeight: end.y - origin.y, imageWidth: img.width, imageHeight: img.height), image: img,
            display: display)
    }
    func fingerprint(around p: CGPoint?) -> [UInt8] {
        guard let p else { return ScreenCapturer.signature(image, w: 128, h: 80) }
        let loc = mapping.toImage(screenX: p.x, screenY: p.y)
        let r = CGRect(x: loc.x - 48, y: loc.y - 32, width: 96, height: 64).integral.intersection(
            CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let img = image.cropping(to: r) else { return [] }
        return ScreenCapturer.signature(img, w: 48, h: 32)
    }
}

enum CaptureError: Error, LocalizedError {
    case noPermission, noDisplay
    case failed(String)
    var errorDescription: String? {
        switch self {
        case .noPermission: return "Screen Recording is required for visual commands."
        case .noDisplay: return "No matching display. Try again."
        case .failed(let why): return why
        }
    }
}

/// Keep only the newest completed surface. Conversion and JPEG compression are demand-driven.
private final class LatestSurface: NSObject, SCStreamOutput, SCStreamDelegate {
    private let lock = NSLock()
    private var buffer: CVPixelBuffer?
    private var ended = false
    func stream(_ stream: SCStream, didStopWithError error: Error) {
        lock.withLock {
            ended = true
            buffer = nil
        }
    }
    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sample.isValid,
            let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
            let status = attachments.first?[.status] as? Int,
            status == SCFrameStatus.complete.rawValue, let pixel = sample.imageBuffer
        else { return }
        lock.withLock { buffer = pixel }
    }
    var current: CVPixelBuffer? { lock.withLock { ended ? nil : buffer } }
    var stopped: Bool { lock.withLock { ended } }
}

@MainActor final class ScreenCapturer {
    private var stream: SCStream?
    private var sink: LatestSurface?
    private var screen: CGDirectDisplayID?
    private var size: CGRect = .zero
    private var activePrivateBundle: String?
    private var generation = 0
    private let context = CIContext(options: [.cacheIntermediates: false])
    /// When set, Private Mode restricts screen capture exclusively to this single app's windows.
    var privateBundleID: String?
    nonisolated static var hasPermission: Bool { CGPreflightScreenCaptureAccess() }
    nonisolated static func requestPermission() { _ = CGRequestScreenCaptureAccess() }
    func stop() {
        generation += 1
        let old = stream
        stream = nil
        sink = nil
        screen = nil
        if let old { Task { try? await old.stopCapture() } }
    }
    func capture(fresh: Bool = false) async throws -> Frame {
        guard Self.hasPermission else { throw CaptureError.noPermission }
        let id = Self.displayUnderPointer()
        let bounds = CGDisplayBounds(id)
        let (w, h) = ScreenMapping.imageSize(
            displayWidth: bounds.width, displayHeight: bounds.height, maxSide: 1280)
        func frame(_ image: CGImage) -> Frame {
            Frame(
                mapping: ScreenMapping(
                    displayX: bounds.minX, displayY: bounds.minY, displayWidth: bounds.width,
                    displayHeight: bounds.height, imageWidth: image.width, imageHeight: image.height),
                image: image, display: id)
        }
        if !fresh, screen == id, bounds == size, activePrivateBundle == privateBundleID, let pixel = sink?.current {
            var fast: CGImage?
            if VTCreateCGImageFromCVPixelBuffer(pixel, options: nil, imageOut: &fast) == noErr, let fast {
                return frame(fast)
            }
            let ci = CIImage(cvPixelBuffer: pixel)
            if let img = context.createCGImage(ci, from: ci.extent) { return frame(img) }
        }
        let restart = screen != id || size != bounds || activePrivateBundle != privateBundleID || sink?.stopped == true
        if restart { stop() }
        let token = generation
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        try Task.checkCancellation()
        guard generation == token, let display = content.displays.first(where: { $0.displayID == id }) else {
            throw CaptureError.noDisplay
        }
        let filter: SCContentFilter
        if let lockedBundle = privateBundleID, !lockedBundle.isEmpty {
            let matching = content.applications.filter {
                $0.bundleIdentifier.caseInsensitiveCompare(lockedBundle) == .orderedSame
            }
            guard !matching.isEmpty else {
                throw CaptureError.failed("Private mode: open or focus \(lockedBundle) on this display.")
            }
            filter = SCContentFilter(display: display, including: matching, exceptingWindows: [])
        } else {
            let me = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
            filter = SCContentFilter(display: display, excludingApplications: me, exceptingWindows: [])
        }
        let config = SCStreamConfiguration()
        config.width = w
        config.height = h
        config.showsCursor = false
        config.minimumFrameInterval = CMTime(value: 1, timescale: 20)
        config.queueDepth = 3
        if restart {
            let output = LatestSurface()
            let active = SCStream(filter: filter, configuration: config, delegate: output)
            do {
                try active.addStreamOutput(
                    output, type: .screen, sampleHandlerQueue: DispatchQueue(label: "glider.frames"))
                try await active.startCapture()
                guard token == generation, !Task.isCancelled else {
                    try? await active.stopCapture()
                    throw CancellationError()
                }
                stream = active
                sink = output
                screen = id
                size = bounds
                activePrivateBundle = privateBundleID
                for _ in 0..<10 where !fresh {
                    if let pixel = output.current {
                        var fast: CGImage?
                        if VTCreateCGImageFromCVPixelBuffer(pixel, options: nil, imageOut: &fast) == noErr,
                            let fast
                        {
                            return frame(fast)
                        }
                        let ci = CIImage(cvPixelBuffer: pixel)
                        if let img = context.createCGImage(ci, from: ci.extent) { return frame(img) }
                    }
                    try await Task.sleep(for: .milliseconds(10))
                }
            } catch is CancellationError { throw CancellationError() } catch
            { /* Snapshot fallback if streaming is unavailable. */  }
        }
        return frame(try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config))
    }
    nonisolated static func displayUnderPointer() -> CGDirectDisplayID {
        let p = CGEvent(source: nil)?.location ?? .zero
        var id: CGDirectDisplayID = 0
        var count: UInt32 = 0
        CGGetDisplaysWithPoint(p, 1, &id, &count)
        return count > 0 ? id : CGMainDisplayID()
    }

    nonisolated static func jpeg(_ image: CGImage, quality: Double) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(
            dest, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }

    /// A 32 x 20 grey thumbnail used to tell whether the screen changed.
    nonisolated static func signature(_ image: CGImage, w: Int = 32, h: Int = 20) -> [UInt8] {
        var pixels = [UInt8](repeating: 0, count: w * h)
        pixels.withUnsafeMutableBytes { buf in
            guard
                let ctx = CGContext(
                    data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            else { return }
            ctx.interpolationQuality = .low
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return pixels
    }

    /// True when the picture is a single flat colour, which is what capture returns without permission.
    nonisolated static func looksBlank(_ signature: [UInt8]) -> Bool {
        guard let first = signature.first else { return true }
        return signature.allSatisfy { abs(Int($0) - Int(first)) < 3 }
    }
}

enum LocalVision {
    static func read(_ frame: Frame) throws -> [Candidate] {
        try recognize(frame, level: .accurate, minTextHeight: 0)
    }
    /// Accurate on-device UI text scan tuned for small 11-12pt sidebar labels and dark-mode apps.
    static func readFast(_ frame: Frame) throws -> [Candidate] {
        try recognize(frame, level: .accurate, minTextHeight: 0.006)
    }
    private static func recognize(
        _ frame: Frame, level: VNRequestTextRecognitionLevel, minTextHeight: Float
    ) throws -> [Candidate] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = level
        request.automaticallyDetectsLanguage = true
        request.recognitionLanguages = ["en-US", "ru-RU", "fr-FR", "es-ES", "de-DE"]
        request.usesLanguageCorrection = false
        if minTextHeight > 0 { request.minimumTextHeight = minTextHeight }
        try VNImageRequestHandler(cgImage: frame.image, options: [:]).perform([request])
        let m = frame.mapping
        let minConfidence: Float = minTextHeight > 0 ? 0.35 : 0.5
        return (request.results ?? []).compactMap { line in
            guard let top = line.topCandidates(1).first, top.confidence >= minConfidence else { return nil }
            let b = line.boundingBox
            return Candidate(
                top.string, .label,
                CGRect(
                    x: m.displayX + b.minX * m.displayWidth,
                    y: m.displayY + (1 - b.maxY) * m.displayHeight, width: b.width * m.displayWidth,
                    height: b.height * m.displayHeight))
        }
    }
    static func warm() {
        guard
            let ctx = CGContext(
                data: nil, width: 640, height: 400, bitsPerComponent: 8, bytesPerRow: 640,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue),
            let image = ctx.makeImage()
        else { return }
        _ = try? read(
            Frame(
                mapping: ScreenMapping(
                    displayX: 0, displayY: 0, displayWidth: 640, displayHeight: 400,
                    imageWidth: 640, imageHeight: 400), image: image, display: 0))
    }
}

/// Long-running work stays on one exact window. A display filter that includes one app can
/// produce different origins in SCStream and SCScreenshotManager on newer macOS versions.
@MainActor final class WindowFeed {
    private let output = LatestSurface()
    private let filter: SCContentFilter
    private let config: SCStreamConfiguration
    private let display: CGDirectDisplayID
    private let bounds: CGRect
    private var stream: SCStream?

    init(pid: pid_t, bounds: CGRect, display: CGDirectDisplayID) async throws {
        guard ScreenCapturer.hasPermission else { throw CaptureError.noPermission }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        try Task.checkCancellation()
        let matches = content.windows.filter {
            $0.owningApplication?.processID == pid && $0.isOnScreen &&
            abs($0.frame.minX - bounds.minX) < 2 && abs($0.frame.minY - bounds.minY) < 2 &&
            abs($0.frame.width - bounds.width) < 2 && abs($0.frame.height - bounds.height) < 2
        }
        guard matches.count == 1, let target = matches.first else {
            throw CaptureError.failed("Couldn’t isolate one visible task window.")
        }
        self.bounds = bounds
        self.display = display
        filter = SCContentFilter(desktopIndependentWindow: target)
        config = SCStreamConfiguration()
        let size = ScreenMapping.imageSize(displayWidth: bounds.width * 2, displayHeight: bounds.height * 2, maxSide: 1280)
        config.width = size.0
        config.height = size.1
        config.ignoreShadowsSingleWindow = true
        config.showsCursor = false
        config.minimumFrameInterval = CMTime(value: 1, timescale: 15)
        config.queueDepth = 3
        let stream = SCStream(filter: filter, configuration: config, delegate: output)
        try stream.addStreamOutput(output, type: .screen, sampleHandlerQueue: DispatchQueue(label: "glider.task.frames"))
        try await stream.startCapture()
        self.stream = stream
    }

    func stop() {
        if let stream { Task { try? await stream.stopCapture() } }
        stream = nil
    }

    func capture(fresh: Bool) async throws -> Frame {
        try Task.checkCancellation()
        guard stream != nil, !output.stopped, ScreenCapturer.hasPermission else { throw CaptureError.noDisplay }
        var buffered: CGImage?
        if !fresh, let pixel = output.current {
            _ = VTCreateCGImageFromCVPixelBuffer(pixel, options: nil, imageOut: &buffered)
        }
        let image: CGImage
        if let buffered { image = buffered }
        else { image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) }
        guard image.width == config.width, image.height == config.height else { throw VisualProblem.moved }
        let mapping = ScreenMapping(displayX: bounds.minX, displayY: bounds.minY,
                                    displayWidth: bounds.width, displayHeight: bounds.height,
                                    imageWidth: image.width, imageHeight: image.height)
        return Frame(mapping: mapping, image: image, display: display)
    }
}
