#if os(iOS)
    import Foundation
    import MudCore
    import MudOutputCore
    @testable import MudOutputView_iOS
    import Testing
    import UIKit

    /// I3 (#97): keeping the reader's place, selection, copy with colour,
    /// links and font sizing.
    @Suite("Output view parity (iOS)", .serialized)
    @MainActor
    struct OutputParityTests {
        private func makeView(evictionBatch: Int = 1000) -> (MudOutputTextView, OutputRenderer) {
            let textView = MudOutputTextView()
            textView.frame = CGRect(x: 0, y: 0, width: 390, height: 600)
            let renderer = OutputRenderer(
                textView: textView,
                font: .monospacedSystemFont(ofSize: 11, weight: .regular),
                frameInterval: .seconds(60)
            )
            renderer.evictionBatch = evictionBatch
            return (textView, renderer)
        }

        /// Flush until `done` holds, or time out.
        private func flush(_ renderer: OutputRenderer, until done: () -> Bool) async throws {
            let deadline = ContinuousClock.now + .seconds(5)
            while ContinuousClock.now < deadline {
                renderer.flushPending()
                if done() { return }
                try await Task.sleep(for: .milliseconds(5))
            }
        }

        private func append(_ store: ScrollbackStore, _ range: Range<Int>) async {
            for index in range {
                await store.append(text: "line \(index)")
            }
        }

        private func layOutEverything(_ textView: MudOutputTextView) {
            textView.layoutIfNeeded()
            if let layoutManager = textView.textLayoutManager {
                layoutManager.ensureLayout(for: layoutManager.documentRange)
            }
        }

        /// The text of the line at the top of the view.
        private func topLine(_ textView: MudOutputTextView) -> String? {
            layOutEverything(textView)
            guard let offset = textView.topVisibleOffset() else { return nil }
            let text = textView.textStorage.mutableString
            let paragraph = text.paragraphRange(for: NSRange(location: offset, length: 0))
            return text.substring(with: paragraph).trimmingCharacters(in: .newlines)
        }

        private func scrollUp(_ textView: MudOutputTextView, to offsetY: CGFloat) {
            layOutEverything(textView)
            textView.followsBottom = false
            textView.setContentOffset(CGPoint(x: 0, y: offsetY), animated: false)
        }

        // MARK: - The welcome picture (#127)

        @Test("A line marked to fit takes one row on a phone; the same line unmarked wraps")
        func welcomePictureFits() async throws {
            let store = ScrollbackStore()
            let (textView, renderer) = makeView()
            await renderer.attach(to: store)
            let picture = Line(id: LineID(0), text: String(repeating: "#", count: 77))
            await store.append(picture.fittingWidth())
            await store.append(picture)
            try await flush(renderer) { renderer.lineCount == 2 }
            renderer.detach()
            layOutEverything(textView)

            var rows: [Int] = []
            let layout = try #require(textView.textLayoutManager)
            layout.enumerateTextLayoutFragments(
                from: layout.documentRange.location,
                options: [.ensuresLayout]
            ) {
                rows.append($0.textLineFragments.count)
                return true
            }
            #expect(rows.prefix(2) == [1, 2])
        }

        // MARK: - Keeping the reader's place

        @Test("Scrolled up, a trim of old lines leaves the line being read in place")
        func anchorSurvivesTrim() async throws {
            let store = ScrollbackStore(maxLines: 100)
            let (textView, renderer) = makeView(evictionBatch: 20)
            await renderer.attach(to: store)
            await append(store, 0..<100)
            try await flush(renderer) { renderer.lineCount == 100 }
            scrollUp(textView, to: 600)
            let before = try #require(topLine(textView))

            await append(store, 100..<130)
            try await flush(renderer) {
                textView.textStorage.string.hasSuffix("line 129") && renderer.lineCount <= 100
            }
            renderer.detach()

            #expect(!textView.textStorage.string.contains("line 0\n"))
            #expect(topLine(textView) == before)
        }

        @Test("Scrolled up, appends below don't move the view")
        func appendsDontMove() async throws {
            let store = ScrollbackStore()
            let (textView, renderer) = makeView()
            await renderer.attach(to: store)
            await append(store, 0..<100)
            try await flush(renderer) { renderer.lineCount == 100 }
            scrollUp(textView, to: 300)
            let before = try #require(topLine(textView))

            await append(store, 100..<160)
            try await flush(renderer) { renderer.lineCount == 160 }
            renderer.detach()

            #expect(topLine(textView) == before)
        }

        // MARK: - Selection

        @Test("A trim moves a selection below it, and drops one it cuts into")
        func selectionThroughTrim() async throws {
            let store = ScrollbackStore(maxLines: 100)
            let (textView, renderer) = makeView(evictionBatch: 20)
            await renderer.attach(to: store)
            await append(store, 0..<100)
            try await flush(renderer) { renderer.lineCount == 100 }
            let text = textView.textStorage.mutableString
            let kept = text.range(of: "line 80")
            textView.selectedRange = kept

            await append(store, 100..<130)
            try await flush(renderer) {
                textView.textStorage.string.hasSuffix("line 129") && renderer.lineCount <= 100
            }
            #expect(textView.textStorage.mutableString.substring(with: textView.selectedRange) == "line 80")

            textView.selectedRange = textView.textStorage.mutableString.range(of: "line 31")
            await append(store, 130..<160)
            try await flush(renderer) {
                textView.textStorage.string.hasSuffix("line 159") && renderer.lineCount <= 100
            }
            renderer.detach()
            #expect(textView.selectedRange.length == 0)
        }

        // MARK: - Copy with colour

        @Test("The three copy formats encode the selection like macOS")
        func copyFormats() async throws {
            let store = ScrollbackStore()
            let (textView, renderer) = makeView()
            await renderer.attach(to: store)
            let red = StyleAttributes(foreground: .named(.red))
            await store.append(text: "danger", runs: [StyledRun(utf16Range: 0..<6, style: red)])
            try await flush(renderer) { renderer.lineCount == 1 }
            renderer.detach()

            let range = NSRange(location: 0, length: 6)
            let ansi = try #require(textView.copyText(in: range, as: .colourCodes))
            let aardwolf = try #require(textView.copyText(in: range, as: .aardwolfCodes))
            let html = try #require(textView.copyText(in: range, as: .html))
            #expect(ansi.contains("\u{1B}[") && ansi.contains("danger"))
            #expect(aardwolf.contains("@") && aardwolf.contains("danger"))
            #expect(html.contains("<span") && html.contains("danger"))
            #expect(textView.copyText(in: NSRange(location: 0, length: 0), as: .html) == nil)
        }

        // MARK: - Links

        @Test("A command link resolves to its command; a web link to none")
        func linkCommands() throws {
            let command = try #require(CommandLinkURI.url(for: "spset tell"))
            #expect(MudOutputTextView.command(for: command) == "spset tell")
            #expect(try MudOutputTextView
                .command(for: #require(URL(string: "https://www.aardwolf.com"))) == nil)
        }

        // MARK: - Font sizing

        @Test("A pinch rounds to whole points within 8–24")
        func pinchSizes() {
            #expect(MudOutputView.pinchedSize(from: 11, scale: 1.5) == 17)
            #expect(MudOutputView.pinchedSize(from: 11, scale: 0.1) == 8)
            #expect(MudOutputView.pinchedSize(from: 13, scale: 4) == 24)
        }

        @Test("A new font size re-renders every line at that size")
        func fontChangeKeepsLines() async throws {
            let store = ScrollbackStore()
            let (textView, renderer) = makeView()
            await renderer.attach(to: store)
            await append(store, 0..<50)
            try await flush(renderer) { renderer.lineCount == 50 }

            await renderer.setFont(.monospacedSystemFont(ofSize: 16, weight: .regular))
            renderer.detach()

            #expect(renderer.lineCount == 50)
            #expect(textView.textStorage.string.hasPrefix("line 0\nline 1"))
            let font = textView.textStorage.attribute(.font, at: 0, effectiveRange: nil) as? UIFont
            #expect(font?.pointSize == 16)
        }
    }
#endif
