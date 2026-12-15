#if os(iOS)
    import MudCore
    import SwiftUI

    /// The map's touch controls (I7, D-140): a tap selects, so the selected
    /// room gets a strip with Go; the toolbar is a recenter button and a menu.
    extension MapPanelView {
        /// The selected room's strip: name, area, exits and note, Go, and a
        /// menu of the other actions.
        func selectionBar(_ room: PlacedRoom) -> some View {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(room.name).font(.caption.weight(.semibold)).lineLimit(1)
                    if let area = room.areaName { label("Area", area) }
                    if !room.exits.isEmpty { label("Exits", room.exits.joined(separator: ", ")) }
                    if let note = room.note, !note.isEmpty { label("Note", note) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                if room.uid != model.layout.current {
                    Button("Go") { model.go(to: room.uid) }
                        .buttonStyle(.borderedProminent)
                        .accessibilityHint("Walks to \(room.name)")
                }
                Menu {
                    Button("Walk here (no portals)") { model.walk(to: room.uid) }
                    Button("Where") { model.showWhere(room.uid) }
                    Button((room.note?.isEmpty == false) ? "Edit Note…" : "Add Note…") {
                        beginEditingNote(room)
                    }
                    if room.note?.isEmpty == false {
                        Button("Clear Note") { model.setNote("", for: room.uid) }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("More for \(room.name)")
            }
            .padding(.leading, 10)
            .padding(.vertical, 4)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
            .padding(8)
            .padding(.trailing, 52)
        }

        /// Recenter, and the map toggles in a menu; pinch zooms.
        var touchToolbar: some View {
            VStack(spacing: 0) {
                Button { recenter() } label: {
                    Image(systemName: "scope").frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Recenter")
                Divider().frame(width: 44)
                Menu {
                    Toggle("Neighbouring Areas", isOn: Binding(
                        get: { model.showOtherAreas }, set: { _ in model.toggleShowOtherAreas() }
                    ))
                    Toggle("Exits to Other Areas", isOn: Binding(
                        get: { model.showAreaExits }, set: { _ in model.toggleShowAreaExits() }
                    ))
                    Toggle("Area Textures", isOn: Binding(
                        get: { model.useTextures }, set: { _ in model.toggleUseTextures() }
                    ))
                    Button("Reset Zoom") { setZoom(1) }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Map options")
            }
            .buttonStyle(.plain)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
            .padding(8)
        }
    }
#endif
