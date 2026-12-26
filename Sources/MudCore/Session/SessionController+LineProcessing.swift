import Foundation

/// Inbound line processing through scripts/native plugins and then display.
/// Split from `SessionController+Scripting.swift` so instrumentation can stay
/// readable without pushing that file over the strict file-length budget.
extension SessionController {
    /// Run a received line through the script engine (if any), then append
    /// it unless a trigger gagged it. Trigger sends/echoes are applied
    /// afterwards so echoes land just below the line that produced them.
    @discardableResult
    func appendLineThroughScripts(_ line: Line) async -> LineProcessingSummary {
        // D-144: one flag check per line unless the app asked (iOS).
        if globalQuestTrackingEnabled, measuredGlobalQuestLine(line) {
            logTranscript(.gag, "[gqlist] \(line.text)")
            return LineProcessingSummary(gagged: 1)
        }
        let walked = await measureSessionPhase(
            "session.lines.walk-marker",
            events: 1,
            thresholdMS: 50
        ) {
            await handleWalkMarker(line)
        }
        if walked { return LineProcessingSummary(gagged: 1) }
        let capturedHelp = PerformanceProbe.shared.measure(
            "session.lines.help-capture",
            events: 1,
            thresholdMS: 50
        ) {
            helpCaptureEnabled && captureHelpLine(line)
        }
        if capturedHelp { return LineProcessingSummary(gagged: 1) }
        let capturedMarket = PerformanceProbe.shared.measure(
            "session.lines.market-capture",
            events: 1,
            thresholdMS: 50
        ) {
            marketCaptureEnabled && captureMarketLine(line)
        }
        if capturedMarket { return LineProcessingSummary(gagged: 1) }
        // CAPTURE-PANELS STOPGAP (#110): no Help window to strip the help tag.
        let line = withheldPanelsDisplayLine(line)
        let omitBlank = Self.omitsFromOutput(line, omitBlankLines: omitBlankLines)
        guard let scriptEngine else {
            return await appendLineWithoutGenericScripts(line, omitBlank: omitBlank)
        }
        return await appendLineWithGenericScripts(
            line,
            scriptEngine: scriptEngine,
            omitBlank: omitBlank
        )
    }

    private func appendLineWithoutGenericScripts(
        _ line: Line,
        omitBlank: Bool
    ) async -> LineProcessingSummary {
        let sndGag = await measuredSearchAndDestroyGag(line)
        if !sndGag, !omitBlank {
            await measureSessionPhase(
                "session.lines.display",
                events: 1,
                thresholdMS: 50
            ) {
                await scrollbackStore.append(line)
            }
            return LineProcessingSummary(displayed: 1)
        }
        return LineProcessingSummary(gagged: 1)
    }

    private func appendLineWithGenericScripts(
        _ line: Line,
        scriptEngine: ScriptEngine,
        omitBlank: Bool
    ) async -> LineProcessingSummary {
        let disposition = await measureSessionPhase(
            "session.lines.script-engine",
            events: 1,
            thresholdMS: 50
        ) {
            await scriptEngine.process(line)
        }
        let sndGag = await measuredSearchAndDestroyGag(line)
        // #87: one boolean per line; the async check only while a window is open.
        let feedGag = feedSetup.isListening ? await feedSetupGag(line) : false
        // One nil check per line; the reader runs only while an answer is due.
        let exitsGag = pendingExitsInquiry == nil ? false : readExitsAnswer(line)
        let mapTypeGag = arrivalState.mapTypeReplyUntil == nil ? false : readsMapTypeReply(line)
        let (outLine, richExitsGag) = measuredRichExitsLine(
            disposition.replacement ?? line,
            source: line
        )
        let tagResult = measuredTagCleanLine(outLine)
        let shouldDisplay = !disposition.gag
            && !sndGag
            && !feedGag
            && !exitsGag
            && !mapTypeGag
            && !omitBlank
            && !richExitsGag
            && !tagResult.gag
        if shouldDisplay {
            // Prose semantic effects (#82) apply only here: the line survived
            // every gag, so it is what the player actually saw. A gagged line
            // drops them below, which is why they are held separately from
            // `disposition.effects`. Tag-sourced (structural) effects apply on
            // both paths (D-128).
            return await finishDisplayedLine(
                tagResult.line,
                effects: disposition.effects + disposition.semanticEffects + disposition.structuralEffects
            )
        }
        return await finishGaggedLine(
            line,
            disposition: disposition,
            reasons: LineGagReasons(
                script: disposition.gag,
                snd: sndGag,
                richExits: richExitsGag,
                blank: omitBlank,
                tag: tagResult.gag,
                feedSetup: feedGag,
                exits: exitsGag,
                mapType: mapTypeGag
            )
        )
    }

    private func measuredGlobalQuestLine(_ line: Line) -> Bool {
        PerformanceProbe.shared.measure(
            "session.lines.global-quests",
            events: 1,
            thresholdMS: 50
        ) {
            observeGlobalQuestLine(line)
        }
    }

    private func measuredSearchAndDestroyGag(_ line: Line) async -> Bool {
        await measureSessionPhase(
            "session.lines.snd",
            events: 1,
            thresholdMS: 50
        ) {
            await applySearchAndDestroyLine(line)
        }
    }

    private func measuredRichExitsLine(_ line: Line, source: Line) -> (Line, Bool) {
        PerformanceProbe.shared.measure(
            "session.lines.rich-exits",
            events: 1,
            thresholdMS: 50
        ) {
            applyRichExits(line, source: source)
        }
    }

    private func measuredTagCleanLine(_ line: Line) -> (line: Line, gag: Bool) {
        let shouldCleanTag = PerformanceProbe.shared.measure(
            "session.lines.tag-check",
            events: 1,
            thresholdMS: 50
        ) {
            gagTagLines && Self.isAardwolfTagLine(line.text)
        }
        guard shouldCleanTag else { return (line, false) }
        guard let stripped = AardwolfTags.displayLine(for: line) else {
            return (line, true)
        }
        return (stripped, false)
    }

    private func finishDisplayedLine(
        _ line: Line,
        effects: [ScriptEffect]
    ) async -> LineProcessingSummary {
        // Burst measurement, main output only (`.full` diagnostics only). Placed
        // at the displayed seam so a burst is exactly what the player saw.
        PerformanceProbe.shared.noteDisplayedLine()
        await measureSessionPhase("session.lines.display", events: 1, thresholdMS: 50) {
            await recordDisplayed(line, kind: .mud)
        }
        let screendrawEffects = await measureSessionPhase(
            "session.lines.screendraw",
            events: 1,
            thresholdMS: 50
        ) {
            await scriptEngine?.fireOnPluginScreendraw(type: 0, log: true, line: line.text) ?? []
        }
        PerformanceProbe.shared.measure("session.lines.notify", events: 1, thresholdMS: 50) {
            notifyForOutput(line.text)
        }
        PerformanceProbe.shared.measure("session.lines.speech", events: 1, thresholdMS: 50) {
            speakForOutput(line.text)
        }
        await applyMeasuredEffects(screendrawEffects + effects)
        return LineProcessingSummary(displayed: 1, effects: screendrawEffects.count + effects.count)
    }

    private func finishGaggedLine(
        _ line: Line,
        disposition: ScriptEngine.LineDisposition,
        reasons: LineGagReasons
    ) async -> LineProcessingSummary {
        logTranscript(.gag, "[\(reasons.label)] \(line.text)")
        // Prose semantic effects are dropped with the line; tag-sourced ones
        // still apply, since a hidden tag line still happened (D-128).
        let effects = disposition.effects + disposition.structuralEffects
        await applyMeasuredEffects(effects)
        return LineProcessingSummary(gagged: 1, effects: effects.count)
    }

    private func applyMeasuredEffects(_ effects: [ScriptEffect]) async {
        await measureSessionPhase(
            "session.lines.effects",
            events: effects.count,
            thresholdMS: 50
        ) {
            await applyScriptEffects(effects)
        }
        await measureSessionPhase(
            "session.lines.timer-rearm",
            events: 1,
            thresholdMS: 50
        ) {
            await rearmTimerLoopIfScriptScheduled()
        }
    }
}

private struct LineGagReasons {
    let script: Bool
    let snd: Bool
    let richExits: Bool
    let blank: Bool
    let tag: Bool
    let feedSetup: Bool
    let exits: Bool
    let mapType: Bool

    var label: String {
        [
            script ? "script" : nil,
            snd ? "snd" : nil,
            richExits ? "richexits" : nil,
            blank ? "blank" : nil,
            tag ? "tag" : nil,
            feedSetup ? "feedsetup" : nil,
            exits ? "exits" : nil,
            mapType ? "maptype" : nil
        ].compactMap(\.self).joined(separator: "+")
    }
}
