#if os(iOS)
    import Foundation
    import MudCore
    import MudOutputCore
    @testable import MudOutputView_iOS
    import Testing
    import UIKit

    /// Following the newest line is the reader's decision: drags and the
    /// end of a flick, a send, and the newest-line button (DESIGN_IOS §6).
    /// Scrolls UIKit makes on its own while a flick runs don't count.
    @Suite("Output following (iOS)")
    @MainActor
    struct OutputFollowingTests {
        /// A view holding 200 lines, following the bottom.
        private func filledView() async throws -> (MudOutputTextView, OutputRenderer) {
            let textView = MudOutputTextView()
            textView.frame = CGRect(x: 0, y: 0, width: 390, height: 600)
            let renderer = OutputRenderer(
                textView: textView,
                font: .monospacedSystemFont(ofSize: 11, weight: .regular),
                frameInterval: .seconds(60)
            )
            let store = ScrollbackStore()
            await renderer.attach(to: store)
            for index in 0..<200 {
                await store.append(text: "line \(index)")
            }
            let deadline = ContinuousClock.now + .seconds(5)
            while renderer.lineCount < 200, ContinuousClock.now < deadline {
                renderer.flushPending()
                try await Task.sleep(for: .milliseconds(5))
            }
            renderer.detach()
            return (textView, renderer)
        }

        /// The view's bottom edge against the last line's, once it settles.
        private func gapToNewest(_ textView: MudOutputTextView) async throws -> CGFloat {
            try await Task.sleep(for: .milliseconds(400))
            return textView.contentSize.height - textView.contentOffset.y - textView.bounds.height
        }

        @Test("Resized without a layout pass, as on return with the keyboard up: still at the newest line")
        func resizeKeepsNewestLine() async throws {
            let (textView, _) = try await filledView()
            #expect(try await abs(gapToNewest(textView)) < 2)
            // Not in a window, so nothing lays it out but the view itself.
            textView.frame.size.height = 300
            #expect(try await abs(gapToNewest(textView)) < 2)
            textView.frame.size.height = 600
            #expect(try await abs(gapToNewest(textView)) < 2)
        }

        @Test("Resized while reading back: stays where the reader is")
        func resizeLeavesReaderAlone() async throws {
            let (textView, _) = try await filledView()
            textView.scrollViewWillBeginDragging(textView)
            textView.setContentOffset(CGPoint(x: 0, y: 200), animated: false)
            textView.frame.size.height = 300
            _ = try await gapToNewest(textView)
            #expect(textView.contentOffset.y == 200)
        }

        @Test("A drag stops following as it begins")
        func dragBeginStops() async throws {
            let (textView, _) = try await filledView()
            #expect(textView.followsBottom)
            textView.scrollViewWillBeginDragging(textView)
            #expect(!textView.followsBottom)
        }

        @Test("Scrolls between a drag and its end don't turn following back on")
        func scrollsDuringGestureDontCount() async throws {
            let (textView, _) = try await filledView()
            textView.scrollViewWillBeginDragging(textView)
            // At the bottom mid-gesture (as UIKit's own jump put it in the
            // Simulator): still not following until the gesture ends.
            textView.scrollViewDidScroll(textView)
            #expect(textView.isNearBottom)
            #expect(!textView.followsBottom)
        }

        @Test("A drag or flick that comes to rest at the bottom follows again")
        func restAtBottomFollows() async throws {
            let (textView, _) = try await filledView()
            textView.scrollViewWillBeginDragging(textView)
            textView.scrollViewDidEndDragging(textView, willDecelerate: false)
            #expect(textView.followsBottom)
            textView.scrollViewWillBeginDragging(textView)
            textView.scrollViewDidEndDecelerating(textView)
            #expect(textView.followsBottom)
        }

        @Test("Coming to rest away from the bottom leaves following off")
        func restAwayStaysOff() async throws {
            let (textView, _) = try await filledView()
            textView.scrollViewWillBeginDragging(textView)
            textView.setContentOffset(.zero, animated: false)
            textView.scrollViewDidEndDragging(textView, willDecelerate: false)
            #expect(!textView.followsBottom)
        }

        @Test("Returning to the newest line follows and scrolls there, telling the app")
        func returnToNewest() async throws {
            let (textView, _) = try await filledView()
            var told: [Bool] = []
            textView.onFollowingChange = { told.append($0) }
            textView.scrollViewWillBeginDragging(textView)
            textView.setContentOffset(.zero, animated: false)
            textView.scrollViewDidEndDragging(textView, willDecelerate: false)
            textView.returnToNewest(reason: "send")
            #expect(textView.followsBottom)
            #expect(textView.isNearBottom)
            #expect(told == [false, true])
        }

        @Test("The status-bar tap to the top stops following")
        func scrollToTopStops() async throws {
            let (textView, _) = try await filledView()
            textView.scrollViewDidScrollToTop(textView)
            #expect(!textView.followsBottom)
        }
    }
#endif
