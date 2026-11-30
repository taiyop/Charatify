import Foundation
import CoreGraphics

public enum CharacterShape: String, Codable, CaseIterable, Sendable {
    case automatic, original, rounded, circle, square
    public var label: String {
        switch self {
        case .automatic: String(localized: "自動")
        case .original: String(localized: "元の形")
        case .rounded: String(localized: "角丸")
        case .circle: String(localized: "円形")
        case .square: String(localized: "四角")
        }
    }
    public var usesSquareFrame: Bool { self == .rounded || self == .circle || self == .square }
}

public enum CharacterFit: String, Codable, CaseIterable, Sendable {
    case fit, fill
    public var label: String { self == .fit ? String(localized: "全体を表示") : String(localized: "枠いっぱい") }
}

public enum CharacterBorderColor: String, Codable, CaseIterable, Sendable {
    case white, mint, pink, charcoal
    public var label: String {
        switch self {
        case .white: String(localized: "白")
        case .mint: String(localized: "ミント")
        case .pink: String(localized: "ピンク")
        case .charcoal: String(localized: "チャコール")
        }
    }
    public var rgb: UInt32 {
        switch self {
        case .white: 0xFFFFFF
        case .mint: 0x86D6C9
        case .pink: 0xFF9DAB
        case .charcoal: 0x4A3F47
        }
    }
}

public struct CharacterAppearance: Codable, Equatable, Sendable {
    public static let centeredCrop = CGPoint(x: 0.5, y: 0.5)
    public static let cropZoomRange = 1.0...4.0

    public var shape: CharacterShape = .automatic
    public var fit: CharacterFit = .fill
    public var cornerRadius: Double = 0.12
    public var borderWidth: Double = 3
    public var borderColor: CharacterBorderColor = .white
    public var shadow = true
    // Missing from older saved styles, which used a centered crop.
    private var crop: CGPoint?
    private var zoom: Double?
    public init() {}

    public var fillsFrame: Bool { shape.usesSquareFrame && fit == .fill }

    /// The visible portion of a filled frame, from left/top (0) to right/bottom (1).
    public var cropPosition: CGPoint {
        get { Self.clampCrop(crop ?? Self.centeredCrop) }
        set {
            let position = Self.clampCrop(newValue)
            crop = position == Self.centeredCrop ? nil : position
        }
    }

    /// 1 is the smallest scale that fills the frame.
    public var cropZoom: Double {
        get { Self.clampZoom(zoom ?? Self.cropZoomRange.lowerBound) }
        set {
            let value = Self.clampZoom(newValue)
            zoom = value == Self.cropZoomRange.lowerBound ? nil : value
        }
    }

    private static func clampZoom(_ value: Double) -> Double {
        let range = cropZoomRange
        return value.isFinite ? min(range.upperBound, max(range.lowerBound, value)) : range.lowerBound
    }

    private static func clampCrop(_ position: CGPoint) -> CGPoint {
        CGPoint(x: position.x.isFinite ? min(1, max(0, position.x)) : 0.5,
                y: position.y.isFinite ? min(1, max(0, position.y)) : 0.5)
    }

    public var clamped: Self {
        var result = self
        result.cornerRadius = cornerRadius.isFinite ? min(0.5, max(0, cornerRadius)) : 0.12
        result.borderWidth = borderWidth.isFinite ? min(8, max(0, borderWidth)) : 3
        result.cropPosition = cropPosition
        result.cropZoom = cropZoom
        return result
    }

    public func frame(source: CGSize, size: CGFloat) -> CGSize {
        if shape.usesSquareFrame { return CGSize(width: size, height: size) }
        let width = max(1, source.width), height = max(1, source.height)
        let scale = size / max(width, height)
        return CGSize(width: width * scale, height: height * scale)
    }

    /// The aspect-fill image bounds in the display frame's top-left coordinates.
    public func filledMediaRect(source: CGSize, frame: CGSize) -> CGRect {
        let overflow = filledMediaOverflow(source: source, frame: frame)
        return CGRect(x: -overflow.width * cropPosition.x, y: -overflow.height * cropPosition.y,
                      width: frame.width + overflow.width, height: frame.height + overflow.height)
    }

    /// The distance the image can travel along each axis while still covering the frame.
    public func filledMediaOverflow(source: CGSize, frame: CGSize) -> CGSize {
        let sourceWidth = max(1, source.width), sourceHeight = max(1, source.height)
        let horizontalScale = frame.width / sourceWidth
        let verticalScale = frame.height / sourceHeight
        let scale = max(horizontalScale, verticalScale) * CGFloat(cropZoom)
        return CGSize(width: (scale - horizontalScale) * sourceWidth,
                      height: (scale - verticalScale) * sourceHeight)
    }

    /// Advances the current crop by the pointer movement since the last event.
    public func cropPosition(afterDragging movement: CGSize, within overflow: CGSize) -> CGPoint {
        let position = cropPosition
        return Self.clampCrop(CGPoint(
            x: overflow.width > 0 ? position.x - movement.width / overflow.width : position.x,
            y: overflow.height > 0 ? position.y - movement.height / overflow.height : position.y
        ))
    }
}
