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
            /// A short status shown instead of a count, on green (S&D's "C",
            /// "Q": what can be taken now); `nil` shows the count.
            public let badgeText: String?
            /// What the badge means, for VoiceOver; "N new" when `nil`.
            public let badgeDescription: String?

            public init(
                id: String,
                title: String,
                systemImage: String,
                badge: Int = 0,
                badgeText: String? = nil,
                badgeDescription: String? = nil
            ) {
                self.id = id
                self.title = title
                self.systemImage = systemImage
                self.badge = badge
                self.badgeText = badgeText
                self.badgeDescription = badgeDescription
            }
        }

        private let items: [Item]
        private let open: String?
        private let maxHeight: CGFloat
        private let onTap: (String) -> Void

        public static let buttonSize: CGFloat = 44
        public static let spacing: CGFloat = 8

        /// A rail taller than `maxHeight` scrolls (an iPhone on its side, or
        /// with the keyboard up).
        public init(
            items: [Item],
            open: String?,
            maxHeight: CGFloat = .infinity,
            onTap: @escaping (String) -> Void
        ) {
            self.items = items
            self.open = open
            self.maxHeight = maxHeight
            self.onTap = onTap
        }

        public var body: some View {
            Group {
                if height > maxHeight {
                    ScrollView(.vertical) { column }
                        .scrollIndicators(.hidden)
                        // Badges stick out at the side: only the ends clip.
                        .scrollClipDisabled()
                        .frame(width: Self.buttonSize, height: max(maxHeight, 0))
                        .mask { Rectangle().padding(.horizontal, -16).padding(.top, -4) }
                } else {
                    column
                }
            }
            .environment(\.colorScheme, .dark)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Peeks")
            .accessibilityIdentifier("peek-rail")
        }

        private var column: some View {
            VStack(spacing: Self.spacing) {
                ForEach(items) { item in
                    button(item)
                }
            }
        }

        private var height: CGFloat {
            CGFloat(items.count) * (Self.buttonSize + Self.spacing) - Self.spacing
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
                        if let text = item.badgeText {
                            badge(text, fill: Self.statusGreen)
                        } else if item.badge > 0 {
                            badge(item.badge > 99 ? "99+" : "\(item.badge)", fill: .red)
                        }
                    }
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(item.title)
            .accessibilityValue(accessibilityValue(item))
            .accessibilityHint(isOpen ? "Closes the peek" : "Opens the peek")
            .accessibilityAddTraits(isOpen ? .isSelected : [])
            .accessibilityIdentifier("peek-\(item.id)")
        }

        /// A green dark enough for white text to read on it.
        private static let statusGreen = Color(red: 0.12, green: 0.48, blue: 0.25)

        private func badge(_ text: String, fill: Color) -> some View {
            Text(text)
                .font(.caption2.weight(.semibold).monospacedDigit())
                .foregroundStyle(.white)
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(Capsule().fill(fill))
                .offset(x: 6, y: -4)
                .accessibilityHidden(true)
        }

        private func accessibilityValue(_ item: Item) -> String {
            if item.badgeText != nil { return item.badgeDescription ?? "" }
            return item.badge > 0 ? item.badgeDescription ?? "\(item.badge) new" : ""
        }
    }
#endif
