import SwiftUI

extension View {
    /// On iOS, a 44-point touch area around a small control (DESIGN_IOS.md
    /// §3.2): the Mac's panels have small icon menus that a finger can't hit
    /// reliably. The Mac's pointer needs none, so there it does nothing.
    @ViewBuilder
    func touchTarget() -> some View {
        #if os(iOS)
            frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        #else
            self
        #endif
    }
}
