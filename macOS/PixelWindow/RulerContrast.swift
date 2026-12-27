import AppKit
import CoreVideo
import OSLog
import ScreenCaptureKit

enum TickTone: Equatable {
    case twoTone, light, dark
}

enum TickContrast: String, CaseIterable {
    case twoTone, automatic, localAutomatic, light, dark

    var isAutomatic: Bool { self == .automatic || self == .localAutomatic }

    var title: String {
        switch self {
        case .twoTone: "Two-Tone"
        case .automatic: "Automatic"
        case .localAutomatic: "Automatic (Local)"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var fallback: TickTone {
        switch self {
        case .twoTone, .automatic, .localAutomatic: .twoTone
        case .light: .light
        case .dark: .dark
        }
    }
}

struct RulerCaptureFrame: Sendable {
    let width: Int
    let height: Int
    private let stride: Int
    private let bytes: [UInt8]

    init?(_ pixels: CVPixelBuffer) {
        guard CVPixelBufferGetPixelFormatType(pixels) == kCVPixelFormatType_32BGRA,
              CVPixelBufferLockBaseAddress(pixels, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
        width = CVPixelBufferGetWidth(pixels)
        height = CVPixelBufferGetHeight(pixels)
        stride = CVPixelBufferGetBytesPerRow(pixels)
        guard width > 0, height > 0, stride >= width * 4,
              let address = CVPixelBufferGetBaseAddress(pixels) else { return nil }
        bytes = Array(UnsafeBufferPointer(start: address.assumingMemoryBound(to: UInt8.self), count: stride * height))
    }

    func rgb(x: Int, y: Int) -> (red: CGFloat, green: CGFloat, blue: CGFloat)? {
        let index = y * stride + x * 4
        let alpha = CGFloat(bytes[index + 3])
        guard alpha >= 242 else { return nil }
        return (CGFloat(bytes[index + 2]) / alpha, CGFloat(bytes[index + 1]) / alpha, CGFloat(bytes[index]) / alpha)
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
    private(set) var frame: RulerCaptureFrame?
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
              status == SCFrameStatus.complete.rawValue || status == SCFrameStatus.started.rawValue,
              let sample = RulerCaptureFrame(pixels) else {
            return
        }

        Task { @MainActor [weak self] in
            guard let self, !didStop, region != nil else { return }
            if !hasReceivedFrame {
                hasReceivedFrame = true
                Self.logger.notice("Received first cropped ruler frame")
            }
            frame = sample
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
    private let visibleFraction: CGFloat
    private let tint: (red: CGFloat, green: CGFloat, blue: CGFloat)

    init(frame: CGRect, capturedArea: CGRect, fill: NSColor, opacity: CGFloat) {
        self.frame = frame
        self.capturedArea = capturedArea
        visibleFraction = 1 - opacity
        let rgb = fill.usingColorSpace(.sRGB)
        tint = ((rgb?.redComponent ?? 0) * opacity, (rgb?.greenComponent ?? 0) * opacity,
                (rgb?.blueComponent ?? 0) * opacity)
    }

    func tone(in sample: RulerCaptureFrame, previous: TickTone?) -> TickTone? {
        let area = frame.intersection(capturedArea)
        guard !area.isEmpty else { return nil }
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
        return tone(in: sample, at: points, previous: previous)
    }

    func localTone(in sample: RulerCaptureFrame, over rect: CGRect) -> TickTone? {
        let area = rect.intersection(capturedArea)
        guard !area.isEmpty else { return nil }
        // A small neighborhood keeps isolated pixels from flipping an entire mark or glyph.
        let fractions: [CGFloat] = [0.2, 0.5, 0.8]
        let points = fractions.flatMap { x in
            fractions.map { y in
                CGPoint(x: area.minX + x * area.width, y: area.minY + y * area.height)
            }
        }
        return tone(in: sample, at: points, previous: nil)
    }

    private func tone(in sample: RulerCaptureFrame, at points: [CGPoint], previous: TickTone?) -> TickTone? {
        let values = points.compactMap { point -> CGFloat? in
            let x = min(sample.width - 1, Int((point.x - capturedArea.minX) / capturedArea.width * CGFloat(sample.width)))
            let y = min(sample.height - 1, Int((capturedArea.maxY - point.y) / capturedArea.height * CGFloat(sample.height)))
            guard let pixel = sample.rgb(x: x, y: y) else { return nil }
            return 0.2126 * linear(pixel.red * visibleFraction + tint.red)
                + 0.7152 * linear(pixel.green * visibleFraction + tint.green)
                + 0.0722 * linear(pixel.blue * visibleFraction + tint.blue)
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

    private func linear(_ channel: CGFloat) -> CGFloat {
        channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
    }
}

@MainActor
struct LocalRulerContrast {
    let backdrop: RulerBackdrop
    let sample: RulerCaptureFrame

    func tone(over rect: CGRect) -> TickTone? {
        backdrop.localTone(in: sample, over: rect)
    }
}
