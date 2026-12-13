import SwiftUI

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// After an update, Home opens the What's new popup once: one swipeable card per change. The
/// rule that decides it lives in WhatsNewGate; this keeps the cards while they are on screen.
@MainActor
final class WhatsNewLaunch: ObservableObject {
    static let shared = WhatsNewLaunch()

    /// The cards still to show, empty once the popup is closed or when there is no news.
    @Published private(set) var cards: [WhatsNewEntry] = []

    /// Created as the app's first screen is built, before anything else on launch writes to the
    /// defaults the rule reads, so a first launch is still told apart from an update.
    private init() {
        let news = WhatsNewGate.check()
        guard !news.isEmpty else { return }
        #if DEBUG
        // Debug builds show every card, the next release's included, to check them.
        cards = WhatsNewCatalog.previewEntries()
        #else
        cards = WhatsNewCatalog.newEntries(news)
        #endif
    }

    /// The version the popup's title names.
    var version: String {
        #if DEBUG
        return WhatsNewCatalog.releases.first?.version ?? WhatsNewText.appVersion
        #else
        return WhatsNewText.appVersion
        #endif
    }

    func close() { cards = [] }
}

/// Shows the popup over Home, the tab bar and mini player included: on Home only, and never on
/// top of a new version being offered. See more opens the full What's new page.
struct WhatsNewOnHome: ViewModifier {
    @ObservedObject private var launch = WhatsNewLaunch.shared
    @Environment(\.palette) private var palette
    let onHome: Bool
    let offeringUpdate: Bool

    @State private var showPage = false

    func body(content: Content) -> some View {
        content
            .overlay {
                if !launch.cards.isEmpty, onHome, !offeringUpdate {
                    WhatsNewPopup(version: launch.version, entries: launch.cards,
                                  onSkip: { withAnimation(.easeOut(duration: 0.2)) { launch.close() } },
                                  onSeeMore: {
                                      launch.close()
                                      showPage = true
                                  })
                        .transition(.opacity)
                }
            }
            .sheet(isPresented: $showPage) {
                WhatsNewScreen().environment(\.palette, palette)
            }
    }
}
