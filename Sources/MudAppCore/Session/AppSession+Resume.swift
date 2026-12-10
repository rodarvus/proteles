import Foundation
import MudCore

/// Session-resume launch helpers (#42), split out of ``AppSession``.
extension AppSession {
    /// Consume the last-connected resume breadcrumb and, when it's fresh (the
    /// process restarted mid-session — Sparkle update, crash, or quick relaunch),
    /// seed the recent scrollback into `store` **before** persistence attaches so
    /// the restored history isn't written to the DB a second time. Returns the
    /// breadcrumb store (kept, to refresh on connect / clear on disconnect) and
    /// the fresh token (nil for a normal cold start). `take()` is one-shot so a
    /// resume can't re-fire on a later launch.
    static func resumeOnLaunch(
        persistence: ScrollbackPersistence?,
        store: ScrollbackStore,
        chatPersistence: ChatPersistence? = nil,
        chatStore: ChatStore? = nil,
        policy: ResumePolicy = .afterRestart
    ) -> (store: ResumeTokenStore?, token: ResumeToken?) {
        let resumeStore = (try? ResumeTokenStore.defaultURL()).map(ResumeTokenStore.init(url:))
        // Restore the history when resuming, and (iOS) also when the session
        // ended while connected but too long ago to reconnect by itself.
        let (token, resuming) = policy.decide(taken: resumeStore?.take(), now: Date())

        if let persistence {
            Task {
                // Seed the restored tail BEFORE attaching persistence so it isn't
                // written to the sidecar again (it's already there).
                //
                // Seed as ONE batch, not a per-line loop: the render view
                // attaches on its own Task and snapshots the store, so a
                // per-line `append` raced it — if the view attached mid-seed,
                // the remaining lines trickled in through the live event
                // stream, rendering one-by-one interleaved with the freshly
                // connecting session's output (regression 2026-06-13: removing
                // the slow SQLite open sped launch up enough to lose the race).
                // `appendBatch` appends in a single actor hop, so the backlog
                // renders in one snapshot/flush however the race lands.
                let tail = resuming ? await persistence.loadTail(limit: 400) : []
                if !tail.isEmpty {
                    // Trailing blank line = the divider before the fresh session.
                    await store.appendBatch(tail + [Line(id: LineID(0), text: "")])
                }
                await persistence.attach(to: store)
            }
        }

        // Channels recovery (#57): a cold session starts empty. Only an
        // interrupted-session resume (fresh breadcrumb: crash, quick Cmd+Q,
        // or update relaunch) receives the persisted tail. Unlike scrollback,
        // Channels has no divider; recovered lines keep their timestamps.
        // Seed as ONE batch so recovery fills the panel in a single pass.
        if let chatPersistence, let chatStore {
            Task {
                let tail = resuming
                    ? await ((try? chatPersistence.loadTail(limit: 500)) ?? [])
                    : []
                let rows = tail.compactMap { row -> ChatLine? in
                    (try? row.toLine()).map {
                        ChatLine(
                            id: 0,
                            timestamp: row.timestamp,
                            source: CommunicationSource(
                                persistenceKind: row.sourceKind, name: row.sourceName
                            ),
                            player: row.player,
                            line: $0,
                            showsTimestamp: row.showsTimestamp
                        )
                    }
                }
                if !rows.isEmpty {
                    await chatStore.restoreBatch(rows)
                }
                await chatPersistence.attach(to: chatStore)
            }
        }
        return (resumeStore, token)
    }

    /// Drop the resume breadcrumb when the user **intentionally** ends the
    /// session — a `quit` command or an explicit disconnect — but not on a drop
    /// or an app / Sparkle-update shutdown (those leave the session's clean-end
    /// flags false), so update-resume keeps working (#42). Static so `init` can
    /// call it without the escaping `Task` capturing `self`.
    static func wireResumeClear(
        session: SessionController,
        store: ResumeTokenStore?,
        chatPersistence: ChatPersistence?
    ) {
        Task {
            await session.setCleanSessionEndHandler { [weak session] in
                if let result = await chatPersistence?.flushNow() {
                    await session?.recordNote("[chat-persistence] clean-end \(result.summary)")
                }
                store?.clear()
            }
        }
    }
}
