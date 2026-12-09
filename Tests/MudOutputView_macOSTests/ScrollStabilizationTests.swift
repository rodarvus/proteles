#if os(macOS)
    import AppKit
    import MudCore
    import MudOutputCore
    @testable import MudOutputView_macOS
    import Testing

    @Suite("Output scroll stabilization", .serialized)
    @MainActor
    struct ScrollStabilizationTests {
        @Test("ordinary appends preserve a review viewport at the tail")
        func ordinaryAppendPreservesReviewViewport() async throws {
            let viewport = TestViewport(height: 160)
            let store = ScrollbackStore(maxLines: 500)
            let coordinator = RenderCoordinator(
                textView: viewport.textView,
                frameInterval: .milliseconds(10)
            )
            await coordinator.attach(to: store)
            defer { coordinator.detach() }

            for index in 0..<100 {
                await store.append(text: "line \(index) content")
            }
            try await Task.sleep(for: .milliseconds(250))
            viewport.scrollView.beginReviewing(reason: "selection")
            let originBeforeAppend = viewport.scrollView.contentView.bounds.origin.y

            await store.append(text: "line 100 content")
            try await Task.sleep(for: .milliseconds(100))

            #expect(coordinator.currentScrollMode == .reviewing)
            #expect(abs(viewport.scrollView.contentView.bounds.origin.y - originBeforeAppend) < 1)
            #expect(viewport.distanceFromBottom > 1)
        }

        @Test("selecting visible tail output keeps following")
        func selectingVisibleTailOutputKeepsFollowing() async throws {
            let viewport = TestViewport(height: 120)
            let store = ScrollbackStore(maxLines: 500)
            let coordinator = RenderCoordinator(
                textView: viewport.textView,
                palette: .xtermDefault,
                frameInterval: .milliseconds(10)
            )
            await coordinator.attach(to: store)
            defer { coordinator.detach() }

            for index in 0..<100 {
                await store.append(text: "line \(index) content")
            }
            try await Task.sleep(for: .milliseconds(250))
            let range = (viewport.textView.string as NSString).range(of: "line 99 content")
            let interactionGeneration = viewport.scrollView.userInteractionGeneration

            viewport.textView.setSelectedRange(range)
            viewport.textView.textViewDidChangeSelection(
                Notification(name: NSTextView.didChangeSelectionNotification)
            )
            await Task.yield()

            #expect(viewport.scrollView.scrollMode == .followingTail)
            #expect(viewport.scrollView.userInteractionGeneration == interactionGeneration)

            await store.append(text: "line 100 content")
            try await Task.sleep(for: .milliseconds(100))

            #expect(viewport.scrollView.scrollMode == .followingTail)
            #expect(viewport.distanceFromBottom <= 1)
            #expect(viewport.textView.selectedRange() == range)
        }

        @Test("selecting visible tail output does not cancel reconciliation")
        func selectingVisibleTailOutputDoesNotCancelReconciliation() async throws {
            let viewport = TestViewport(height: 120)
            let store = ScrollbackStore(maxLines: 500)
            let coordinator = RenderCoordinator(
                textView: viewport.textView,
                palette: .xtermDefault,
                frameInterval: .milliseconds(10)
            )
            await coordinator.attach(to: store)
            defer { coordinator.detach() }

            for index in 0..<100 {
                await store.append(text: "line \(index) content")
            }
            try await Task.sleep(for: .milliseconds(250))
            coordinator.requestTailReconciliation(in: viewport.textView, source: "unit")
            let interactionGeneration = viewport.scrollView.userInteractionGeneration
            let range = (viewport.textView.string as NSString).range(of: "line 99 content")

            viewport.textView.setSelectedRange(range)
            viewport.textView.textViewDidChangeSelection(
                Notification(name: NSTextView.didChangeSelectionNotification)
            )
            try await Task.sleep(for: .milliseconds(100))

            #expect(viewport.scrollView.scrollMode == .followingTail)
            #expect(viewport.scrollView.userInteractionGeneration == interactionGeneration)
            #expect(viewport.distanceFromBottom <= 1)
            #expect(TextViewportProbe.viewportEndsAtStorageEnd(in: viewport.textView) == true)
        }

        @Test("page navigation keeps one wrapped visual row as overlap")
        func pageNavigationKeepsOneWrappedVisualRowAsOverlap() async throws {
            let viewport = TestViewport(width: 220, height: 137)
            viewport.textView.string = (0..<80)
                .map { "line \($0) content that wraps into several visual rows at this width" }
                .joined(separator: "\n")
            viewport.window.contentView?.layoutSubtreeIfNeeded()
            viewport.scrollView.followTailAndScrollToBottom(reason: "unit-tail")
            await Task.yield()

            let visibleHeight = viewport.scrollView.contentView.documentVisibleRect.height
            let font = try #require(viewport.textView.font)
            let lineHeight = NSLayoutManager().defaultLineHeight(for: font)
            let visibleRows = floor(visibleHeight / lineHeight)
            let expectedStep = (visibleRows - 1) * lineHeight
            let bottomOrigin = viewport.scrollView.contentView.bounds.origin.y
            let selection = viewport.textView.selectedRange()

            viewport.textView.scrollPageUp(nil)
            let reviewOrigin = viewport.scrollView.contentView.bounds.origin.y

            #expect(abs((bottomOrigin - reviewOrigin) - expectedStep) <= 1)
            #expect(viewport.scrollView.scrollMode == .reviewing)
            #expect(viewport.textView.selectedRange() == selection)

            viewport.textView.scrollPageDown(nil)

            #expect(viewport.scrollView.scrollMode == .followingTail)
            #expect(abs(viewport.distanceFromBottom) < 1)

            viewport.textView.scrollPageUp(nil)
            viewport.textView.scrollPageUp(nil)
            let secondReviewOrigin = viewport.scrollView.contentView.bounds.origin.y

            #expect(abs((reviewOrigin - secondReviewOrigin) - expectedStep) <= 1)
            #expect(viewport.scrollView.scrollMode == .reviewing)

            viewport.textView.scrollPageDown(nil)

            #expect(viewport.scrollView.scrollMode == .reviewing)

            viewport.textView.scrollPageDown(nil)

            #expect(viewport.scrollView.scrollMode == .followingTail)
            #expect(abs(viewport.distanceFromBottom) < 1)
            #expect(viewport.textView.selectedRange() == selection)
        }

        @Test("deferred anchor refinement yields to a newer gesture")
        func deferredAnchorRefinementYieldsToGesture() async throws {
            let viewport = TestViewport(height: 160)
            let lines = (0..<100).map { "line \($0) content\n" }
            viewport.textView.string = lines.joined()
            viewport.window.contentView?.layoutSubtreeIfNeeded()
            let spans = lines.enumerated().map { index, line in
                RenderedLineSpan(id: LineID(UInt64(index)), utf16Length: line.utf16.count)
            }
            let range = (viewport.textView.string as NSString).range(of: "line 50 content")
            viewport.textView.scrollRangeToVisible(range)
            viewport.scrollView.beginReviewing(reason: "unit-review")
            let anchor = try #require(TextViewportProbe.captureAnchor(
                in: viewport.textView,
                renderedLines: spans
            ))

            _ = TextViewportProbe.restoreAnchor(
                anchor,
                in: viewport.textView,
                renderedLines: spans
            )
            let userRange = (viewport.textView.string as NSString).range(of: "line 5 content")
            viewport.textView.scrollRangeToVisible(userRange)
            viewport.scrollView.noteUserScroll(reason: "unit-review")
            viewport.scrollView.reflectScrolledClipView(viewport.scrollView.contentView)
            let userOrigin = viewport.scrollView.contentView.bounds.origin.y
            try await Task.sleep(for: .milliseconds(50))

            #expect(abs(viewport.scrollView.contentView.bounds.origin.y - userOrigin) < 1)
        }

        @Test("coarse wheel deltas always produce at least one whole row")
        func coarseWheelDeltasProduceWholeRows() {
            #expect(CoarseWheelNavigation.rowDelta(
                scrollingDeltaY: 0.1,
                hasPreciseScrollingDeltas: false
            ) == 1)
            #expect(CoarseWheelNavigation.rowDelta(
                scrollingDeltaY: -0.1,
                hasPreciseScrollingDeltas: false
            ) == -1)
            #expect(CoarseWheelNavigation.rowDelta(
                scrollingDeltaY: 2.4,
                hasPreciseScrollingDeltas: false
            ) == 2)
            #expect(CoarseWheelNavigation.rowDelta(
                scrollingDeltaY: 0.1,
                hasPreciseScrollingDeltas: true
            ) == nil)
        }

        @Test("one coarse wheel row enters review and the reverse returns to tail")
        func oneCoarseWheelRowRoundTripsTail() async throws {
            let viewport = TestViewport(width: 220, height: 137)
            viewport.textView.string = (0..<80)
                .map { "line \($0) content that wraps into several visual rows at this width" }
                .joined(separator: "\n")
            viewport.window.contentView?.layoutSubtreeIfNeeded()
            viewport.scrollView.followTailAndScrollToBottom(reason: "unit-tail")
            await Task.yield()

            let font = try #require(viewport.textView.font)
            let lineHeight = NSLayoutManager().defaultLineHeight(for: font)
            let bottomOrigin = viewport.scrollView.contentView.bounds.origin.y
            let upEvent = try wheelEvent(units: .line, deltaY: 1)
            viewport.scrollView.scrollWheel(with: upEvent)
            let reviewOrigin = viewport.scrollView.contentView.bounds.origin.y

            #expect(viewport.scrollView.scrollMode == .reviewing)
            #expect(abs((bottomOrigin - reviewOrigin) - lineHeight) <= 1)

            let downEvent = try wheelEvent(units: .line, deltaY: -1)
            viewport.scrollView.scrollWheel(with: downEvent)
            await Task.yield()

            #expect(viewport.scrollView.scrollMode == .followingTail)
            #expect(abs(viewport.distanceFromBottom) < 1)
        }

        @Test("new output remains between a review viewport and the live tail")
        func newOutputExtendsWheelDistanceFromTail() async throws {
            let viewport = TestViewport(height: 160)
            let store = ScrollbackStore(maxLines: 500)
            let coordinator = RenderCoordinator(
                textView: viewport.textView,
                frameInterval: .milliseconds(10)
            )
            await coordinator.attach(to: store)
            defer { coordinator.detach() }

            for index in 0..<100 {
                await store.append(text: "line \(index) content")
            }
            try await Task.sleep(for: .milliseconds(250))

            let upEvent = try wheelEvent(units: .line, deltaY: 1)
            viewport.scrollView.scrollWheel(with: upEvent)
            let reviewOrigin = viewport.scrollView.contentView.bounds.origin.y

            await store.append(text: "line 100 content")
            try await Task.sleep(for: .milliseconds(100))

            #expect(viewport.scrollView.scrollMode == .reviewing)
            #expect(abs(viewport.scrollView.contentView.bounds.origin.y - reviewOrigin) < 1)

            let downEvent = try wheelEvent(units: .line, deltaY: -1)
            viewport.scrollView.scrollWheel(with: downEvent)
            #expect(viewport.scrollView.scrollMode == .reviewing)

            viewport.scrollView.scrollWheel(with: downEvent)
            await Task.yield()

            #expect(viewport.scrollView.scrollMode == .followingTail)
            #expect(abs(viewport.distanceFromBottom) < 1)
        }

        @Test("wheel transition diagnostics preserve raw line-event fields")
        func wheelTransitionDiagnosticsPreserveRawLineEventFields() throws {
            let event = try wheelEvent(units: .line, deltaY: 2)
            let diagnostic = WheelEventDiagnostic(event: event, beforeOriginY: 100)
            let reason = diagnostic.transcriptReason(
                afterOriginY: 82,
                transition: "follow-review"
            )

            #expect(!diagnostic.hasPreciseScrollingDeltas)
            #expect(diagnostic.cgIsContinuous == 0)
            #expect(diagnostic.cgDeltaAxis1 == 2)
            #expect(reason.contains("transition-follow-review"))
            #expect(reason.contains("originBefore-100.0000"))
            #expect(reason.contains("originAfter-82.0000"))
            #expect(reason.contains("originMove--18.0000"))
        }

        @Test("live-tail refresh settles at the exact document bottom")
        func liveTailRefreshSettlesAtBottom() async throws {
            let viewport = TestViewport(height: 160)
            let tail = TestTailViewport(height: 111.5)
            let store = ScrollbackStore(maxLines: 500)
            let coordinator = RenderCoordinator(
                textView: viewport.textView,
                frameInterval: .milliseconds(10)
            )
            var healthSnapshots: [String: TextViewHealthSnapshot] = [:]
            coordinator.onHealthSnapshot = { healthSnapshots[$0.surface] = $0 }
            coordinator.attachTail(textView: tail.textView, lineCount: 50)
            await coordinator.attach(to: store)
            defer { coordinator.detach() }

            for index in 0..<100 {
                await store.append(text: "line \(index) content")
            }
            try await Task.sleep(for: .milliseconds(250))
            #expect(abs(tail.distanceFromBottom) < 0.25)

            for index in 100..<125 {
                await store.append(text: "line \(index) content")
            }
            try await Task.sleep(for: .milliseconds(150))
            #expect(abs(tail.distanceFromBottom) < 0.25)
            #expect(!tail.textView.string.hasSuffix("\n"))
            let tailHealth = try #require(healthSnapshots["main-output-tail"])
            #expect(tailHealth.isPinnedToBottom)
            #expect(abs(tailHealth.distanceFromBottom) < 0.25)
        }

        @Test("live-tail pin is exact before the next layout turn")
        func liveTailPinIsImmediatelyExact() {
            let tail = TestTailViewport(height: 111.5)
            tail.textView.string = (0..<50)
                .map { "line \($0) content that wraps across the tail viewport\n" }
                .joined()

            tail.scrollView.scrollToDocumentBottom()
            tail.window.contentView?.layoutSubtreeIfNeeded()
            #expect(abs(tail.distanceFromBottom) < 0.25)

            tail.scrollView.setFrameSize(NSSize(width: 600, height: 173.5))
            tail.scrollView.scrollToDocumentBottom()
            tail.window.contentView?.layoutSubtreeIfNeeded()
            #expect(abs(tail.distanceFromBottom) < 0.25)
        }

        private func wheelEvent(units: CGScrollEventUnit, deltaY: Int32) throws -> NSEvent {
            let cgEvent = try #require(CGEvent(
                scrollWheelEvent2Source: nil,
                units: units,
                wheelCount: 1,
                wheel1: deltaY,
                wheel2: 0,
                wheel3: 0
            ))
            return try #require(NSEvent(cgEvent: cgEvent))
        }
    }

    @MainActor
    private final class TestViewport {
        let window: NSWindow
        let scrollView: BottomPinnedOutputScrollView
        let textView: MudTextView

        init(width: CGFloat = 600, height: CGFloat) {
            window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                styleMask: [.titled],
                backing: .buffered,
                defer: false
            )
            scrollView = BottomPinnedOutputScrollView(
                frame: NSRect(x: 0, y: 0, width: width, height: height)
            )
            textView = MudTextView()
            textView.delegate = textView
            textView.minSize = .zero
            textView.maxSize = NSSize(
                width: CGFloat.greatestFiniteMagnitude,
                height: CGFloat.greatestFiniteMagnitude
            )
            textView.isVerticallyResizable = true
            textView.isHorizontallyResizable = false
            textView.autoresizingMask = [.width]
            textView.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
            textView.textContainerInset = NSSize(width: 8, height: 8)
            textView.textContainer?.widthTracksTextView = true
            textView.textContainer?.lineFragmentPadding = 0
            scrollView.documentView = textView
            window.contentView = scrollView
            window.contentView?.layoutSubtreeIfNeeded()
        }

        var distanceFromBottom: CGFloat {
            let documentHeight = scrollView.documentView?.frame.height ?? 0
            return documentHeight - scrollView.contentView.documentVisibleRect.maxY
        }
    }

    @MainActor
    private final class TestTailViewport {
        let window: NSWindow
        let scrollView: PassthroughScrollView
        let textView: MudTextView

        init(height: CGFloat) {
            window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 600, height: height),
                styleMask: [.titled],
                backing: .buffered,
                defer: false
            )
            scrollView = PassthroughScrollView(
                frame: NSRect(x: 0, y: 0, width: 600, height: height)
            )
            textView = MudTextView()
            textView.delegate = textView
            textView.minSize = .zero
            textView.maxSize = NSSize(
                width: CGFloat.greatestFiniteMagnitude,
                height: CGFloat.greatestFiniteMagnitude
            )
            textView.isVerticallyResizable = true
            textView.isHorizontallyResizable = false
            textView.autoresizingMask = [.width]
            textView.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
            textView.textContainerInset = NSSize(width: 8, height: 8)
            textView.textContainer?.widthTracksTextView = true
            textView.textContainer?.lineFragmentPadding = 0
            scrollView.documentView = textView
            window.contentView = scrollView
            window.contentView?.layoutSubtreeIfNeeded()
        }

        var distanceFromBottom: CGFloat {
            let documentHeight = scrollView.documentView?.frame.height ?? 0
            return documentHeight - scrollView.contentView.documentVisibleRect.maxY
        }
    }
#endif
