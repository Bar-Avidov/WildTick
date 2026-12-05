import SwiftUI
import AppKit

extension View {
    /// Size a pop-up sheet so it never runs under the Dock (or off the screen):
    /// as tall as `idealHeight`, but no taller than the space between the top of the
    /// window's toolbar and the top of the Dock. Its content scrolls if it's cut shorter.
    /// Use this for every sheet the app opens.
    func fitAboveDock(width: CGFloat, idealHeight: CGFloat) -> some View {
        frame(width: width, height: SheetSize.height(ideal: idealHeight))
    }
}

enum SheetSize {
    @MainActor static func height(ideal: CGFloat) -> CGFloat {
        let window = NSApp.keyWindow ?? NSApp.mainWindow
        guard let screen = window?.screen ?? NSScreen.main else { return ideal }
        // visibleFrame = the screen minus the menu bar and the Dock.
        let visible = screen.visibleFrame
        // A sheet hangs from just under the window's toolbar (~52 pt below the window's top).
        let top = min(window.map { $0.frame.maxY - 52 } ?? visible.maxY, visible.maxY)
        let room = top - visible.minY - 16   // a little gap above the Dock
        return max(420, min(ideal, room))
    }
}
