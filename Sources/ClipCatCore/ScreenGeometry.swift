// SPDX-License-Identifier: MIT
import Foundation
import CoreGraphics

/// Pure geometry helpers shared by multi-monitor UI code (testable without AppKit screens).
public enum ScreenGeometry {
    /// Normalized rectangle between two drag points.
    public static func selectionRect(from start: CGPoint, to end: CGPoint) -> CGRect {
        CGRect(x: min(start.x, end.x), y: min(start.y, end.y),
               width: abs(end.x - start.x), height: abs(end.y - start.y))
    }

    /// Converts a rectangle from CoreGraphics global coordinates (origin top-left of the main display,
    /// y down) to Cocoa global screen coordinates (origin bottom-left of the main display, y up).
    public static func cocoaRect(fromCG rect: CGRect, mainHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: mainHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    /// Inverse of `cocoaRect(fromCG:mainHeight:)`.
    public static func cgRect(fromCocoa rect: CGRect, mainHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: mainHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    /// Returns the visible frame with the largest overlap with `rect`, or nil if none intersects.
    public static func bestScreenFrame(for rect: CGRect, in visibleFrames: [CGRect]) -> CGRect? {
        var best: CGRect?
        var bestArea: CGFloat = 0
        for frame in visibleFrames {
            let inter = frame.intersection(rect)
            guard !inter.isNull, !inter.isEmpty else { continue }
            let area = inter.width * inter.height
            if area > bestArea {
                bestArea = area
                best = frame
            }
        }
        return best
    }

    /// Clamps a window frame so it is fully inside one of the visible screen frames.
    /// If the frame is off every screen it is centered on the first visible frame.
    public static func clamp(frame: CGRect, to visibleFrames: [CGRect]) -> CGRect {
        guard let first = visibleFrames.first else { return frame }
        var result = frame
        let target: CGRect
        if let best = bestScreenFrame(for: frame, in: visibleFrames) {
            target = best
        } else {
            target = first
            result.size.width = min(result.width, target.width)
            result.size.height = min(result.height, target.height)
            result.origin.x = target.midX - result.width / 2
            result.origin.y = target.midY - result.height / 2
            return result
        }
        result.size.width = min(result.width, target.width)
        result.size.height = min(result.height, target.height)
        result.origin.x = min(max(result.origin.x, target.minX), target.maxX - result.width)
        result.origin.y = min(max(result.origin.y, target.minY), target.maxY - result.height)
        return result
    }
}
