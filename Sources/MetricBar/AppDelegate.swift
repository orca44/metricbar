import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = Monitor()
    private var statusItem: NSStatusItem!
    private lazy var panel = PanelController(model: model)

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.imagePosition = .imageOnly
        }
        model.onUpdate = { [weak self] in self?.render() }
        model.start()
    }

    private func render() {
        guard let button = statusItem.button else { return }
        button.image = StatusRenderer.image(style: model.barStyle, blocks: model.statusBlocks())
        let summary = "CPU \(percentText(model.cpu.total)), GPU \(percentText(model.gpu.utilization)), "
            + "memory \(percentText(model.memory.fraction)), "
            + "download \(rateText(model.net.inbound)), upload \(rateText(model.net.outbound))"
        button.setAccessibilityLabel(summary)
        button.toolTip = summary
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            panel.close()
            let menu = NSMenu()
            menu.addItem(withTitle: "Quit MetricBar", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
        } else {
            panel.toggle(from: sender)
        }
    }
}
