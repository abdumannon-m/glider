import Foundation

/// Maps between the pixels of the picture we send to the model and real screen points.
///
/// The model sees a downscaled picture of one display (for example 1280 x 800) and answers
/// with coordinates in that picture. Mouse events need global screen points, whose origin is
/// the top-left of the main display and which can be negative on a second display.
public struct ScreenMapping: Equatable, Sendable {
    /// The display's frame in global points (top-left origin, as CGDisplayBounds reports it).
    public var displayX: Double
    public var displayY: Double
    public var displayWidth: Double
    public var displayHeight: Double
    /// Size of the picture sent to the model, in pixels.
    public var imageWidth: Int
    public var imageHeight: Int

    public init(displayX: Double, displayY: Double, displayWidth: Double, displayHeight: Double,
                imageWidth: Int, imageHeight: Int) {
        self.displayX = displayX; self.displayY = displayY
        self.displayWidth = displayWidth; self.displayHeight = displayHeight
        self.imageWidth = imageWidth; self.imageHeight = imageHeight
    }

    /// Picture size for a display, keeping its shape and capping the long side.
    public static func imageSize(displayWidth: Double, displayHeight: Double, maxSide: Int) -> (Int, Int) {
        let longSide = max(displayWidth, displayHeight)
        let scale = longSide > Double(maxSide) ? Double(maxSide) / longSide : 1
        return (max(1, Int((displayWidth * scale).rounded())), max(1, Int((displayHeight * scale).rounded())))
    }

    public func contains(imageX x: Double, imageY y: Double) -> Bool {
        x >= 0 && y >= 0 && x < Double(imageWidth) && y < Double(imageHeight)
    }

    /// Picture pixel -> global screen point (the centre of that pixel).
    public func toScreen(imageX x: Double, imageY y: Double) -> (x: Double, y: Double) {
        let sx = displayWidth / Double(imageWidth)
        let sy = displayHeight / Double(imageHeight)
        return (displayX + (x + 0.5) * sx, displayY + (y + 0.5) * sy)
    }

    /// Global screen point -> picture pixel. Used by the self-test and the overlay.
    public func toImage(screenX x: Double, screenY y: Double) -> (x: Double, y: Double) {
        let sx = Double(imageWidth) / displayWidth
        let sy = Double(imageHeight) / displayHeight
        return ((x - displayX) * sx, (y - displayY) * sy)
    }
}
