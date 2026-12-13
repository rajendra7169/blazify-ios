import SwiftUI

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// The greeting card's Wrapped pill: in the card's bottom-right corner from December to
/// 2 January, once there are five top songs for the year video. It opens Wrapped, which ends on
/// the year video (and has its share button at the top), so the year's recap reads as what it is
/// at a glance; a bare share mark did not.
struct YearVideoCardButton: View {
    @ObservedObject var player: Player
    @Environment(\.palette) private var palette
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
                Button { open = true } label: { WrappedPill() }
                    .buttonStyle(.plain)
            }
        }
        .task {
            guard Self.isSeason() else { offered = false; return }
            offered = YVYearStats.read(YVYearStats.year()).top.count >= 5
        }
        .fullScreenCover(isPresented: $open) {
            WrappedView(player: player) { open = false }
                .environment(\.palette, palette)
        }
    }
}

/// "Wrapped 2026" in the Blaze amber, dark words on it.
private struct WrappedPill: View {
    var body: some View {
        Text(verbatim: String(localized: "Wrapped") + " \(WrappedYear.year())")
            .font(.system(size: 13, weight: .heavy))
            .foregroundStyle(Color(hex: 0x1A0E00))
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(LinearGradient(colors: [Blaze.amber, Blaze.orange], startPoint: .leading, endPoint: .trailing),
                        in: Capsule())
            .contentShape(Capsule())
    }
}
