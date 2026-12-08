import AppKit
import SwiftUI

public struct WindowDragGestureView: NSViewRepresentable {
    public var onDoubleClick: (() -> Void)? = nil

    public init(onDoubleClick: (() -> Void)? = nil) {
        self.onDoubleClick = onDoubleClick
    }

    public func makeNSView(context: Context) -> WindowDragNSView {
        let view = WindowDragNSView()
        view.onDoubleClick = onDoubleClick
        return view
    }

    public func updateNSView(_ nsView: WindowDragNSView, context: Context) {
        nsView.onDoubleClick = onDoubleClick
    }
}

public final class WindowDragNSView: NSView {
    public var onDoubleClick: (() -> Void)?

    public override var mouseDownCanMoveWindow: Bool { true }

    public override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            onDoubleClick?()
            return
        }
        if let window = self.window {
            window.performDrag(with: event)
            return
        }
        super.mouseDown(with: event)
    }
}
