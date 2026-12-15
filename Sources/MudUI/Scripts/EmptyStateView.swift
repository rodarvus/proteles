#if os(iOS)
    import SwiftUI

    /// An empty or nothing-selected placeholder for the iOS Scripts and
    /// Plugins sheets (I8, D-142): the shape of `ContentUnavailableView`,
    /// built from Dynamic Type text styles. The system view doesn't scale
    /// fully at the largest sizes, which the accessibility audit flags. It
    /// scrolls when the text outgrows the space and stays centred when it
    /// fits.
    struct EmptyStateView<Actions: View>: View {
        let title: String
        let systemImage: String
        let description: String
        @ViewBuilder var actions: Actions

        var body: some View {
            GeometryReader { proxy in
                ScrollView {
                    VStack(spacing: 12) {
                        Image(systemName: systemImage)
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        Text(title)
                            .font(.title2.bold())
                        // Primary: the secondary grey just missed the
                        // audit's contrast bar on a light sheet.
                        Text(description)
                            .font(.body)
                        actions
                    }
                    .multilineTextAlignment(.center)
                    .padding()
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            // Opaque: in an iPad sheet's list column the material lets the
            // dark game screen show through and lowers the contrast.
            .background(Color(uiColor: .systemBackground))
        }
    }

    extension EmptyStateView {
        /// The action button's tint: the system blue darkened a little, so
        /// its white label clears the audit's contrast bar (on the plain
        /// system blue it only nearly passed).
        static var actionTint: Color {
            Color.blue.mix(with: .black, by: 0.2)
        }
    }

    extension EmptyStateView where Actions == EmptyView {
        init(title: String, systemImage: String, description: String) {
            self.init(title: title, systemImage: systemImage, description: description) { EmptyView() }
        }
    }
#endif
