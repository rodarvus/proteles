import SwiftUI

#if os(macOS)
    #Preview {
        VStack(spacing: 0) {
            Color.black.frame(maxWidth: .infinity, maxHeight: .infinity)
            CommandInputView { command in
                print("submit: \(command)")
            }
        }
        .frame(width: 600, height: 200)
    }
#endif
