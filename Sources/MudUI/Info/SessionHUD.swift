#if os(iOS)
    import MudCore
    import SwiftUI

    /// The session screen's HUD (I5, #99; D-138, D-139), just above the
    /// input, as on the Mac. At a regular width it's the Mac's six-bar row;
    /// at a compact width a thin strip of the same bars without text. At a
    /// regular width it's one element to VoiceOver, with the numbers as its
    /// value. The phone's strip, a few points tall, is hidden from VoiceOver:
    /// too thin to find by touch (the audit fails it), and its numbers are in
    /// the Character peek.
    public struct SessionHUD: View {
        private let state: StatusBarView.ConnectionState
        private let gmcp: GMCPStateModel
        @Environment(\.horizontalSizeClass) private var sizeClass

        public init(state: StatusBarView.ConnectionState, gmcp: GMCPStateModel) {
            self.state = state
            self.gmcp = gmcp
        }

        public var body: some View {
            if sizeClass == .regular {
                GaugeBarView(state: state, gmcp: gmcp)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Vitals")
                    .accessibilityValue(HUDNumbers(gmcp.state).spoken)
            } else {
                GaugeBarView(state: state, gmcp: gmcp, compact: true)
                    .accessibilityHidden(true)
            }
        }
    }

    /// The HUD's numbers as labelled rows, for VoiceOver.
    struct HUDNumbers {
        struct Row {
            let label: String
            let value: String
        }

        let rows: [Row]

        init(_ state: GMCPState) {
            var rows: [Row] = []
            if let vitals = state.vitals, let max = state.maxStats {
                rows.append(Row(label: "Health", value: "\(vitals.hp)/\(max.maxhp)"))
                rows.append(Row(label: "Mana", value: "\(vitals.mana)/\(max.maxmana)"))
                rows.append(Row(label: "Moves", value: "\(vitals.moves)/\(max.maxmoves)"))
            }
            if let tnl = state.status?.tnl {
                rows.append(Row(label: "To level", value: "\(tnl)"))
            }
            if let target = state.status?.combatTarget {
                rows.append(Row(label: target.name, value: "\(target.percent)%"))
            }
            if let align = state.status?.align {
                rows.append(Row(label: "Alignment", value: "\(align)"))
            }
            if rows.isEmpty {
                rows.append(Row(label: "Vitals", value: "not yet received"))
            }
            self.rows = rows
        }

        /// One line for VoiceOver.
        var spoken: String {
            rows.map { "\($0.label) \($0.value)" }.joined(separator: ", ")
        }
    }
#endif
