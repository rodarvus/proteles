import MudCore
import SwiftUI

/// The graphical GMCP map (docked Map panel): renders the ``MapLayout``
/// published by the live ``Mapper`` as a vector map — fan-out BFS grid, room
/// tiles coloured by type, up/down chevrons, one-way arrows. Pan (drag),
/// zoom (pinch / toolbar), hover for a tooltip, click a room to speedwalk, or
/// right-click for the full action menu.
///
/// On iOS (I7, D-140) a tap selects a room rather than walking (a mis-tap
/// mustn't start a walk): the info strip shows it, with Go and a menu of the
/// other actions; a long press opens the action menu for the room under the
/// finger; the toolbar is a recenter button and a menu of the map toggles.
public struct MapPanelView: View {
    @Bindable var model: MapPanelModel
    /// Theme palette for the continent bigmap's ANSI cell colours.
    @AppStorage("themeID") private var themeID = Theme.default.id
    @AppStorage("themeRevision") private var themeRevision = 0

    @State private var zoom = MapZoom()
    @State private var pan: CGSize = .zero
    @State private var panStart: CGSize = .zero
    /// The room under the pointer on the Mac; the selected room on iOS.
    @State private var hovered: PlacedRoom?
    /// iOS: the room under the finger when it went down, for a long press's
    /// menu (the selection doesn't change while panning).
    @State private var pressed: PlacedRoom?
    @State private var editingNote: PlacedRoom?
    @State private var noteText = ""

    public init(model: MapPanelModel) {
        self.model = model
    }

    public var body: some View {
        // Graphical only — the server ASCII map now lives in the floating Text
        // Map window (no in-panel Graphical/Text switch needed any more).
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onAppear { model.start() }
            .alert(
                model.importAlert?.title ?? "",
                isPresented: Binding(
                    get: { model.importAlert != nil },
                    set: { if !$0 { model.importAlert = nil } }
                )
            ) {
                Button("OK") { model.importAlert = nil }
            } message: {
                Text(model.importAlert?.message ?? "")
            }
    }

    /// The active map view: the continent bigmap while overland, the
    /// graphical layout in areas, or the empty state.
    @ViewBuilder
    private var content: some View {
        if let continent = model.layout.continent {
            continentBody(continent)
        } else if model.layout.isEmpty {
            emptyState
        } else {
            mapBody
        }
    }

    /// Overland: render the captured bigmap with the player marked — or a
    /// calm placeholder until the capture arrives (it's requested
    /// automatically on entering the continent).
    @ViewBuilder
    private func continentBody(_ continent: MapLayout.Continent) -> some View {
        if let map = model.bigmaps[continent.zone] {
            ContinentMapView(
                map: map,
                position: continent,
                palette: palette
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(MapPalette.background)
        } else {
            ContentUnavailableView(
                "Travelling Overland",
                systemImage: "globe.americas",
                description: Text("Fetching the continent map… The area map resumes when you enter an area.")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(MapPalette.background)
        }
    }

    private var palette: ColorPalette {
        _ = themeRevision
        return Theme.with(id: themeID).palette
    }

    @ViewBuilder
    private var emptyState: some View {
        #if os(iOS)
            // The map arrives from the Mac (D-140); the import lives in the
            // session's ⋯ menu. Wrapping text, for a phone-width card; on a
            // card too short for it (the phone's square card), it scrolls
            // rather than squeezing its lines.
            GeometryReader { proxy in
                ScrollView {
                    touchEmptyMessage
                        .frame(maxWidth: .infinity, minHeight: proxy.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        #else
            pointerEmptyState
        #endif
    }

    #if os(iOS)
        private var touchEmptyMessage: some View {
            VStack(spacing: 8) {
                Image(systemName: "map").font(.title2).foregroundStyle(.secondary)
                Text("No Map Yet").font(.headline)
                Text("The map fills in as you explore. To bring your Mac's map, "
                    + "choose Export Map for iPhone and iPad there, then Import Map… in the ⋯ menu here.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(16)
        }
    #endif

    private var pointerEmptyState: some View {
        VStack(spacing: 14) {
            ContentUnavailableView(
                "No Map Yet",
                systemImage: "map",
                description: Text("The map fills in as you explore — or import an existing database.")
            )
            Button {
                model.importDatabase()
            } label: {
                Label("Import Map Database…", systemImage: "square.and.arrow.down")
            }
        }
    }

    private var mapBody: some View {
        GeometryReader { geo in
            let layout = model.layout
            let geometry = MapGeometry(size: geo.size, zoom: zoom.scale, pan: pan)
            ZStack {
                mapBackground(layout)
                Canvas { context, _ in
                    for link in layout.links {
                        draw(link, in: context, geometry: geometry)
                    }
                    for room in layout.rooms {
                        draw(room, in: context, geometry: geometry)
                    }
                    for marker in layout.areaExits {
                        draw(marker, in: context, geometry: geometry)
                    }
                }
                // The map drawing is visual; summarise the current location in
                // words for VoiceOver (the header overlay also shows it). #26 Ph.0.
                .accessibilityElement()
                .accessibilityIdentifier("map-canvas")
                .accessibilityLabel("Map")
                .accessibilityValue(mapAccessibilityValue(layout))
                pulse(for: layout, geometry: geometry)
            }
            .contentShape(Rectangle())
            .gesture(panGesture)
            .simultaneousGesture(zoomGesture)
            .simultaneousGesture(tapGesture(layout: layout, geometry: geometry))
            #if os(macOS)
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let point):
                        hovered = room(at: point, layout: layout, geometry: geometry)
                    case .ended:
                        hovered = nil
                    }
                }
            #else
                .simultaneousGesture(
                    DragGesture(minimumDistance: 0).onChanged { value in
                        if value.translation == .zero {
                            pressed = room(at: value.startLocation, layout: layout, geometry: geometry)
                        }
                    }
                )
            #endif
                .contextMenu { contextMenu }
                .overlay(alignment: .top) { header(layout) }
                .overlay(alignment: .bottomLeading) { infoBar }
                .overlay(alignment: .bottomTrailing) { toolbar }
                .onChange(of: layout.current) {
                    // Recenter on the new current room.
                    pan = .zero
                    panStart = .zero
                }
                .alert(
                    "Note for \(editingNote?.name ?? "room")",
                    isPresented: Binding(get: { editingNote != nil }, set: { if !$0 { editingNote = nil } })
                ) {
                    TextField("Room note", text: $noteText)
                    Button("Save") {
                        if let room = editingNote { model.setNote(noteText, for: room.uid) }
                        editingNote = nil
                    }
                    Button("Cancel", role: .cancel) { editingNote = nil }
                } message: {
                    Text("Notes mark a room on the map and are searchable with “mapper notes”.")
                }
        }
    }

    @ViewBuilder
    private func pulse(for layout: MapLayout, geometry: MapGeometry) -> some View {
        if let current = layout.rooms.first(where: { $0.uid == layout.current }) {
            let centre = geometry.screen(current.point)
            PulseRing(diameter: geometry.room * 2.4)
                .position(centre)
                .allowsHitTesting(false)
        }
    }

    // MARK: - Overlays

    /// Spoken summary of where the map is centred, for VoiceOver (#26 Phase 0).
    private func mapAccessibilityValue(_ layout: MapLayout) -> String {
        guard let current = layout.rooms.first(where: { $0.uid == layout.current }) else {
            return "no current room"
        }
        var parts = [current.name]
        if let area = current.areaName { parts.append(area) }
        if current.isPK { parts.append("player-kill room") }
        return parts.joined(separator: ", ")
    }

    @ViewBuilder
    private func header(_ layout: MapLayout) -> some View {
        if let current = layout.rooms.first(where: { $0.uid == layout.current }) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 3)
                    .fill(MapPalette.areaTint(current.areaColor))
                    .frame(width: 10, height: 10)
                VStack(alignment: .leading, spacing: 1) {
                    Text(current.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                    if let area = current.areaName {
                        Text(area).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                if current.isPK { PKBadge(blink: layout.pkBlink) }
                Text(current.uid).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 5))
            }
            .padding(8)
            .background(.ultraThinMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            // A soft red ring when standing in a PK room — contained to the
            // map panel, not an app-wide alarm.
            .overlay {
                if current.isPK {
                    RoundedRectangle(cornerRadius: 8).strokeBorder(MapPalette.pk.opacity(0.8), lineWidth: 1.5)
                }
            }
            .padding(8)
        }
    }

    /// Hover info shown in a fixed strip pinned to the bottom edge, so it
    /// never covers the room under the cursor (the v1 floating tooltip did).
    @ViewBuilder
    private var infoBar: some View {
        #if os(iOS)
            if let room = hovered { selectionBar(room) }
        #else
            hoverBar
        #endif
    }

    @ViewBuilder
    private var hoverBar: some View {
        if let room = hovered {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(room.name).font(.caption.weight(.semibold)).lineLimit(1)
                    Text(room.uid).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                }
                if let area = room.areaName { label("Area", area) }
                if !room.exits.isEmpty { label("Exits", room.exits.joined(separator: ", ")) }
                if let terrain = room.terrain, !terrain.isEmpty { label("Terrain", terrain) }
                if let note = room.note, !note.isEmpty { label("Note", note) }
            }
            .padding(8)
            .frame(maxWidth: 230, alignment: .leading)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
            .shadow(radius: 6)
            .padding(8)
            .allowsHitTesting(false)
        }
    }

    func label(_ key: String, _ value: String) -> some View {
        (Text("\(key): ").foregroundStyle(.secondary) + Text(value))
            .font(.caption2).lineLimit(2)
    }

    /// The room a context menu is for: under the pointer on the Mac, under
    /// the finger that long-pressed on iOS.
    private var menuRoom: PlacedRoom? {
        #if os(iOS)
            pressed ?? hovered
        #else
            hovered
        #endif
    }

    @ViewBuilder
    private var contextMenu: some View {
        if let room = menuRoom {
            Text(room.name)
            Button("Walk here") { model.walk(to: room.uid) }
            Button("Go here (portals)") { model.go(to: room.uid) }
            Button("Where") { model.showWhere(room.uid) }
            Divider()
            Button((room.note?.isEmpty == false) ? "Edit Note…" : "Add Note…") { beginEditingNote(room) }
            if room.note?.isEmpty == false {
                Button("Clear Note") { model.setNote("", for: room.uid) }
            }
            Divider()
            Button("Recenter") { recenter() }
        } else {
            Button("Recenter") { recenter() }
            Button("Reset zoom") { setZoom(1) }
        }
    }

    func beginEditingNote(_ room: PlacedRoom) {
        editingNote = room
        noteText = room.note ?? ""
    }

    /// The map's backdrop: the current area's texture tiled edge-to-edge
    /// (when textures are on and the user has the file in
    /// `~/Documents/Proteles/MapImages/`), else the plain palette colour.
    @ViewBuilder
    private func mapBackground(_ layout: MapLayout) -> some View {
        if let name = layout.areaTexture, let image = MapTextureCache.shared.image(named: name) {
            Image(decorative: image, scale: 1)
                .resizable(resizingMode: .tile)
        } else {
            MapPalette.background
        }
    }

    @ViewBuilder
    private var toolbar: some View {
        #if os(iOS)
            touchToolbar
        #else
            pointerToolbar
        #endif
    }

    private var pointerToolbar: some View {
        VStack(spacing: 1) {
            toolbarButton("plus") { setZoom(zoom.scale * 1.25) }
            Divider().frame(width: 28)
            toolbarButton("minus") { setZoom(zoom.scale / 1.25) }
            Divider().frame(width: 28)
            toolbarButton("scope") { recenter() }
            Divider().frame(width: 28)
            toolbarButton(
                model.showOtherAreas ? "square.on.square" : "square",
                tint: model.showOtherAreas ? .accentColor : nil,
                help: "Show neighbouring areas"
            ) { model.toggleShowOtherAreas() }
            Divider().frame(width: 28)
            toolbarButton(
                "arrow.up.left.and.arrow.down.right",
                tint: model.showAreaExits ? .accentColor : nil,
                help: "Mark exits to other areas"
            ) { model.toggleShowAreaExits() }
            Divider().frame(width: 28)
            toolbarButton(
                "photo",
                tint: model.useTextures ? .accentColor : nil,
                help: "Tile the area's background texture (from ~/Documents/Proteles/MapImages)"
            ) { model.toggleUseTextures() }
            Divider().frame(width: 28)
            toolbarButton("square.and.arrow.down", help: "Import a map database…") {
                model.importDatabase()
            }
        }
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))
        .padding(10)
    }

    private func toolbarButton(
        _ symbol: String,
        tint: Color? = nil,
        help: String? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
                .foregroundStyle(tint ?? .primary)
        }
        .buttonStyle(.plain)
        .help(help ?? "")
    }

    // MARK: - Interaction helpers

    private var panGesture: some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { pan = CGSize(
                width: panStart.width + $0.translation.width,
                height: panStart.height + $0.translation.height
            ) }
            .onEnded { _ in panStart = pan }
    }

    private var zoomGesture: some Gesture {
        MagnifyGesture()
            .onChanged { zoom.pinch($0.magnification) }
            .onEnded { _ in zoom.endPinch() }
    }

    private func tapGesture(layout: MapLayout, geometry: MapGeometry) -> some Gesture {
        SpatialTapGesture()
            .onEnded { value in
                #if os(iOS)
                    // Select, don't walk: Go is on the selection bar.
                    hovered = room(at: value.location, layout: layout, geometry: geometry)
                #else
                    guard let room = room(at: value.location, layout: layout, geometry: geometry),
                          room.uid != layout.current else { return }
                    model.go(to: room.uid)
                #endif
            }
    }

    private func room(at point: CGPoint, layout: MapLayout, geometry: MapGeometry) -> PlacedRoom? {
        let half = geometry.room / 2 + 2
        return layout.rooms.first { room in
            let centre = geometry.screen(room.point)
            return abs(point.x - centre.x) <= half && abs(point.y - centre.y) <= half
        }
    }

    func setZoom(_ value: CGFloat) {
        zoom.set(value)
    }

    func recenter() {
        pan = .zero
        panStart = .zero
    }
}

/// Grid → screen mapping shared by drawing and hit-testing. The current room
/// (grid origin) sits at the viewport centre plus the pan offset.
struct MapGeometry {
    let size: CGSize
    let zoom: CGFloat
    let pan: CGSize

    // Tight packing matching the Aardwolf mapper's density (it uses 12/8).
    private static let baseRoom: CGFloat = 17
    private static let baseGap: CGFloat = 8

    var room: CGFloat {
        Self.baseRoom * zoom
    }

    var pitch: CGFloat {
        (Self.baseRoom + Self.baseGap) * zoom
    }

    func screen(_ point: GridPoint) -> CGPoint {
        CGPoint(
            x: size.width / 2 + pan.width + CGFloat(point.x) * pitch,
            y: size.height / 2 + pan.height + CGFloat(point.y) * pitch
        )
    }
}

/// A soft glow marking the current room (Mudlet-inspired, restrained). Static by
/// design: a `repeatForever` pulse here kept the whole map redrawing at 60fps
/// while the Map panel was open — a constant, traffic-independent CPU/GPU drain.
private struct PulseRing: View {
    let diameter: CGFloat

    var body: some View {
        Circle()
            .fill(
                RadialGradient(
                    colors: [MapPalette.current.opacity(0.55), MapPalette.current.opacity(0)],
                    center: .center,
                    startRadius: 0,
                    endRadius: diameter / 2
                )
            )
            .frame(width: diameter, height: diameter)
            .opacity(0.6)
    }
}

/// A gently pulsing "⚔ PK" pill shown in the header when the current room is
/// a player-kill room — the Aardwolf mapper's title-blink warning, reimagined
/// as a contained badge (no app-wide alarm).
private struct PKBadge: View {
    /// When false the badge is shown static (the indicator stays; only the
    /// animation is suppressed — Aardwolf's `BLINK_PK_TITLE` off).
    let blink: Bool
    @State private var on = false

    var body: some View {
        Text("⚔ PK")
            .font(.caption2.weight(.bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(MapPalette.pk, in: Capsule())
            .opacity(blink && !on ? 0.45 : 1.0)
            .animation(
                blink ? .easeInOut(duration: 0.8).repeatForever(autoreverses: true) : .default,
                value: on
            )
            .onAppear { on = true }
            .help("You are in a player-kill room.")
    }
}
