import MudCore
import SwiftUI

/// The "Scripts" window: a tabbed master-detail editor for a world's
/// triggers, aliases, timers, and macros (ARCHITECTURE.md §8.6).
///
/// Each tab is a list + detail editor in the same shape as the Worlds
/// manager. Edits bind live through ``ScriptsModel`` so they persist and
/// take effect in the running session immediately. List rows carry an
/// enable toggle + a Duplicate/Delete context menu, mirrored by the toolbar.
///
/// Polish pass (#35): every list is filterable (the toolbar search field),
/// Add/Duplicate ride ⌘N/⌘D and the Delete key deletes (keyboard-first,
/// DESIGN.md §3.2), deletes confirm (§3.7), empty lists explain themselves
/// (§3.5), and grouped items get per-group bulk enable/disable.
///
/// The five tab builders live in `ScriptsView+Tabs.swift`; this file holds
/// the window shell + the shared delete-confirmation plumbing. The stored
/// properties are `internal` (not `private`) so that extension file can
/// reach them — stored state can't move into an extension.
public struct ScriptsView: View {
    /// Which tab is frontmost — drives the ⌘N/⌘D routing (the shortcut
    /// belongs to the visible tab's toolbar only, so the chord is unambiguous).
    enum Tab: Hashable {
        case triggers, aliases, timers, macros, keypad, buttons, variables
    }

    @Bindable var model: ScriptsModel
    @State var selectedTab: Tab = .triggers
    @State var triggerQuery = ""
    @State var aliasQuery = ""
    @State var timerQuery = ""
    @State var macroQuery = ""
    @State var buttonQuery = ""
    @State var variableQuery = ""
    /// The variable add/edit sheet request (nil when closed; `original == nil`
    /// is Add). A sheet — not inline-table editing — so Tab moves Name→Value and
    /// Return commits with the name field auto-focused (DESIGN.md §3.2).
    @State var variableEditor: VariableEditorRequest?
    @State var deleteRequest: ScriptsDeleteRequest?
    /// The button group being renamed (D-106) — renaming is an explicit
    /// context-menu act, not an always-editable header field.
    @State var renamingGroupID: UUID?
    @FocusState var groupRenameFocus: UUID?
    /// Which tab's filter field holds keyboard focus — driven by ⌥⌘F (§3.2;
    /// the reason the deployment floor moved to macOS 15 / `searchFocused`).
    /// ⌘F proper is Find-in-scrollback on the main window (D-104).
    @FocusState var filterFocus: Tab?
    /// Closes the sheet the iOS app shows this in (I8, D-142).
    @Environment(\.dismiss) var dismiss

    public init(model: ScriptsModel) {
        self.model = model
    }

    public var body: some View {
        TabView(selection: $selectedTab) {
            triggersTab
                .tabItem { Label("Triggers", systemImage: "bolt.fill") }
                .tag(Tab.triggers)
            aliasesTab
                .tabItem { Label("Aliases", systemImage: "text.cursor") }
                .tag(Tab.aliases)
            timersTab
                .tabItem { Label("Timers", systemImage: "timer") }
                .tag(Tab.timers)
            // iOS edits four kinds: buttons take the place of macros, each
            // with an optional key (D-143); the movement pad replaces the
            // keypad, and variables get no screen (D-142).
            #if os(macOS)
                macrosTab
                    .tabItem { Label("Macros", systemImage: "keyboard") }
                    .tag(Tab.macros)
                macTabs
            #else
                buttonsTab
                    .tabItem { Label("Buttons", systemImage: "rectangle.grid.2x2") }
                    .tag(Tab.buttons)
            #endif
        }
        #if os(macOS)
        .frame(minWidth: 620, minHeight: 420)
        #endif
        .navigationTitle("Scripts")
        // Backs Edit ▸ Filter Scripts (⌥⌘F): focus this window's frontmost
        // filter field. Republished on every state change, so the captured
        // tab stays current; a no-op on the unfilterable tabs.
        .focusedSceneValue(\.scriptsFilterAction) { [selectedTab] in
            guard filterableTabs.contains(selectedTab) else { return }
            filterFocus = selectedTab
        }
        // The command-bar panel's empty state deep-links here (D-106).
        .onChange(of: model.buttonsTabRequests) { _, _ in
            selectedTab = .buttons
        }
        .confirmationDialog(
            deleteRequest?.title ?? "",
            isPresented: confirmingDelete,
            titleVisibility: .visible,
            presenting: deleteRequest
        ) { request in
            Button(request.confirmLabel, role: .destructive) {
                Task { await perform(request) }
            }
        } message: { request in
            Text(request.message)
        }
    }

    #if os(macOS)
        /// The tabs only the Mac edits.
        @ViewBuilder private var macTabs: some View {
            keypadTab
                .tabItem { Label("Keypad", systemImage: "square.grid.3x3") }
                .tag(Tab.keypad)
            buttonsTab
                .tabItem { Label("Buttons", systemImage: "rectangle.grid.2x2") }
                .tag(Tab.buttons)
            variablesTab
                .tabItem { Label("Variables", systemImage: "curlybraces") }
                .tag(Tab.variables)
        }
    #endif

    // The list column's ideal width: wider on iOS, where the sheet's
    // toolbar (Shared, Add, Duplicate, Delete) rides on that column.
    #if os(macOS)
        static let listWidth: CGFloat = 240
    #else
        static let listWidth: CGFloat = 360
    #endif

    // The button editor ends with a "Delete Button" row on iOS, where iOS
    // puts an item's delete; the Mac deletes from the list and toolbar.
    #if os(macOS)
        static let editorDeletes = false
    #else
        static let editorDeletes = true
    #endif

    // Where the filter field sits: the Mac's sidebar; on iOS, always shown
    // under the bar (left to collapse, it squashed above an empty list).
    #if os(macOS)
        static let filterPlacement = SearchFieldPlacement.sidebar
    #else
        static let filterPlacement = SearchFieldPlacement.navigationBarDrawer(displayMode: .always)
    #endif

    #if os(iOS)
        /// The sheet's close button: iOS 26's ✕, which keeps its contrast on
        /// the glass toolbar, where a text Done failed the audit.
        @ToolbarContentBuilder var doneItem: some ToolbarContent {
            ToolbarItem(placement: .cancellationAction) {
                Button(role: .close) { dismiss() }
                    .accessibilityIdentifier("sheet-close")
            }
        }
    #endif

    /// The tabs that have a filter field (only Keypad doesn't — 17 keys
    /// need no search).
    private var filterableTabs: Set<Tab> {
        [.triggers, .aliases, .timers, .macros, .buttons, .variables]
    }

    // MARK: - Delete confirmation

    private var confirmingDelete: Binding<Bool> {
        Binding(
            get: { deleteRequest != nil },
            set: { if !$0 { deleteRequest = nil } }
        )
    }

    private func perform(_ request: ScriptsDeleteRequest) async {
        switch request.action {
        case .deleteTrigger(let id):
            model.selectedTriggerID = id
            await model.removeSelectedTrigger()
        case .deleteAlias(let id):
            model.selectedAliasID = id
            await model.removeSelectedAlias()
        case .deleteTimer(let id):
            model.selectedTimerID = id
            await model.removeSelectedTimer()
        case .deleteMacro(let id):
            model.selectedMacroID = id
            await model.removeSelectedMacro()
        case .deleteButton(let id):
            await model.deleteButton(id)
        case .deleteButtonGroup(let id):
            await model.deleteButtonGroup(id)
        case .deleteVariable(let id):
            model.selectedVariableID = id
            await model.deleteSelectedVariable()
        case .restoreDefaultKeypad:
            await model.restoreDefaultKeypad()
        }
    }
}
