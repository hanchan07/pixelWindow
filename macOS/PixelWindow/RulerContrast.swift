import AppKit
import CoreVideo
import OSLog
import ScreenCaptureKit

enum TickTone: Equatable {
    case twoTone, light, dark

    var textColor: NSColor { self == .light ? .white : .black }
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
    struct Pixel {
        let red: UInt8
        let green: UInt8
        let blue: UInt8
        let alpha: UInt8
    }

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
        let (byteCount, overflow) = stride.multipliedReportingOverflow(by: height)
        guard (1...RulerCaptureRegion.maximumSampleDimension).contains(width),
              (1...RulerCaptureRegion.maximumSampleDimension).contains(height), stride >= width * 4,
              !overflow, byteCount <= CVPixelBufferGetDataSize(pixels),
              let address = CVPixelBufferGetBaseAddress(pixels) else { return nil }
        bytes = Array(UnsafeBufferPointer(start: address.assumingMemoryBound(to: UInt8.self), count: byteCount))
    }

    func pixel(x: Int, y: Int) -> Pixel? {
        guard (0..<width).contains(x), (0..<height).contains(y) else { return nil }
        let index = y * stride + x * 4
        let alpha = bytes[index + 3]
        guard alpha >= 242 else { return nil }
        return Pixel(red: bytes[index + 2], green: bytes[index + 1], blue: bytes[index], alpha: alpha)
    }
}

struct RulerCaptureRegion: Equatable {
    static let maximumSampleDimension = 256
    let area: CGRect
    let displayFrame: CGRect

    static func regions(for windows: [CGRect], on displays: [(id: CGDirectDisplayID, frame: CGRect)])
        -> [CGDirectDisplayID: RulerCaptureRegion] {
        var result: [CGDirectDisplayID: RulerCaptureRegion] = [:]
        for (id, display) in displays {
            var area = CGRect.null
            for window in windows {
                let intersection = window.intersection(display)
                if !intersection.isEmpty { area = area.union(intersection) }
            }
            if !area.isEmpty {
                result[id] = RulerCaptureRegion(area: area.integral.intersection(display), displayFrame: display)
            }
        }
        return result
    }

    var sourceRect: CGRect {
        CGRect(x: area.minX - displayFrame.minX, y: displayFrame.maxY - area.maxY,
               width: area.width, height: area.height)
    }

    func makeConfiguration() -> SCStreamConfiguration {
        let configuration = SCStreamConfiguration()
        configuration.sourceRect = sourceRect
        let scale = min(1, CGFloat(Self.maximumSampleDimension) / max(area.width, area.height, 1))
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
    private let luminanceByChannel: [(red: CGFloat, green: CGFloat, blue: CGFloat)]

    init(frame: CGRect, capturedArea: CGRect, fill: NSColor, opacity: CGFloat) {
        self.frame = frame
        self.capturedArea = capturedArea
        let visibleFraction = 1 - opacity
        self.visibleFraction = visibleFraction
        let rgb = fill.usingColorSpace(.sRGB)
        let red = (rgb?.redComponent ?? 0) * opacity
        let green = (rgb?.greenComponent ?? 0) * opacity
        let blue = (rgb?.blueComponent ?? 0) * opacity
        tint = (red, green, blue)
        luminanceByChannel = (0...255).map { value in
            let base = CGFloat(value) / 255 * visibleFraction
            return (0.2126 * Self.linear(base + red), 0.7152 * Self.linear(base + green),
                    0.0722 * Self.linear(base + blue))
        }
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
        var values = points.compactMap { luminance(in: sample, at: $0) }
        return tone(of: &values, previous: previous)
    }

    func localTone(in sample: RulerCaptureFrame, over rect: CGRect) -> TickTone? {
        let area = rect.intersection(capturedArea)
        guard !area.isEmpty else { return nil }
        // A small neighborhood keeps isolated pixels from flipping an entire mark or glyph.
        let fractions: [CGFloat] = [0.2, 0.5, 0.8]
        var values: [CGFloat] = []
        values.reserveCapacity(9)
        for x in fractions {
            for y in fractions {
                let point = CGPoint(x: area.minX + x * area.width, y: area.minY + y * area.height)
                if let value = luminance(in: sample, at: point) { values.append(value) }
            }
        }
        return tone(of: &values, previous: nil)
    }

    private func luminance(in sample: RulerCaptureFrame, at point: CGPoint) -> CGFloat? {
        let x = min(sample.width - 1, Int((point.x - capturedArea.minX) / capturedArea.width * CGFloat(sample.width)))
        let y = min(sample.height - 1, Int((capturedArea.maxY - point.y) / capturedArea.height * CGFloat(sample.height)))
        guard let pixel = sample.pixel(x: x, y: y) else { return nil }
        if pixel.alpha == 255 {
            return luminanceByChannel[Int(pixel.red)].red + luminanceByChannel[Int(pixel.green)].green
                + luminanceByChannel[Int(pixel.blue)].blue
        }
        let alpha = CGFloat(pixel.alpha)
        return 0.2126 * Self.linear(CGFloat(pixel.red) / alpha * visibleFraction + tint.red)
            + 0.7152 * Self.linear(CGFloat(pixel.green) / alpha * visibleFraction + tint.green)
            + 0.0722 * Self.linear(CGFloat(pixel.blue) / alpha * visibleFraction + tint.blue)
    }

    private func tone(of values: inout [CGFloat], previous: TickTone?) -> TickTone? {
        guard !values.isEmpty else { return nil }
        values.sort()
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

    private static func linear(_ channel: CGFloat) -> CGFloat {
        channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
    }
}

@MainActor
struct LocalRulerContrast {
    struct Sample {
        let backdrop: RulerBackdrop
        let frame: RulerCaptureFrame

        func overlap(with rect: CGRect) -> CGFloat {
            let intersection = backdrop.capturedArea.intersection(rect)
            return intersection.width * intersection.height
        }
    }

    let samples: [Sample]

    func uniformTone(previous: TickTone?) -> TickTone? {
        guard let ruler = samples.first?.backdrop.frame,
              let sample = samples.max(by: { $0.overlap(with: ruler) < $1.overlap(with: ruler) }) else { return nil }
        return sample.backdrop.tone(in: sample.frame, previous: previous)
    }

    func tone(over rect: CGRect) -> TickTone? {
        // At a display boundary, follow the display that contains most of the mark.
        guard let sample = samples.max(by: { $0.overlap(with: rect) < $1.overlap(with: rect) }) else { return nil }
        return sample.backdrop.localTone(in: sample.frame, over: rect)
    }
}
