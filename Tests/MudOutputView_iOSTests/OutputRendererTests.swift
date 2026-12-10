#if os(iOS)
    import Foundation
    import MudCore
    import MudOutputCore
    @testable import MudOutputView_iOS
    import Testing
    import UIKit

    /// The iOS output view's first milestone (I1, #95) and its per-line
    /// accessibility tree (D-120, #105).
    @Suite("OutputRenderer (iOS)")
    @MainActor
    struct OutputRendererTests {
        private func makeView() -> (MudOutputTextView, OutputRenderer) {
            let textView = MudOutputTextView()
            textView.frame = CGRect(x: 0, y: 0, width: 390, height: 600)
            // A long frame interval: the tests drive flushes themselves.
            let renderer = OutputRenderer(
                textView: textView,
                font: .monospacedSystemFont(ofSize: 11, weight: .regular),
                frameInterval: .seconds(60)
            )
            return (textView, renderer)
        }

        /// Flush until the renderer holds `lineCount` lines, or time out.
        private func flush(_ renderer: OutputRenderer, untilLines lineCount: Int) async throws {
            let deadline = ContinuousClock.now + .seconds(5)
            while ContinuousClock.now < deadline {
                renderer.flushPending()
                if renderer.lineCount == lineCount { return }
                try await Task.sleep(for: .milliseconds(5))
            }
        }

        private func labels(_ textView: MudOutputTextView) -> [String] {
            (textView.accessibilityElements ?? []).compactMap {
                ($0 as? UIAccessibilityElement)?.accessibilityLabel
            }
        }

        @Test("The view is TextKit 2, read-only, and renders the snapshot then new lines")
        func rendersSnapshotThenAppends() async throws {
            let store = ScrollbackStore()
            await store.append(text: "first")
            let (textView, renderer) = makeView()
            await renderer.attach(to: store)
            await store.append(text: "second")
            try await flush(renderer, untilLines: 2)
            renderer.detach()

            #expect(textView.textLayoutManager != nil)
            #expect(!textView.isEditable)
            #expect(textView.textStorage.string == "first\nsecond")
        }

        @Test("Each non-blank line is one accessibility element, in order, labelled with its text")
        func lineElementsInOrder() async throws {
            let store = ScrollbackStore()
            let (textView, renderer) = makeView()
            await renderer.attach(to: store)
            for text in ["You are standing in a field.", "", "Exits: north south", "   "] {
                await store.append(text: text)
            }
            try await flush(renderer, untilLines: 4)
            renderer.detach()

            #expect(!textView.isAccessibilityElement)
            #expect(labels(textView) == ["You are standing in a field.", "Exits: north south"])
            let elements = textView.accessibilityElements as? [OutputLineElement] ?? []
            #expect(elements.allSatisfy { $0.accessibilityTraits.contains(.staticText) })
        }

        @Test("New output refreshes the elements")
        func elementsFollowAppends() async throws {
            let store = ScrollbackStore()
            let (textView, renderer) = makeView()
            await renderer.attach(to: store)
            await store.append(text: "one")
            try await flush(renderer, untilLines: 1)
            #expect(labels(textView) == ["one"])

            await store.append(text: "two")
            try await flush(renderer, untilLines: 2)
            renderer.detach()
            #expect(labels(textView) == ["one", "two"])
        }

        @Test("After eviction the elements are the retained lines, and stay bounded")
        func elementsFollowEviction() async throws {
            let store = ScrollbackStore(maxLines: 5)
            let (textView, renderer) = makeView()
            renderer.evictionBatch = 3
            await renderer.attach(to: store)
            for index in 0..<20 {
                await store.append(text: "line \(index)")
            }
            // 20 appended, 15 evicted: trims of 3 run until fewer than 3 wait.
            let deadline = ContinuousClock.now + .seconds(5)
            while ContinuousClock.now < deadline {
                renderer.flushPending()
                if labels(textView).last == "line 19", renderer.lineCount < 5 + 3 { break }
                try await Task.sleep(for: .milliseconds(5))
            }
            renderer.detach()

            let current = labels(textView)
            #expect(current.count == renderer.lineCount)
            #expect(current.count < 5 + 3)
            #expect(current == (20 - current.count..<20).map { "line \($0)" })
        }

        @Test("An element's frame is its line's layout rect")
        func elementFrameIsLineRect() async throws {
            let store = ScrollbackStore()
            let (textView, renderer) = makeView()
            await renderer.attach(to: store)
            await store.append(text: "top")
            await store.append(text: "bottom")
            try await flush(renderer, untilLines: 2)
            renderer.detach()

            let elements = textView.accessibilityElements as? [OutputLineElement] ?? []
            try #require(elements.count == 2)
            let top = textView.layoutRect(for: elements[0].range)
            let bottom = textView.layoutRect(for: elements[1].range)
            #expect(!top.isNull && top.height > 0)
            #expect(bottom.minY >= top.maxY - 0.5)
        }

        @Test("Following the bottom, new output scrolls the newest line into view")
        func followsBottom() async throws {
            let store = ScrollbackStore()
            let (textView, renderer) = makeView()
            await renderer.attach(to: store)
            for index in 0..<200 {
                await store.append(text: "line \(index)")
            }
            try await flush(renderer, untilLines: 200)
            renderer.detach()

            #expect(textView.followsBottom)
            #expect(textView.contentOffset.y > 0)
            let last = textView.layoutRect(for: NSRange(location: textView.textStorage.length - 1, length: 1))
            #expect(textView.bounds.contains(CGPoint(x: textView.bounds.midX, y: last.midY)))
        }

        @Test("Scrolled up, new output leaves the view where the reader put it")
        func scrolledUpStaysPut() async throws {
            let store = ScrollbackStore()
            let (textView, renderer) = makeView()
            await renderer.attach(to: store)
            textView.followsBottom = false
            for index in 0..<200 {
                await store.append(text: "line \(index)")
            }
            try await flush(renderer, untilLines: 200)
            renderer.detach()

            #expect(textView.contentOffset.y <= 0)
        }

        @Test("Entries strip separators and skip blank lines")
        func entries() {
            let text = "ab\n\ncd" as NSString
            let spans = [
                RenderedLineSpan(id: LineID(0), utf16Length: 3),
                RenderedLineSpan(id: LineID(1), utf16Length: 1),
                RenderedLineSpan(id: LineID(2), utf16Length: 2)
            ]
            let entries = OutputLineAccessibility.entries(spans: spans, text: text)
            #expect(entries == [
                .init(label: "ab", range: NSRange(location: 0, length: 2)),
                .init(label: "cd", range: NSRange(location: 4, length: 2))
            ])
        }
    }
#endif
