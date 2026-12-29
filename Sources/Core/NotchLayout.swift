import Foundation

/// Platform-free rectangle in AppKit screen point coordinates (bottom-left origin).
public struct ScreenRect: Equatable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var minX: Double { x }
    public var maxX: Double { x + width }
    public var midX: Double { x + width / 2 }
    public var minY: Double { y }
    public var maxY: Double { y + height }
}

/// Resolved geometry for attaching the notch-style HUD seamlessly to a display.
public struct NotchAttachmentLayout: Equatable, Sendable {
    public static let defaultWidth: Double = 158
    public static let minimumNotchWidth: Double = 144
    public static let defaultBodyHeight: Double = 44
    public static let defaultPawAllowance: Double = 2

    /// Whether the target display exposes a hardware notch area.
    public var hasNotch: Bool
    /// Panel frame in AppKit screen coordinates (bottom-left origin).
    public var panelFrame: ScreenRect
    /// Width of the black notch/drawer silhouette.
    public var bodyWidth: Double
    /// Sub-point horizontal offset inside `panelFrame` so odd-width notches align cleanly on Retina displays
    /// even when AppKit snaps `NSWindow.frame.origin.x` to integer points.
    public var bodyOffsetX: Double
    /// Visible height of the drop-down cat drawer below the notch cap.
    public var bodyHeight: Double
    /// Vertical height covering the physical hardware notch (`0` on non-notched displays).
    public var capHeight: Double
    /// Extra bottom canvas space below the body so cat paws are not clipped.
    public var pawAllowance: Double
    /// Horizontal origin of the 50pt-wide cat illustration inside the drawer.
    public var catOriginX: Double
    /// Right alignment x-coordinate for the two-line status text inside the drawer.
    public var textRightX: Double

    public init(
        hasNotch: Bool,
        panelFrame: ScreenRect,
        bodyWidth: Double,
        bodyOffsetX: Double = 0,
        bodyHeight: Double = defaultBodyHeight,
        capHeight: Double,
        pawAllowance: Double = defaultPawAllowance,
        catOriginX: Double,
        textRightX: Double
    ) {
        self.hasNotch = hasNotch
        self.panelFrame = panelFrame
        self.bodyWidth = bodyWidth
        self.bodyOffsetX = bodyOffsetX
        self.bodyHeight = bodyHeight
        self.capHeight = capHeight
        self.pawAllowance = pawAllowance
        self.catOriginX = catOriginX
        self.textRightX = textRightX
    }

    /// Default non-notched layout matching the original 158x46pt specification.
    public static let fallback = NotchAttachmentLayout(
        hasNotch: false,
        panelFrame: ScreenRect(
            x: 0,
            y: 0,
            width: defaultWidth,
            height: defaultBodyHeight + defaultPawAllowance
        ),
        bodyWidth: defaultWidth,
        bodyHeight: defaultBodyHeight,
        capHeight: 0,
        pawAllowance: defaultPawAllowance,
        catOriginX: 18,
        textRightX: 135
    )
}

/// Pure resolver that computes notch-hugging HUD geometry for any MacBook or external display.
public enum NotchLayoutResolver {
    public static func resolve(
        screenFrame: ScreenRect,
        visibleFrame: ScreenRect,
        safeAreaTop: Double,
        auxiliaryTopLeft: ScreenRect?,
        auxiliaryTopRight: ScreenRect?
    ) -> NotchAttachmentLayout {
        let bodyHeight = NotchAttachmentLayout.defaultBodyHeight
        let pawAllowance = NotchAttachmentLayout.defaultPawAllowance

        if safeAreaTop > 0,
           let left = auxiliaryTopLeft,
           let right = auxiliaryTopRight,
           right.minX > left.maxX {
            let rawNotchWidth = right.minX - left.maxX
            let bodyWidth = max(NotchAttachmentLayout.minimumNotchWidth, (rawNotchWidth * 2).rounded() / 2)
            let capHeight = ceil(safeAreaTop)
            let panelHeight = capHeight + bodyHeight + pawAllowance
            let centerX = (left.maxX + right.minX) / 2
            let exactMinX = ((centerX - bodyWidth / 2) * 2).rounded() / 2
            let exactMaxX = exactMinX + bodyWidth
            let panelMinX = floor(exactMinX)
            let panelMaxX = ceil(exactMaxX)
            let bodyOffsetX = exactMinX - panelMinX
            let panelFrame = ScreenRect(
                x: panelMinX,
                y: (screenFrame.maxY - panelHeight).rounded(),
                width: panelMaxX - panelMinX,
                height: panelHeight
            )
            let (catOriginX, textRightX) = horizontalContentAnchors(forBodyWidth: bodyWidth)
            return NotchAttachmentLayout(
                hasNotch: true,
                panelFrame: panelFrame,
                bodyWidth: bodyWidth,
                bodyOffsetX: bodyOffsetX,
                bodyHeight: bodyHeight,
                capHeight: capHeight,
                pawAllowance: pawAllowance,
                catOriginX: catOriginX,
                textRightX: textRightX
            )
        }

        let bodyWidth = NotchAttachmentLayout.defaultWidth
        let panelHeight = bodyHeight + pawAllowance
        let panelFrame = ScreenRect(
            x: (screenFrame.midX - bodyWidth / 2).rounded(),
            y: (visibleFrame.maxY - panelHeight).rounded(),
            width: bodyWidth,
            height: panelHeight
        )
        let (catOriginX, textRightX) = horizontalContentAnchors(forBodyWidth: bodyWidth)
        return NotchAttachmentLayout(
            hasNotch: false,
            panelFrame: panelFrame,
            bodyWidth: bodyWidth,
            bodyHeight: bodyHeight,
            capHeight: 0,
            pawAllowance: pawAllowance,
            catOriginX: catOriginX,
            textRightX: textRightX
        )
    }

    private static func horizontalContentAnchors(forBodyWidth bodyWidth: Double) -> (catOriginX: Double, textRightX: Double) {
        let baseWidth = NotchAttachmentLayout.defaultWidth
        let baseLeftInset = 18.0
        let baseRightInset = 23.0 // 158 - 135

        if bodyWidth > baseWidth {
            let insetDelta = ((bodyWidth - baseWidth) * 0.35).rounded()
            return (
                catOriginX: baseLeftInset + insetDelta,
                textRightX: bodyWidth - (baseRightInset + insetDelta)
            )
        }
        if bodyWidth < baseWidth {
            let halfDeficit = ((baseWidth - bodyWidth) * 0.5).rounded()
            return (
                catOriginX: max(10, baseLeftInset - halfDeficit),
                textRightX: bodyWidth - max(12, baseRightInset - halfDeficit)
            )
        }
        return (catOriginX: baseLeftInset, textRightX: baseWidth - baseRightInset)
    }
}
