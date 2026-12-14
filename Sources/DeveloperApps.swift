import SwiftUI
import UIKit

/// "More apps by me": the other apps I make, each tile opening its repository.
/// Shown in the developer card of the account popup and in Settings › About.
struct DeveloperAppsView: View {
    @Environment(\.palette) private var palette

    static let otherApps: [(name: String, line: String, image: String, url: String)] = [
        ("Blazix", "Videos with no ads, offline and in a popup", "AppBlazix", "https://github.com/rajendra7169/blazix"),
        ("Blazbuds", "Control your wireless earbuds", "AppBlazbuds", "https://github.com/rajendra7169/blazbuds"),
        ("Fitevo", "Fitness, food and workouts with AI", "AppFitevo", "https://github.com/rajendra7169/fitevo"),
    ]

    var body: some View {
        VStack(spacing: 10) {
            Text("More apps by me")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(palette.onSurface)
            HStack(alignment: .top, spacing: 6) {
                ForEach(Self.otherApps, id: \.name) { app in
                    Button {
                        if let url = URL(string: app.url) { UIApplication.shared.open(url) }
                    } label: {
                        VStack(spacing: 4) {
                            // Corners are part of the picture, so nothing is clipped live.
                            Image(app.image)
                                .resizable()
                                .frame(width: 48, height: 48)
                            Text(verbatim: app.name)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(palette.onSurface)
                                .lineLimit(1)
                            Text(LocalizedStringKey(app.line))
                                .font(.system(size: 11))
                                .foregroundStyle(palette.onSurfaceVariant)
                                .multilineTextAlignment(.center)
                                .lineLimit(3)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .padding(.horizontal, 2)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: app.name))
                }
            }
        }
    }
}
