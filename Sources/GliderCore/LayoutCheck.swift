import CoreGraphics

public enum LayoutCheck {
    /// macOS can round sizes at display scale boundaries.
    public static func matches(_ observed: CGRect?, _ target: CGRect) -> Bool {
        guard let observed, !observed.isEmpty, !target.isEmpty else { return false }
        return abs(observed.minX - target.minX) <= 3 && abs(observed.maxX - target.maxX) <= 3
            && abs(observed.minY - target.minY) <= 3 && abs(observed.maxY - target.maxY) <= 3
    }
}
