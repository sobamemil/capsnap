import Testing
import Core

@Suite("NotchLayoutResolver")
struct NotchLayoutTests {
    @Test("MacBook Pro 14-inch default notch matches exact physical notch width and caps to screen top")
    func macBookPro14DefaultNotch() {
        let screen = ScreenRect(x: 0, y: 0, width: 1512, height: 982)
        let visible = ScreenRect(x: 0, y: 0, width: 1512, height: 950)
        let left = ScreenRect(x: 0, y: 950, width: 666, height: 32)
        let right = ScreenRect(x: 846, y: 950, width: 666, height: 32)

        let layout = NotchLayoutResolver.resolve(
            screenFrame: screen,
            visibleFrame: visible,
            safeAreaTop: 32,
            auxiliaryTopLeft: left,
            auxiliaryTopRight: right
        )

        #expect(layout.hasNotch == true)
        #expect(layout.bodyWidth == 180)
        #expect(layout.bodyOffsetX == 0)
        #expect(layout.capHeight == 32)
        #expect(layout.bodyHeight == 44)
        #expect(layout.pawAllowance == 2)
        #expect(layout.panelFrame == ScreenRect(x: 666, y: 982 - 78, width: 180, height: 78))
        #expect(layout.panelFrame.maxY == screen.maxY)
        #expect(layout.catOriginX == 26)
        #expect(layout.textRightX == 149)
    }

    @Test("Real 14-inch MacBook Pro odd-width 185pt notch preserves exact half-point edges via bodyOffsetX")
    func realMacBookPro14OddWidthSubPointAlignment() {
        let screen = ScreenRect(x: -1512, y: 98, width: 1512, height: 982)
        let visible = ScreenRect(x: -1512, y: 98, width: 1512, height: 950)
        let left = ScreenRect(x: -1512, y: 1048, width: 663.5, height: 32)
        let right = ScreenRect(x: -663.5, y: 1048, width: 663.5, height: 32)

        let layout = NotchLayoutResolver.resolve(
            screenFrame: screen,
            visibleFrame: visible,
            safeAreaTop: 32,
            auxiliaryTopLeft: left,
            auxiliaryTopRight: right
        )

        #expect(layout.hasNotch == true)
        #expect(layout.bodyWidth == 185)
        #expect(layout.panelFrame == ScreenRect(x: -849, y: 1002, width: 186, height: 78))
        #expect(layout.bodyOffsetX == 0.5)
        #expect(layout.panelFrame.x + layout.bodyOffsetX == left.maxX)
        #expect(layout.panelFrame.x + layout.bodyOffsetX + layout.bodyWidth == right.minX)
    }

    @Test("MacBook Pro 16-inch and Air wider notches expand dynamically and stay centered")
    func macBookPro16WiderNotch() {
        let screen = ScreenRect(x: 0, y: 0, width: 1728, height: 1117)
        let visible = ScreenRect(x: 0, y: 0, width: 1728, height: 1080)
        let left = ScreenRect(x: 0, y: 1080, width: 764, height: 37)
        let right = ScreenRect(x: 964, y: 1080, width: 764, height: 37)

        let layout = NotchLayoutResolver.resolve(
            screenFrame: screen,
            visibleFrame: visible,
            safeAreaTop: 37,
            auxiliaryTopLeft: left,
            auxiliaryTopRight: right
        )

        #expect(layout.hasNotch == true)
        #expect(layout.bodyWidth == 200)
        #expect(layout.capHeight == 37)
        #expect(layout.panelFrame == ScreenRect(x: 764, y: 1117 - 83, width: 200, height: 83))
        #expect(layout.panelFrame.maxY == screen.maxY)
        #expect(layout.catOriginX == 33)
        #expect(layout.textRightX == 162)
    }

    @Test("Larger Text narrow notch enforces minimum width without overlapping cat and text")
    func narrowNotchEnforcesMinimumWidth() {
        let screen = ScreenRect(x: 0, y: 0, width: 1024, height: 666)
        let visible = ScreenRect(x: 0, y: 0, width: 1024, height: 638)
        let left = ScreenRect(x: 0, y: 638, width: 449, height: 28)
        let right = ScreenRect(x: 575, y: 638, width: 449, height: 28) // raw notch width = 126pt

        let layout = NotchLayoutResolver.resolve(
            screenFrame: screen,
            visibleFrame: visible,
            safeAreaTop: 28,
            auxiliaryTopLeft: left,
            auxiliaryTopRight: right
        )

        #expect(layout.hasNotch == true)
        #expect(layout.bodyWidth == NotchAttachmentLayout.minimumNotchWidth)
        #expect(layout.capHeight == 28)
        #expect(layout.panelFrame.midX == 512)
        #expect(layout.panelFrame.maxY == screen.maxY)
        // Cat is 50pt wide, text max width ~42pt -> ensure comfortable gap.
        #expect(layout.textRightX - (layout.catOriginX + 50) >= 50)
    }

    @Test("Negative-origin multi-monitor notched screen centers accurately on its own coordinate space")
    func negativeOriginMultiMonitorNotchedScreen() {
        let screen = ScreenRect(x: -1512, y: 0, width: 1512, height: 982)
        let visible = ScreenRect(x: -1512, y: 0, width: 1512, height: 950)
        let left = ScreenRect(x: -1512, y: 950, width: 660, height: 32)
        let right = ScreenRect(x: -660, y: 950, width: 660, height: 32) // width = 192pt

        let layout = NotchLayoutResolver.resolve(
            screenFrame: screen,
            visibleFrame: visible,
            safeAreaTop: 32,
            auxiliaryTopLeft: left,
            auxiliaryTopRight: right
        )

        #expect(layout.hasNotch == true)
        #expect(layout.bodyWidth == 192)
        #expect(layout.panelFrame.x == -852)
        #expect(layout.panelFrame.maxX == -660)
        #expect(layout.panelFrame.maxY == 982)
    }

    @Test("External non-notched monitor preserves 158x46 layout anchored to visibleFrame top")
    func externalNonNotchedMonitorFallback() {
        let screen = ScreenRect(x: 0, y: 0, width: 1920, height: 1080)
        let visible = ScreenRect(x: 0, y: 0, width: 1920, height: 1050)

        let layout = NotchLayoutResolver.resolve(
            screenFrame: screen,
            visibleFrame: visible,
            safeAreaTop: 0,
            auxiliaryTopLeft: nil,
            auxiliaryTopRight: nil
        )

        #expect(layout.hasNotch == false)
        #expect(layout.bodyWidth == 158)
        #expect(layout.capHeight == 0)
        #expect(layout.panelFrame == ScreenRect(x: 881, y: 1004, width: 158, height: 46))
        #expect(layout.catOriginX == 18)
        #expect(layout.textRightX == 135)
    }

    @Test("Invalid or degenerate auxiliary areas fall back safely to non-notched layout")
    func degenerateAuxiliaryAreasFallback() {
        let screen = ScreenRect(x: 0, y: 0, width: 1512, height: 982)
        let visible = ScreenRect(x: 0, y: 0, width: 1512, height: 950)
        let left = ScreenRect(x: 0, y: 950, width: 760, height: 32)
        let right = ScreenRect(x: 752, y: 950, width: 760, height: 32) // overlapping

        let layout = NotchLayoutResolver.resolve(
            screenFrame: screen,
            visibleFrame: visible,
            safeAreaTop: 32,
            auxiliaryTopLeft: left,
            auxiliaryTopRight: right
        )

        #expect(layout.hasNotch == false)
        #expect(layout.bodyWidth == 158)
        #expect(layout.capHeight == 0)
        #expect(layout.panelFrame.maxY == visible.maxY)
    }

    @Test("Content anchors maintain non-overlapping margins across wide range of notch widths")
    func contentAnchorsAcrossAllNotchWidths() {
        let screen = ScreenRect(x: 0, y: 0, width: 2000, height: 1200)
        let visible = ScreenRect(x: 0, y: 0, width: 2000, height: 1162)

        for rawWidth in stride(from: 120.0, through: 260.0, by: 10.0) {
            let sideWidth = (2000.0 - rawWidth) / 2.0
            let left = ScreenRect(x: 0, y: 1162, width: sideWidth, height: 38)
            let right = ScreenRect(x: 2000.0 - sideWidth, y: 1162, width: sideWidth, height: 38)

            let layout = NotchLayoutResolver.resolve(
                screenFrame: screen,
                visibleFrame: visible,
                safeAreaTop: 38,
                auxiliaryTopLeft: left,
                auxiliaryTopRight: right
            )

            #expect(layout.catOriginX >= 10)
            #expect(layout.textRightX <= layout.bodyWidth - 12)
            #expect(layout.textRightX - (layout.catOriginX + 50) >= 50)
        }
    }
}
