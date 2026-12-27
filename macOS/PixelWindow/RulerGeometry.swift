import Foundation

struct RulerDimensions: Equatable {
    let width: Int
    let height: Int

    init(_ size: CGSize) {
        width = Int(size.width.rounded())
        height = Int(size.height.rounded())
    }

    var text: String { "\(width) × \(height)" }
}

struct RulerEdges: OptionSet {
    let rawValue: Int

    static let left = Self(rawValue: 1 << 0)
    static let right = Self(rawValue: 1 << 1)
    static let top = Self(rawValue: 1 << 2)
    static let bottom = Self(rawValue: 1 << 3)
}

enum RulerGeometry {
    static let minimumSize: CGFloat = 15
    static let grip: CGFloat = 20

    static func isValidFrame(_ frame: CGRect) -> Bool {
        frame.size.width >= minimumSize && frame.size.height >= minimumSize
            && frame.minX.isFinite && frame.minY.isFinite && frame.maxX.isFinite && frame.maxY.isFinite
    }

    static func reachableFrame(_ frame: CGRect, in workAreas: [CGRect]) -> CGRect {
        let reachableWidth = min(frame.width, 40)
        let reachableHeight = min(frame.height, 40)
        if workAreas.contains(where: { area in
            let visible = frame.intersection(area)
            return visible.width >= reachableWidth && visible.height >= reachableHeight
        }) { return frame }

        guard let area = workAreas.first else { return frame }
        let left = min(max(frame.minX, area.minX), area.maxX - min(reachableWidth, area.width))
        let top = max(min(frame.maxY, area.maxY), area.minY + min(reachableHeight, area.height))
        return CGRect(x: left, y: top - frame.height, width: frame.width, height: frame.height)
    }

    // The view has its origin at the top left. Split overlapping grips in half
    // so both sides remain reachable when a ruler is narrower than two grips.
    static func edges(at point: CGPoint, in size: CGSize) -> RulerEdges {
        let horizontalGrip = min(grip, size.width / 2)
        let verticalGrip = min(grip, size.height / 2)
        var edges: RulerEdges = []
        if point.x < horizontalGrip {
            edges.insert(.left)
        } else if point.x >= size.width - horizontalGrip {
            edges.insert(.right)
        }
        if point.y < verticalGrip {
            edges.insert(.top)
        } else if point.y >= size.height - verticalGrip {
            edges.insert(.bottom)
        }
        return edges
    }

    static func draggedFrame(from frame: CGRect, edges: RulerEdges, delta: CGPoint) -> CGRect {
        guard !edges.isEmpty else {
            return frame.offsetBy(dx: delta.x, dy: delta.y)
        }

        // Window frames use screen coordinates with Y increasing upward.
        let left = edges.contains(.left) ? min(frame.minX + delta.x, frame.maxX - minimumSize) : frame.minX
        let right = edges.contains(.right) ? max(frame.maxX + delta.x, frame.minX + minimumSize) : frame.maxX
        let bottom = edges.contains(.bottom) ? min(frame.minY + delta.y, frame.maxY - minimumSize) : frame.minY
        let top = edges.contains(.top) ? max(frame.maxY + delta.y, frame.minY + minimumSize) : frame.maxY
        return CGRect(x: left, y: bottom, width: right - left, height: top - bottom)
    }

    static func resizedFrame(_ frame: CGRect, to size: CGSize) -> CGRect {
        let width = max(size.width, minimumSize)
        let height = max(size.height, minimumSize)
        return CGRect(x: frame.minX, y: frame.maxY - height, width: width, height: height)
    }
}

enum RulerTickStyle: String, CaseIterable {
    case standard, classic

    var title: String { rawValue.capitalized }

    func length(at position: Int) -> CGFloat {
        let isNumbered = position.isMultiple(of: 50)
        switch self {
        case .classic:
            return isNumbered ? 15 : 10
        case .standard:
            if isNumbered { return 13 }
            return position.isMultiple(of: 10) ? 8 : 4
        }
    }
}

enum RulerPreset: Int, CaseIterable {
    case svga, xga, wxga
    case sd, hd, fullHD, qhd, ultraHD

    private var definition: (label: String?, width: Int, height: Int) {
        switch self {
        case .svga: (nil, 800, 600)
        case .xga: (nil, 1024, 768)
        case .wxga: (nil, 1280, 800)
        case .sd: ("480p", 854, 480)
        case .hd: ("720p", 1280, 720)
        case .fullHD: ("1080p", 1920, 1080)
        case .qhd: ("2K (1440p)", 2560, 1440)
        case .ultraHD: ("4K (UHD)", 3840, 2160)
        }
    }

    var size: CGSize {
        let preset = definition
        return CGSize(width: preset.width, height: preset.height)
    }

    var title: String {
        let preset = definition
        let dimensions = "\(preset.width) × \(preset.height)"
        return preset.label.map { "\($0) · \(dimensions)" } ?? dimensions
    }
}

enum CopyDimension: Int, CaseIterable {
    case width, height, backingWidth, backingHeight

    var title: String {
        switch self {
        case .width: "Width (pt)"
        case .height: "Height (pt)"
        case .backingWidth: "Width (px)"
        case .backingHeight: "Height (px)"
        }
    }

    func value(points: RulerDimensions, backing: RulerDimensions) -> Int {
        switch self {
        case .width: points.width
        case .height: points.height
        case .backingWidth: backing.width
        case .backingHeight: backing.height
        }
    }
}
