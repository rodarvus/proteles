#if os(iOS)
    import MudCore
    import MudOutputCore
    import UIKit

    /// Loading older lines as the reader scrolls back (D-148). The view asks
    /// well before its first line (``MudOutputTextView/onNearTop``), so a page
    /// is usually in place by the time the reader gets there.
    extension OutputRenderer {
        /// Fetch the page above the first rendered line and add it, keeping
        /// what the reader sees where it is. One page at a time; nothing when
        /// the store has nothing older.
        func loadHistory() {
            guard !isLoadingHistory, let store, let first = document.firstLineID else { return }
            isLoadingHistory = true
            let page = historyPage
            Task { @MainActor [weak self] in
                let lines = await store.lines(before: first, limit: page)
                self?.addHistory(lines, above: first)
            }
        }

        private func addHistory(_ lines: [Line], above first: LineID) {
            // Held until the page is in place: putting it there scrolls the
            // view, which would ask for the next page from the old position.
            defer { isLoadingHistory = false }
            // Meanwhile the view may have gone back to following, or been
            // rendered afresh.
            guard let textView, !textView.followsBottom, document.firstLineID == first, !lines.isEmpty,
                  let anchor = textView.captureAnchor(spans: document.renderedLineSpans)
            else { return }
            let start = ContinuousClock.now
            let added = document.prepend(lines, to: textView.textStorage)
            guard added > 0 else { return }
            textView.invalidateLineElements()
            textView.shiftSelection(afterInserting: added)
            textView.restore(anchor, spans: document.renderedLineSpans)
            textView.contentGrewAtTop()
            onNote?("output: loaded \(lines.count) older lines in "
                + "\((ContinuousClock.now - start) / .milliseconds(1)) ms; \(document.lineCount) rendered")
        }
    }
#endif
