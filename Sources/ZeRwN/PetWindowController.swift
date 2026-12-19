import AppKit
import CoreGraphics
import SwiftUI
import ZeRwNCore

private final class NonActivatingPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class PetInteractiveHostView: NSView {
    var onDragBegan: ((NSPoint) -> Void)?
    var onDragMoved: ((NSPoint) -> Void)?
    var onDragEnded: ((NSPoint) -> Void)?
    var onLeftClick: (() -> Void)?
    var menuProvider: (() -> NSMenu)?

    private var initialMouseScreen: NSPoint = .zero
    private var didDrag = false

    override func mouseDown(with event: NSEvent) {
        initialMouseScreen = NSEvent.mouseLocation
        didDrag = false
        onDragBegan?(initialMouseScreen)
    }

    override func mouseDragged(with event: NSEvent) {
        let current = NSEvent.mouseLocation
        let dx = current.x - initialMouseScreen.x
        let dy = current.y - initialMouseScreen.y
        if !didDrag && hypot(dx, dy) > 4 {
            didDrag = true
        }
        if didDrag {
            onDragMoved?(current)
        }
    }

    override func mouseUp(with event: NSEvent) {
        let current = NSEvent.mouseLocation
        if didDrag {
            onDragEnded?(current)
        } else {
            onLeftClick?()
        }
        didDrag = false
    }

    override func rightMouseDown(with event: NSEvent) {
        guard let menu = menuProvider?() else { return }
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }
}

@MainActor
public final class PetWindowController: NSObject {
    private let petPanel: NonActivatingPanel
    private let overlayPanel: NonActivatingPanel
    private let popover: NSPopover
    private let hostContainer: PetInteractiveHostView
    private var hostingView: NSHostingView<AnyView>?
    private var overlayHostingView: NSHostingView<AnyView>?

    private var dragStartScreenPoint: NSPoint = .zero
    private var dragStartPanelOrigin: NSPoint = .zero
    private var savedOriginBeforeCenter: CGPoint?
    public private(set) var isCenteredForAlert: Bool = false

    public var onPositionCommitted: ((CGPoint, String) -> Void)?
    public var onLeftClick: (() -> Void)?
    public var contextMenuProvider: (() -> NSMenu)?

    public override init() {
        let initialRect = NSRect(x: 120, y: 120, width: 124, height: 124)
        petPanel = NonActivatingPanel(
            contentRect: initialRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        petPanel.isFloatingPanel = true
        petPanel.level = .floating
        petPanel.backgroundColor = .clear
        petPanel.isOpaque = false
        petPanel.hasShadow = false
        petPanel.hidesOnDeactivate = false
        petPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        petPanel.isMovableByWindowBackground = false

        overlayPanel = NonActivatingPanel(
            contentRect: NSRect(x: 120, y: 250, width: 320, height: 180),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        overlayPanel.isFloatingPanel = true
        overlayPanel.level = .floating
        overlayPanel.backgroundColor = .clear
        overlayPanel.isOpaque = false
        overlayPanel.hasShadow = false
        overlayPanel.hidesOnDeactivate = false
        overlayPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

        popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true

        hostContainer = PetInteractiveHostView(frame: NSRect(origin: .zero, size: initialRect.size))
        hostContainer.wantsLayer = true
        hostContainer.layer?.backgroundColor = NSColor.clear.cgColor
        petPanel.contentView = hostContainer

        super.init()

        hostContainer.onDragBegan = { [weak self] point in
            guard let self else { return }
            self.dragStartScreenPoint = point
            self.dragStartPanelOrigin = self.petPanel.frame.origin
            self.popover.performClose(nil)
        }
        hostContainer.onDragMoved = { [weak self] point in
            guard let self else { return }
            let dx = point.x - self.dragStartScreenPoint.x
            let dy = point.y - self.dragStartScreenPoint.y
            let rawOrigin = CGPoint(x: self.dragStartPanelOrigin.x + dx, y: self.dragStartPanelOrigin.y + dy)
            let screen = self.screenContaining(point: point) ?? NSScreen.main
            if let visible = screen?.visibleFrame {
                let clamped = OverlayLayoutMath.clampPetOrigin(rawOrigin, petSize: self.petPanel.frame.size, within: visible, margin: 4)
                self.petPanel.setFrameOrigin(clamped)
            } else {
                self.petPanel.setFrameOrigin(rawOrigin)
            }
            self.repositionOverlayIfVisible()
        }
        hostContainer.onDragEnded = { [weak self] point in
            guard let self else { return }
            guard let screen = self.screenContaining(point: point) ?? self.petPanel.screen ?? NSScreen.main else { return }
            let snapped = OverlayLayoutMath.snapPetOriginToEdge(
                self.petPanel.frame.origin,
                petSize: self.petPanel.frame.size,
                within: screen.visibleFrame
            )
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.18
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                self.petPanel.animator().setFrameOrigin(snapped)
            } completionHandler: { [weak self] in
                Task { @MainActor in
                    self?.repositionOverlayIfVisible()
                }
            }
            let displayID = Self.displayID(for: screen)
            self.onPositionCommitted?(snapped, displayID)
        }
        hostContainer.onLeftClick = { [weak self] in
            self?.onLeftClick?()
        }
        hostContainer.menuProvider = { [weak self] in
            self?.contextMenuProvider?() ?? NSMenu()
        }
    }

    public var currentPetFrame: CGRect {
        petPanel.frame
    }

    public var currentVisibleFrame: CGRect {
        (petPanel.screen ?? NSScreen.main)?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
    }

    public var currentDisplayID: String {
        Self.displayID(for: petPanel.screen ?? NSScreen.main)
    }

    public func setClickThrough(_ enabled: Bool) {
        petPanel.ignoresMouseEvents = enabled
    }

    public func showPet(
        content: some View,
        scale: Double,
        savedOrigin: (String) -> CGPoint?
    ) {
        let size = CGSize(width: 118 * scale, height: 118 * scale)
        petPanel.setContentSize(size)
        hostContainer.frame = NSRect(origin: .zero, size: size)

        if let hostingView {
            hostingView.rootView = AnyView(content)
            hostingView.frame = hostContainer.bounds
        } else {
            let newHosting = NSHostingView(rootView: AnyView(content))
            newHosting.frame = hostContainer.bounds
            newHosting.autoresizingMask = [.width, .height]
            hostContainer.addSubview(newHosting)
            hostingView = newHosting
        }

        if !petPanel.isVisible {
            let screen = NSScreen.main
            let displayID = Self.displayID(for: screen)
            let visible = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
            let targetOrigin: CGPoint
            if let saved = savedOrigin(displayID) {
                targetOrigin = OverlayLayoutMath.clampPetOrigin(saved, petSize: size, within: visible)
            } else {
                // Default near bottom-right corner
                targetOrigin = CGPoint(x: visible.maxX - size.width - 28, y: visible.minY + 28)
            }
            petPanel.setFrameOrigin(targetOrigin)
            petPanel.orderFrontRegardless()
        } else if let screen = petPanel.screen ?? NSScreen.main {
            let clamped = OverlayLayoutMath.clampPetOrigin(petPanel.frame.origin, petSize: size, within: screen.visibleFrame)
            petPanel.setFrameOrigin(clamped)
        }
        repositionOverlayIfVisible()
    }

    public func updatePetContent(_ content: some View, scale: Double) {
        let size = CGSize(width: 118 * scale, height: 118 * scale)
        if petPanel.frame.size != size {
            let center = CGPoint(x: petPanel.frame.midX, y: petPanel.frame.midY)
            let newOrigin = CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2)
            petPanel.setFrame(CGRect(origin: newOrigin, size: size), display: true)
            hostContainer.frame = NSRect(origin: .zero, size: size)
            if let screen = petPanel.screen ?? NSScreen.main {
                let clamped = OverlayLayoutMath.clampPetOrigin(petPanel.frame.origin, petSize: size, within: screen.visibleFrame)
                petPanel.setFrameOrigin(clamped)
            }
        }
        hostingView?.rootView = AnyView(content)
        repositionOverlayIfVisible()
    }

    public func hidePet() {
        popover.performClose(nil)
        petPanel.orderOut(nil)
        hideOverlay()
    }

    public func bringToFront() {
        guard let screen = NSScreen.main else { return }
        let clamped = OverlayLayoutMath.clampPetOrigin(petPanel.frame.origin, petSize: petPanel.frame.size, within: screen.visibleFrame)
        petPanel.setFrameOrigin(clamped)
        petPanel.orderFrontRegardless()
        repositionOverlayIfVisible()
    }

    public func resetPositionToCorner() {
        guard let screen = NSScreen.main else { return }
        let visible = screen.visibleFrame
        let target = CGPoint(x: visible.maxX - petPanel.frame.width - 28, y: visible.minY + 28)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.28
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            petPanel.animator().setFrameOrigin(target)
        }
        onPositionCommitted?(target, Self.displayID(for: screen))
        repositionOverlayIfVisible()
    }

    public func animateMove(to origin: CGPoint, duration: TimeInterval) {
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = duration
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            petPanel.animator().setFrameOrigin(origin)
        }
    }

    // MARK: - Overlay Bubble

    private var lastOverlayBuilder: ((OverlayPlacement) -> AnyView)?

    public func showOverlay(
        centerPet: Bool = false,
        builder: @escaping (OverlayPlacement) -> AnyView
    ) {
        lastOverlayBuilder = builder
        let visible = (NSScreen.main ?? petPanel.screen)?.visibleFrame ?? currentVisibleFrame
        let dummyPlacement = OverlayLayoutMath.computeBubblePlacement(
            petFrame: petPanel.frame,
            bubbleSize: CGSize(width: 340, height: 150),
            within: visible
        )

        let view = builder(dummyPlacement)
        let host: NSHostingView<AnyView>
        if let existing = overlayHostingView {
            existing.rootView = view
            host = existing
        } else {
            host = NSHostingView(rootView: view)
            overlayPanel.contentView = host
            overlayHostingView = host
        }

        host.layoutSubtreeIfNeeded()
        let fitting = host.fittingSize
        let bubbleSize = CGSize(width: max(300, fitting.width), height: max(84, fitting.height))

        let wasOverlayVisible = overlayPanel.isVisible
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        let applyAndFadeIn = { [weak self] in
            guard let self else { return }
            if centerPet {
                let targetPetOrigin = OverlayLayoutMath.centeredPetOrigin(
                    petSize: self.petPanel.frame.size,
                    estimatedBubbleHeight: bubbleSize.height,
                    within: visible
                )
                self.petPanel.setFrameOrigin(targetPetOrigin)
                self.petPanel.orderFrontRegardless()
            }

            let placement = OverlayLayoutMath.computeBubblePlacement(
                petFrame: self.petPanel.frame,
                bubbleSize: bubbleSize,
                within: visible,
                spacing: 4
            )
            host.rootView = builder(placement)
            self.overlayPanel.setFrame(placement.frame, display: true)

            if reduceMotion {
                self.petPanel.alphaValue = 1.0
                self.overlayPanel.alphaValue = 1.0
                self.overlayPanel.orderFrontRegardless()
                return
            }

            if !wasOverlayVisible {
                self.overlayPanel.alphaValue = 0.0
            }
            self.overlayPanel.orderFrontRegardless()

            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.35
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                if centerPet {
                    self.petPanel.animator().alphaValue = 1.0
                }
                self.overlayPanel.animator().alphaValue = 1.0
            }
        }

        if centerPet && !isCenteredForAlert {
            savedOriginBeforeCenter = petPanel.frame.origin
            isCenteredForAlert = true
            popover.performClose(nil)

            if reduceMotion {
                applyAndFadeIn()
            } else {
                // Smooth fade out from resting spot, then teleport to center and fade in together
                NSAnimationContext.runAnimationGroup({ ctx in
                    ctx.duration = 0.22
                    ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
                    self.petPanel.animator().alphaValue = 0.0
                }, completionHandler: {
                    Task { @MainActor in
                        applyAndFadeIn()
                    }
                })
            }
        } else {
            applyAndFadeIn()
        }
    }

    public func hideOverlayAndReturnIfNeeded() {
        lastOverlayBuilder = nil
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        if isCenteredForAlert, let returnOrigin = savedOriginBeforeCenter {
            isCenteredForAlert = false
            savedOriginBeforeCenter = nil

            let finishReturn = { [weak self] in
                guard let self else { return }
                self.overlayPanel.orderOut(nil)
                self.overlayPanel.alphaValue = 1.0
                let clamped = OverlayLayoutMath.clampPetOrigin(
                    returnOrigin,
                    petSize: self.petPanel.frame.size,
                    within: self.currentVisibleFrame
                )
                self.petPanel.setFrameOrigin(clamped)
                self.petPanel.orderFrontRegardless()

                if reduceMotion {
                    self.petPanel.alphaValue = 1.0
                    return
                }
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.30
                    ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    self.petPanel.animator().alphaValue = 1.0
                }
            }

            if reduceMotion {
                finishReturn()
            } else {
                NSAnimationContext.runAnimationGroup({ ctx in
                    ctx.duration = 0.28
                    ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
                    self.overlayPanel.animator().alphaValue = 0.0
                    self.petPanel.animator().alphaValue = 0.0
                }, completionHandler: {
                    Task { @MainActor in
                        finishReturn()
                    }
                })
            }
            return
        }

        guard overlayPanel.isVisible else { return }
        if reduceMotion {
            overlayPanel.orderOut(nil)
            overlayPanel.alphaValue = 1.0
            return
        }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.22
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            self.overlayPanel.animator().alphaValue = 0.0
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                self?.overlayPanel.orderOut(nil)
                self?.overlayPanel.alphaValue = 1.0
            }
        })
    }

    public func hideOverlay() {
        hideOverlayAndReturnIfNeeded()
    }

    public func repositionOverlayIfVisible() {
        guard overlayPanel.isVisible, let builder = lastOverlayBuilder else { return }
        let visible = currentVisibleFrame
        let size = overlayPanel.frame.size
        let placement = OverlayLayoutMath.computeBubblePlacement(
            petFrame: petPanel.frame,
            bubbleSize: size,
            within: visible,
            spacing: 4
        )
        overlayHostingView?.rootView = builder(placement)
        overlayPanel.setFrame(placement.frame, display: true)
    }

    // MARK: - Status Popover

    public func togglePopover(content: some View) {
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        popover.contentViewController = NSHostingController(rootView: content)
        let anchorRect = hostContainer.bounds.insetBy(dx: 16, dy: 16)
        popover.show(relativeTo: anchorRect, of: hostContainer, preferredEdge: .maxY)
    }

    public func closePopover() {
        popover.performClose(nil)
    }

    // MARK: - Screen Helpers

    private func screenContaining(point: NSPoint) -> NSScreen? {
        NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) }
    }

    public static func displayID(for screen: NSScreen?) -> String {
        guard let screen,
              let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return "default"
        }
        return number.stringValue
    }
}
