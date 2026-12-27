import AppKit
import CoreVideo

@main
@MainActor
struct RulerContrastChecks {
    static func main() {
        precondition(TickContrast.light.fallback.textColor == .white)
        precondition(TickContrast.dark.fallback.textColor == .black)
        precondition(TickContrast.twoTone.fallback.textColor == .black)

        let leftDisplay = CGRect(x: -800, y: 60, width: 800, height: 600)
        let rightDisplay = CGRect(x: 0, y: 0, width: 1000, height: 720)
        let ruler = CGRect(x: -120, y: 100, width: 320, height: 200)
        let regions = RulerCaptureRegion.regions(for: [ruler], on: [(1, leftDisplay), (2, rightDisplay)])

        precondition(regions.count == 2)
        precondition(regions[1]?.area == CGRect(x: -120, y: 100, width: 120, height: 200))
        precondition(regions[1]?.sourceRect == CGRect(x: 680, y: 360, width: 120, height: 200))
        precondition(regions[2]?.area == CGRect(x: 0, y: 100, width: 200, height: 200))
        precondition(regions[2]?.sourceRect == CGRect(x: 0, y: 420, width: 200, height: 200))
        precondition(RulerCaptureRegion.regions(for: [.zero], on: [(1, leftDisplay)]).isEmpty)
        precondition(regions.values.allSatisfy { !$0.makeConfiguration().capturesAudio })

        let darkFrame = RulerCaptureFrame(pixels(shade: 20))!
        let lightFrame = RulerCaptureFrame(pixels(shade: 240, surfaceBacked: true))!
        let contrast = LocalRulerContrast(samples: [
            .init(backdrop: RulerBackdrop(frame: ruler, capturedArea: regions[1]!.area, fill: .black, opacity: 0),
                  frame: darkFrame),
            .init(backdrop: RulerBackdrop(frame: ruler, capturedArea: regions[2]!.area, fill: .black, opacity: 0),
                  frame: lightFrame),
        ])
        precondition(contrast.tone(over: CGRect(x: -60, y: 200, width: 10, height: 5)) == .light)
        precondition(contrast.tone(over: CGRect(x: 60, y: 200, width: 10, height: 5)) == .dark)
        precondition(contrast.tone(over: CGRect(x: -2, y: 200, width: 10, height: 5)) == .dark)
        precondition(contrast.tone(over: CGRect(x: 500, y: 200, width: 10, height: 5)) == nil)
        precondition(contrast.uniformTone(previous: nil) == .dark)

        let labelLeft = CGRect(x: -9, y: 175, width: 8, height: 12)
        let labelRight = labelLeft.offsetBy(dx: 10, dy: 0)
        precondition(contrast.tone(over: labelLeft)?.textColor == .white)
        precondition(contrast.tone(over: labelRight)?.textColor == .black)

        precondition(darkFrame.pixel(x: -1, y: 0) == nil)
        precondition(darkFrame.pixel(x: darkFrame.width, y: 0) == nil)
        precondition(darkFrame.pixel(x: 0, y: darkFrame.height) == nil)
        precondition(RulerCaptureFrame(pixels(shade: 20, width: 257)) == nil)
        print("Passed display capture regions, text colors, mixed-display contrast, and pixel buffer bounds checks")
    }

    private static func pixels(shade: UInt8, width: Int = 32, surfaceBacked: Bool = false) -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        let attributes = surfaceBacked ? [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary : nil
        precondition(CVPixelBufferCreate(nil, width, 24, kCVPixelFormatType_32BGRA, attributes, &buffer) == kCVReturnSuccess)
        let pixels = buffer!
        precondition(CVPixelBufferLockBaseAddress(pixels, []) == kCVReturnSuccess)
        defer { CVPixelBufferUnlockBaseAddress(pixels, []) }
        let stride = CVPixelBufferGetBytesPerRow(pixels)
        let address = CVPixelBufferGetBaseAddress(pixels)!.assumingMemoryBound(to: UInt8.self)
        for y in 0..<CVPixelBufferGetHeight(pixels) {
            for x in 0..<width {
                let index = y * stride + x * 4
                address[index] = shade
                address[index + 1] = shade
                address[index + 2] = shade
                address[index + 3] = 255
            }
        }
        return pixels
    }
}
