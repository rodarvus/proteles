#if os(iOS)
    import SwiftUI

    /// The peek rail (I5, #99; D-139): a column of translucent round buttons,
    /// one per peek. Each shows its status at a glance (a count badge), and a
    /// tap opens its peek, or closes it when it's the one open.
    public struct PeekRail: View {
        public struct Item: Identifiable, Sendable {
            public let id: String
            public let title: String
            public let systemImage: String
            /// A count shown as a badge; 0 shows none.
            public let badge: Int

            public init(id: String, title: String, systemImage: String, badge: Int = 0) {
                self.id = id
                self.title = title
                self.systemImage = systemImage
                self.badge = badge
            }
        }

        private let items: [Item]
        private let open: String?
        private let onTap: (String) -> Void

        public static let buttonSize: CGFloat = 44
        public static let spacing: CGFloat = 8

        public init(items: [Item], open: String?, onTap: @escaping (String) -> Void) {
            self.items = items
            self.open = open
            self.onTap = onTap
        }

        public var body: some View {
            VStack(spacing: Self.spacing) {
                ForEach(items) { item in
                    button(item)
                }
            }
            .environment(\.colorScheme, .dark)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Peeks")
            .accessibilityIdentifier("peek-rail")
        }

        private func button(_ item: Item) -> some View {
            let isOpen = open == item.id
            return Button {
                onTap(item.id)
            } label: {
                Image(systemName: item.systemImage)
                    .font(.title3)
                    .foregroundStyle(.white)
                    .frame(width: Self.buttonSize, height: Self.buttonSize)
                    .background(
                        Circle()
                            .fill(isOpen ? Color.accentColor.opacity(0.75) : Color(white: 0.22).opacity(0.85))
                    )
                    .overlay(alignment: .topTrailing) {
                        if item.badge > 0 {
                            Text(item.badge > 99 ? "99+" : "\(item.badge)")
                                .font(.caption2.weight(.semibold).monospacedDigit())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Color.red))
                                .offset(x: 6, y: -4)
                                .accessibilityHidden(true)
                        }
                    }
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(item.title)
            .accessibilityValue(item.badge > 0 ? "\(item.badge) new" : "")
            .accessibilityHint(isOpen ? "Closes the peek" : "Opens the peek")
            .accessibilityAddTraits(isOpen ? .isSelected : [])
            .accessibilityIdentifier("peek-\(item.id)")
        }
    }
#endif
