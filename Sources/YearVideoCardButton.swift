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
                Button { open = true } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(.white.opacity(0.22)))
                        .contentShape(Circle())
                }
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
