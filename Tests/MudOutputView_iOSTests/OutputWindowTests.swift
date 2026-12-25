#if os(iOS)
    import Foundation
    import MudCore
    import MudOutputCore
    @testable import MudOutputView_iOS
    import Testing
    import UIKit

    /// The output lays out only its newest lines while it follows the bottom,
    /// and loads older ones as the reader scrolls back (D-148).
    @Suite("Output window (iOS)")
    @MainActor
    struct OutputWindowTests {
        private let textView = MudOutputTextView()
        private let renderer: OutputRenderer
        private let store = ScrollbackStore()

        init() {
            textView.frame = CGRect(x: 0, y: 0, width: 390, height: 300)
            // A long frame interval: the tests drive flushes themselves.
            renderer = OutputRenderer(
                textView: textView,
                font: .monospacedSystemFont(ofSize: 11, weight: .regular),
                frameInterval: .seconds(60)
            )
            renderer.windowLines = 100
            renderer.windowSlack = 40
            renderer.historyPage = 50
        }

        private func append(_ range: Range<Int>) async throws {
            await store.appendBatch(range.map { Line(id: LineID(0), text: "line \($0)") })
            try await flush(until: { textView.textStorage.string.hasSuffix("line \(range.upperBound - 1)") })
        }

        private func flush(until done: () -> Bool) async throws {
            let deadline = ContinuousClock.now + .seconds(5)
            while !done(), ContinuousClock.now < deadline {
                renderer.flushPending()
                try await Task.sleep(for: .milliseconds(5))
            }
            #expect(done())
        }

        private var firstLine: String {
            String(textView.textStorage.string.prefix { $0 != "\n" })
        }

        /// The text of the line at the top of the view.
        private var topLine: String? {
            guard let offset = textView.topVisibleOffset() else { return nil }
            let text = textView.textStorage.string as NSString
            return text.substring(with: text.lineRange(for: NSRange(location: offset, length: 0)))
                .trimmingCharacters(in: .newlines)
        }

        @Test("Following, only the newest lines are rendered, however many arrive")
        func bounded() async throws {
            await renderer.attach(to: store)
            for start in stride(from: 0, to: 1000, by: 30) {
                try await append(start..<(start + 30))
                #expect(renderer.lineCount <= 140)
            }
            #expect(textView.textStorage.string.hasSuffix("line 1019"))
            #expect(textView.isNearBottom)
            #expect(await store.count == 1020)
        }

        @Test("A long scrollback opens on its newest lines")
        func opens() async {
            await store.appendBatch((0..<1000).map { Line(id: LineID(0), text: "line \($0)") })
            await renderer.attach(to: store)
            #expect(renderer.lineCount == 100)
            #expect(firstLine == "line 900")
        }

        @Test("Scrolling back loads older lines above, and what's being read stays put")
        func loadsHistory() async throws {
            await store.appendBatch((0..<1000).map { Line(id: LineID(0), text: "line \($0)") })
            await renderer.attach(to: store)
            textView.scrollViewWillBeginDragging(textView)
            textView.setContentOffset(CGPoint(x: 0, y: 200), animated: false)
            let read = topLine
            try await flush(until: { renderer.lineCount == 150 })
            #expect(firstLine == "line 850")
            #expect(topLine == read)
            #expect(!textView.followsBottom)
        }

        @Test("All of the scrollback can be reached, and asking past its start is harmless")
        func reachesTheStart() async throws {
            await store.appendBatch((0..<330).map { Line(id: LineID(0), text: "line \($0)") })
            await renderer.attach(to: store)
            textView.scrollViewWillBeginDragging(textView)
            for _ in 0..<12 {
                textView.setContentOffset(CGPoint(x: 0, y: 1), animated: false)
                textView.setContentOffset(.zero, animated: false)
                try await Task.sleep(for: .milliseconds(20))
            }
            #expect(renderer.lineCount == 330)
            #expect(firstLine == "line 0")
        }

        @Test("New lines while reading back drop nothing; returning to the bottom lets go of history")
        func returns() async throws {
            await store.appendBatch((0..<1000).map { Line(id: LineID(0), text: "line \($0)") })
            await renderer.attach(to: store)
            textView.scrollViewWillBeginDragging(textView)
            textView.setContentOffset(.zero, animated: false)
            try await flush(until: { renderer.lineCount >= 150 })
            let oldest = firstLine
            try await append(1000..<1100)
            #expect(renderer.lineCount >= 250)
            #expect(textView.textStorage.string.contains(oldest + "\n"))
            // No new line is needed for the trim.
            textView.returnToNewest(reason: "send")
            try await flush(until: { renderer.lineCount == 100 })
            #expect(textView.isNearBottom)
            #expect(textView.textStorage.string.hasSuffix("line 1099"))
        }

        @Test("A selection held while older lines load still covers the same text")
        func selection() async throws {
            await store.appendBatch((0..<1000).map { Line(id: LineID(0), text: "line \($0)") })
            await renderer.attach(to: store)
            textView.scrollViewWillBeginDragging(textView)
            let range = (textView.textStorage.string as NSString).range(of: "line 905")
            textView.selectedRange = range
            textView.setContentOffset(CGPoint(x: 0, y: 10), animated: false)
            try await flush(until: { renderer.lineCount == 150 })
            let selected = (textView.textStorage.string as NSString).substring(with: textView.selectedRange)
            #expect(selected == "line 905")
        }

        @Test("A text-size change far back keeps the line being read")
        func fontFarBack() async throws {
            await store.appendBatch((0..<1000).map { Line(id: LineID(0), text: "line \($0)") })
            await renderer.attach(to: store)
            textView.scrollViewWillBeginDragging(textView)
            for wanted in [150, 200, 250] {
                textView.setContentOffset(CGPoint(x: 0, y: 5), animated: false)
                try await flush(until: { renderer.lineCount == wanted })
            }
            textView.setContentOffset(CGPoint(x: 0, y: 400), animated: false)
            let read = try #require(topLine)
            await renderer.setFont(.monospacedSystemFont(ofSize: 14, weight: .regular))
            #expect(topLine == read)
        }
    }
#endif
