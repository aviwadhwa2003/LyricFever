import SwiftUI
import AppKit

/// Calls `onPress` as soon as the mouse goes down on the toolbar item with this tooltip, the way a menu
/// opens. A toolbar toggle by itself only acts when the click is released.
struct ToolbarPressMonitor: NSViewRepresentable {
    let toolTip: String
    var onPress: () -> Void

    final class MonitorView: NSView {
        var toolTipToMatch = ""
        var onPress: () -> Void = {}
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                MainActor.assumeIsolated {
                    guard let self, self.isOnItem(event) else { return event }
                    DispatchQueue.main.async { self.onPress() }
                    // Swallowed, so the toggle doesn't act a second time on release.
                    return nil
                }
            }
        }

        private func isOnItem(_ event: NSEvent) -> Bool {
            // In full screen the item sits in the toolbar's own window, so compare against the item's window.
            guard let item = window?.toolbar?.items.first(where: { $0.toolTip == toolTipToMatch }),
                  let view = item.view, view.window === event.window else { return false }
            return view.bounds.contains(view.convert(event.locationInWindow, from: nil))
        }
    }

    func makeNSView(context: Context) -> MonitorView { MonitorView() }
    func updateNSView(_ view: MonitorView, context: Context) {
        view.toolTipToMatch = toolTip
        view.onPress = onPress
    }
}
