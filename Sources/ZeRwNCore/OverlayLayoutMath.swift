import CoreGraphics
import Foundation

public struct OverlayPlacement: Equatable, Sendable {
    public let frame: CGRect
    public let isAbovePet: Bool
    public let tailOffsetX: CGFloat

    public init(frame: CGRect, isAbovePet: Bool, tailOffsetX: CGFloat) {
        self.frame = frame
        self.isAbovePet = isAbovePet
        self.tailOffsetX = tailOffsetX
    }
}

public enum OverlayLayoutMath {
    /// Clamps the pet origin inside the visible screen frame with a small margin.
    public static func clampPetOrigin(
        _ origin: CGPoint,
        petSize: CGSize,
        within visibleFrame: CGRect,
        margin: CGFloat = 10
    ) -> CGPoint {
        let minX = visibleFrame.minX + margin
        let maxX = max(minX, visibleFrame.maxX - petSize.width - margin)
        let minY = visibleFrame.minY + margin
        let maxY = max(minY, visibleFrame.maxY - petSize.height - margin)

        return CGPoint(
            x: min(max(origin.x, minX), maxX),
            y: min(max(origin.y, minY), maxY)
        )
    }

    /// Gently snaps the pet to the nearest horizontal/bottom edge if close enough.
    public static func snapPetOriginToEdge(
        _ origin: CGPoint,
        petSize: CGSize,
        within visibleFrame: CGRect,
        snapThreshold: CGFloat = 28,
        margin: CGFloat = 12
    ) -> CGPoint {
        var result = clampPetOrigin(origin, petSize: petSize, within: visibleFrame, margin: margin)

        if abs(result.x - (visibleFrame.minX + margin)) <= snapThreshold {
            result.x = visibleFrame.minX + margin
        } else if abs((visibleFrame.maxX - margin) - (result.x + petSize.width)) <= snapThreshold {
            result.x = visibleFrame.maxX - margin - petSize.width
        }

        if abs(result.y - (visibleFrame.minY + margin)) <= snapThreshold {
            result.y = visibleFrame.minY + margin
        }

        return result
    }

    /// Computes a non-clipping frame for a floating overlay bubble relative to the pet.
    /// Coordinate system matches AppKit (`origin` at bottom-left, `y` increases upward).
    public static func computeBubblePlacement(
        petFrame: CGRect,
        bubbleSize: CGSize,
        within visibleFrame: CGRect,
        spacing: CGFloat = 10,
        margin: CGFloat = 12
    ) -> OverlayPlacement {
        let spaceAbove = visibleFrame.maxY - petFrame.maxY - spacing - margin
        let spaceBelow = petFrame.minY - visibleFrame.minY - spacing - margin

        let placeAbove: Bool
        if spaceAbove >= bubbleSize.height {
            placeAbove = true
        } else if spaceBelow >= bubbleSize.height {
            placeAbove = false
        } else {
            placeAbove = spaceAbove >= spaceBelow
        }

        let desiredY = placeAbove
            ? petFrame.maxY + spacing
            : petFrame.minY - spacing - bubbleSize.height

        let minY = visibleFrame.minY + margin
        let maxY = max(minY, visibleFrame.maxY - bubbleSize.height - margin)
        let clampedY = min(max(desiredY, minY), maxY)

        // Center horizontally above/below pet, then clamp within screen bounds
        let petCenterX = petFrame.midX
        let desiredX = petCenterX - bubbleSize.width / 2
        let minX = visibleFrame.minX + margin
        let maxX = max(minX, visibleFrame.maxX - bubbleSize.width - margin)
        let clampedX = min(max(desiredX, minX), maxX)

        let rawTailOffset = petCenterX - (clampedX + bubbleSize.width / 2)
        let maxTailOffset = max(0, bubbleSize.width / 2 - 26)
        let clampedTailOffset = min(max(rawTailOffset, -maxTailOffset), maxTailOffset)

        return OverlayPlacement(
            frame: CGRect(x: clampedX, y: clampedY, width: bubbleSize.width, height: bubbleSize.height),
            isAbovePet: placeAbove,
            tailOffsetX: clampedTailOffset
        )
    }

    /// Computes a centered origin for the pet so the pet + an overlay bubble above it
    /// appear balanced in the middle of the visible screen.
    public static func centeredPetOrigin(
        petSize: CGSize,
        estimatedBubbleHeight: CGFloat = 150,
        within visibleFrame: CGRect
    ) -> CGPoint {
        let totalHeight = petSize.height + estimatedBubbleHeight
        let x = visibleFrame.midX - petSize.width / 2
        let y = visibleFrame.midY - totalHeight / 2
        return clampPetOrigin(CGPoint(x: x, y: y), petSize: petSize, within: visibleFrame, margin: 16)
    }

    /// Picks a next horizontal wandering target along the bottom edge (or current Y band).
    public static func nextWanderOrigin(
        current: CGPoint,
        petSize: CGSize,
        within visibleFrame: CGRect,
        maxStep: CGFloat = 220,
        minStep: CGFloat = 65,
        margin: CGFloat = 18
    ) -> CGPoint {
        let minX = visibleFrame.minX + margin
        let maxX = max(minX, visibleFrame.maxX - petSize.width - margin)
        guard maxX > minX else { return current }

        let canGoLeft = (current.x - minX) >= minStep
        let canGoRight = (maxX - current.x) >= minStep

        let direction: CGFloat
        if canGoLeft && canGoRight {
            direction = Bool.random() ? 1 : -1
        } else if canGoRight {
            direction = 1
        } else {
            direction = -1
        }

        let distance = CGFloat.random(in: minStep...maxStep)
        let nextX = min(max(current.x + direction * distance, minX), maxX)
        return CGPoint(x: nextX, y: current.y)
    }
}
