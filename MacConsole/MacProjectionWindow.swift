import AppKit
import SwiftUI

@MainActor
final class MacProjectionWindow: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    var onClose: (() -> Void)?

    func open<V: View>(on screen: NSScreen, content: V) {
        close()
        let window = NSWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false, screen: screen)
        window.isReleasedWhenClosed = false
        window.backgroundColor = .black
        window.contentView = NSHostingView(rootView: content)
        window.delegate = self
        window.setFrame(screen.frame, display: true)
        window.orderFrontRegardless()
        self.window = window
    }

    func resize(to screen: NSScreen) {
        window?.setFrame(screen.frame, display: true)
    }

    func close() {
        window?.close()
        window = nil
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
        onClose?()
    }
}
