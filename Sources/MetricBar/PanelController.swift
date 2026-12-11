import AppKit
import Combine
import SwiftUI

/// Borderless panel that can take key focus (for hover, toggles and Escape).
private final class KeyPanel: NSPanel {
    var onCancel: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

/// Shows the custom dropdown under the menu bar item and dismisses it on outside clicks.
@MainActor
final class PanelController: NSObject, NSWindowDelegate {
    private let model: Monitor
    private var panel: KeyPanel?
    private var outsideClickMonitor: Any?
    private var lastClosed = Date.distantPast
    private weak var anchor: NSStatusBarButton?
    private var sensorsObserver: AnyCancellable?

    init(model: Monitor) {
        self.model = model
        super.init()
        // The Sensors card changes the panel's height; keep the top edge pinned under the menu bar.
        sensorsObserver = model.$showSensors.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.fitToContent() }
        }
    }

    private func fitToContent() {
        guard let panel, panel.contentView != nil else { return }
        let size = contentSize()
        var frame = panel.frame
        frame.origin.y = frame.maxY - size.height
        frame.size = size
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.25
            panel.animator().setFrame(frame, display: true)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { panel.invalidateShadow() }
    }

    /// The panel's ideal size. Measured with a separate controller: a hosting view whose
    /// sizingOptions are empty reports a fitting size of zero.
    private func contentSize() -> NSSize {
        let probe = NSHostingController(rootView: PanelView(model: model))
        let size = probe.sizeThatFits(in: NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude))
        return NSSize(width: ceil(size.width), height: ceil(size.height))
    }

    var isOpen: Bool { panel != nil }

    func toggle(from button: NSStatusBarButton) {
        if isOpen {
            close()
        } else if Date().timeIntervalSince(lastClosed) > 0.25 {  // the click that closed it shouldn't reopen it
            show(from: button)
        }
    }

    private func show(from button: NSStatusBarButton) {
        guard let buttonWindow = button.window else { return }
        anchor = button

        // A fresh hosting view each time: entrance animations replay and nothing renders while closed.
        let host = NSHostingView(rootView: PanelView(model: model))
        host.sizingOptions = []  // the controller sizes the panel itself
        let size = contentSize()

        let panel = KeyPanel(contentRect: NSRect(origin: .zero, size: size),
                             styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.isReleasedWhenClosed = false
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.contentView = host
        panel.delegate = self
        panel.onCancel = { [weak self] in self?.close() }

        let buttonRect = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let visible = (buttonWindow.screen ?? NSScreen.main)?.visibleFrame ?? .zero
        let x = min(max(buttonRect.midX - size.width / 2, visible.minX + 8), visible.maxX - size.width - 8)
        let y = buttonRect.minY - size.height - 6
        let target = NSRect(x: x, y: y, width: size.width, height: size.height)

        panel.setFrame(target.offsetBy(dx: 0, dy: 10), display: false)
        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.22
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1)
            panel.animator().alphaValue = 1
            panel.animator().setFrame(target, display: true)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { panel.invalidateShadow() }

        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
        button.highlight(true)
        self.panel = panel
    }

    func close() {
        guard let panel else { return }
        self.panel = nil
        lastClosed = Date()
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        outsideClickMonitor = nil
        anchor?.highlight(false)

        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.14
            panel.animator().alphaValue = 0
        }, completionHandler: {
            MainActor.assumeIsolated {
                panel.orderOut(nil)
                panel.contentView = nil
            }
        })
    }

    nonisolated func windowDidResignKey(_ notification: Notification) {
        MainActor.assumeIsolated { close() }
    }
}
