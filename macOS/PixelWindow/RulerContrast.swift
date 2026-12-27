import AppKit
import OSLog
import ScreenCaptureKit
import VideoToolbox

enum TickTone: Equatable {
    case twoTone, light, dark
}

enum TickContrast: String, CaseIterable {
    case twoTone, automatic, light, dark

    var title: String {
        switch self {
        case .twoTone: "Two-Tone"
        case .automatic: "Automatic"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var fallback: TickTone {
        switch self {
        case .twoTone, .automatic: .twoTone
        case .light: .light
        case .dark: .dark
        }
    }
}

struct RulerCaptureRegion: Equatable {
    let area: CGRect
    let displayFrame: CGRect

    var sourceRect: CGRect {
        CGRect(x: area.minX - displayFrame.minX, y: displayFrame.maxY - area.maxY,
               width: area.width, height: area.height)
    }

    func makeConfiguration() -> SCStreamConfiguration {
        let configuration = SCStreamConfiguration()
        configuration.sourceRect = sourceRect
        let scale = min(1, 256 / max(area.width, area.height, 1))
        configuration.width = max(2, Int((area.width * scale).rounded()))
        configuration.height = max(2, Int((area.height * scale).rounded()))
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.preservesAspectRatio = false
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 2)
        configuration.showsCursor = false
        configuration.capturesAudio = false
        configuration.colorSpaceName = CGColorSpace.sRGB
        return configuration
    }
}

@MainActor
final class RulerScreenCapture: NSObject, SCStreamOutput, SCStreamDelegate {
    private static let frameQueue = DispatchQueue(label: "local.pixelwindow.contrast")
    private static let logger = Logger(subsystem: "local.pixelwindow", category: "Automatic Contrast")
    private var stream: SCStream?
    private var hasReceivedFrame = false
    private(set) var frame: NSBitmapImageRep?
    private(set) var region: RulerCaptureRegion?
    private(set) var didStop = false
    private(set) var stopError: (any Error)?

    func start(filter: SCContentFilter, region: RulerCaptureRegion) async throws {
        let stream = SCStream(filter: filter, configuration: region.makeConfiguration(), delegate: self)
        self.stream = stream
        self.region = region
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: Self.frameQueue)
        Self.logger.notice("Starting cropped ruler capture")
        try await stream.startCapture()
    }

    func update(to region: RulerCaptureRegion) async throws {
        guard let stream, self.region != region else { return }
        self.region = nil
        frame = nil
        try await stream.updateConfiguration(region.makeConfiguration())
        self.region = region
    }

    func stop() async {
        didStop = true
        frame = nil
        region = nil
        if let stream {
            self.stream = nil
            try? await stream.stopCapture()
            try? stream.removeStreamOutput(self, type: .screen)
        }
    }

    nonisolated func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer,
                            of type: SCStreamOutputType) {
        guard type == .screen, buffer.isValid, let pixels = buffer.imageBuffer,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
              let status = attachments.first?[.status] as? Int,
              status == SCFrameStatus.complete.rawValue || status == SCFrameStatus.started.rawValue else {
            return
        }

        var image: CGImage?
        guard VTCreateCGImageFromCVPixelBuffer(pixels, options: nil, imageOut: &image) == noErr,
              let image else { return }
        Task { @MainActor [weak self] in
            guard let self, !didStop, region != nil else { return }
            if !hasReceivedFrame {
                hasReceivedFrame = true
                Self.logger.notice("Received first cropped ruler frame")
            }
            frame = NSBitmapImageRep(cgImage: image)
        }
    }

    nonisolated func stream(_ stream: SCStream, didStopWithError error: any Error) {
        Task { @MainActor [weak self] in
            let failure = error as NSError
            Self.logger.notice("Ruler capture stopped with error \(failure.domain, privacy: .public) \(failure.code)")
            self?.didStop = true
            self?.frame = nil
            self?.stopError = error
        }
    }
}

@MainActor
struct RulerBackdrop {
    let frame: CGRect
    let capturedArea: CGRect
    let fill: NSColor
    let opacity: CGFloat

    func tone(in bitmap: NSBitmapImageRep, previous: TickTone?) -> TickTone? {
        let area = frame.intersection(capturedArea)
        guard !area.isEmpty, bitmap.pixelsWide > 0, bitmap.pixelsHigh > 0 else { return nil }
        let inset = area.insetBy(dx: min(5, area.width / 4), dy: min(5, area.height / 4))
        let points = (1...7).flatMap { index in
            let fraction = CGFloat(index) / 8
            let x = inset.minX + inset.width * fraction
            let y = inset.minY + inset.height * fraction
            return [
                CGPoint(x: x, y: inset.minY), CGPoint(x: x, y: inset.maxY),
                CGPoint(x: inset.minX, y: y), CGPoint(x: inset.maxX, y: y),
            ]
        }
        let values = points.compactMap { point -> CGFloat? in
            let x = min(bitmap.pixelsWide - 1,
                        Int((point.x - capturedArea.minX) / capturedArea.width * CGFloat(bitmap.pixelsWide)))
            let y = min(bitmap.pixelsHigh - 1,
                        Int((capturedArea.maxY - point.y) / capturedArea.height * CGFloat(bitmap.pixelsHigh)))
            guard let pixel = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB),
                  pixel.alphaComponent >= 0.95 else { return nil }
            let tinted = NSColor(srgbRed: pixel.redComponent * (1 - opacity) + fill.redComponent * opacity,
                                 green: pixel.greenComponent * (1 - opacity) + fill.greenComponent * opacity,
                                 blue: pixel.blueComponent * (1 - opacity) + fill.blueComponent * opacity,
                                 alpha: 1)
            return luminance(of: tinted)
        }.sorted()

        guard !values.isEmpty else { return nil }
        let middle = values.count / 2
        let median = (values[(values.count - 1) / 2] + values[middle]) / 2
        // Favor white on shaded backgrounds and hold the previous choice near the cutoff.
        let cutoff: CGFloat = 0.27
        switch previous {
        case .light where median < cutoff + 0.015: return .light
        case .dark where median > cutoff - 0.015: return .dark
        default: return median < cutoff ? .light : .dark
        }
    }

    private func luminance(of color: NSColor) -> CGFloat {
        func linear(_ channel: CGFloat) -> CGFloat {
            channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(color.redComponent) + 0.7152 * linear(color.greenComponent)
            + 0.0722 * linear(color.blueComponent)
    }
}
