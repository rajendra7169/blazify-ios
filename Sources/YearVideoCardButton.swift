import SwiftUI

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// The greeting card's year-video button: in the card's bottom-right corner from December to
/// 2 January, once there are five top songs to put in the video. It makes and shares the video
/// right over Home.
struct YearVideoCardButton: View {
    @ObservedObject var player: Player
    @State private var offered = false
    @State private var open = false

    /// All of December and the first two days of January.
    static func isSeason(_ now: Date = Date()) -> Bool {
        let cal = Calendar.current
        let month = cal.component(.month, from: now)
        return month == 12 || (month == 1 && cal.component(.day, from: now) <= 2)
    }

    var body: some View {
        ZStack {
            if offered {
                Button { open = true } label: { YearVideoCardMark() }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Share your year video"))
            }
        }
        .task {
            guard Self.isSeason() else { offered = false; return }
            offered = YVYearStats.read(YVYearStats.year()).top.count >= 5
        }
        .fullScreenCover(isPresented: $open) { YearVideoView(player: player) }
    }
}

/// Small and quiet: a W for Wrapped that turns into the share mark and back every 2.6 s, so it
/// says what it is without words. Still when Reduce Motion is on.
private struct YearVideoCardMark: View {
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var showW = false

    var body: some View {
        ZStack {
            if showW && !calm {
                Text(verbatim: "W")
                    .font(.system(size: 14, weight: .heavy))
                    .transition(mark)
            } else {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 13, weight: .semibold))
                    .transition(mark)
            }
        }
        .foregroundStyle(.white.opacity(0.8))
        .frame(width: 30, height: 30)
        .background(Circle().fill(.white.opacity(0.14)))
        .contentShape(Circle())
        .task(id: calm) {
            guard !calm else { showW = false; return }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_600_000_000)
                if Task.isCancelled { break }
                withAnimation(.easeInOut(duration: 0.38)) { showW.toggle() }
            }
        }
    }

    private var mark: AnyTransition {
        .asymmetric(
            insertion: .opacity.combined(with: .scale(scale: 0.5)).animation(.easeOut(duration: 0.38)),
            removal: .opacity.combined(with: .scale(scale: 0.5)).animation(.easeIn(duration: 0.22))
        )
    }
}
