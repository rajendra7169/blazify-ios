import SwiftUI
import UIKit

/// Blazify Project (C) 2026
/// Licensed under GPL-3.0

/// Report a problem: one tap says what is wrong, and the report carries the rest (the sound
/// setup right now, the player, settings and the app's recent log), so even an empty message is
/// useful. Everything that would be sent can be read here first.
struct ReportProblemView: View {
    @ObservedObject var player: Player
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var kind: BugReport.Kind?
    @State private var showAll = false
    @State private var notice: LocalizedStringKey?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("What's wrong?")
                        .font(.blaze(15, .semibold))
                        .foregroundStyle(palette.onSurface)
                    ReportChipFlow(spacing: 8) {
                        ForEach(BugReport.Kind.allCases) { k in
                            chip(k)
                        }
                    }
                    Text("You don't need to write anything. The report carries your version and phone, how the sound is set up right now and the app's recent log, so the problem can be found from it alone. Links and accounts are left out, and nothing is sent unless you send it.")
                        .font(.blaze(13))
                        .foregroundStyle(palette.onSurfaceVariant)
                        .fixedSize(horizontal: false, vertical: true)

                    // Shown rather than merely attached. Nothing about someone's phone should
                    // leave without them having seen it first.
                    Button {
                        showAll.toggle()
                    } label: {
                        Text(showAll ? LocalizedStringKey("Hide the details") : LocalizedStringKey("See everything that is sent"))
                            .font(.blaze(13.5, .semibold))
                            .foregroundStyle(palette.accent)
                    }
                    .buttonStyle(.plain)
                    Text(showAll ? BugReport.report(player: player, kind: kind) : BugReport.details())
                        .font(.system(size: showAll ? 10 : 12, design: .monospaced))
                        .foregroundStyle(palette.onSurfaceVariant)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)

                    VStack(spacing: 10) {
                        // Email first: it is the only one that asks nothing of somebody who
                        // just wants to say it is broken.
                        choice("Send it as an email", icon: "envelope") {
                            let picked = kind
                            dismiss()
                            // After the sheet has gone, so the mail sheet has somewhere to sit.
                            Task { @MainActor in
                                try? await Task.sleep(nanoseconds: 600_000_000)
                                BugReport.emailReport(player: player, kind: picked)
                            }
                        }
                        choice("Copy it to the clipboard", icon: "doc.on.doc") {
                            BugReport.copyReport(player: player, kind: kind)
                            show("Report copied. Paste it in your message, nothing else needed.", thenOpen: nil)
                        }
                        choice("Open the issue tracker", icon: "arrow.up.right.square") {
                            // The form cannot take the whole log in its link; it is on the
                            // clipboard to paste.
                            BugReport.copyReport(player: player, kind: kind)
                            let picked = kind
                            show("Report copied. Paste it into the description box.") {
                                BugReport.openTrackerForReport(kind: picked)
                            }
                        }
                        // The picture behind the player is the one thing that cannot be debugged
                        // from a desk: its log is what to paste into a report about it.
                        choice("Copy the Video Art log", icon: "film") {
                            UIPasteboard.general.string = VideoArtLog.text
                            show("Copied", thenOpen: nil)
                        }
                    }
                    .padding(.top, 6)
                }
                .padding(20)
            }
            .background(palette.scaffold.ignoresSafeArea())
            .overlay(alignment: .bottom) {
                if let notice {
                    Text(notice)
                        .font(.blaze(13.5, .semibold))
                        .foregroundStyle(palette.onAccent)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 18).padding(.vertical, 12)
                        .background(palette.accent, in: Capsule())
                        .padding(.horizontal, 20).padding(.bottom, 16)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .navigationTitle("Report a problem")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func chip(_ k: BugReport.Kind) -> some View {
        let on = kind == k
        return Button {
            kind = on ? nil : k
        } label: {
            HStack(spacing: 6) {
                if on { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)) }
                Text(k.label).font(.blaze(13.5, .medium))
            }
            .foregroundStyle(on ? palette.onAccent : palette.onSurface)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(on ? palette.accent : palette.surfaceHigh, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func choice(_ title: LocalizedStringKey, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(palette.accent)
                    .frame(width: 24)
                Text(title).font(.blaze(15, .semibold)).foregroundStyle(palette.onSurface)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16).padding(.vertical, 14)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    /// Says what happened for a moment, then closes the sheet (and opens the form, if one).
    private func show(_ text: LocalizedStringKey, thenOpen: (() -> Void)?) {
        withAnimation(.easeOut(duration: 0.2)) { notice = text }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            dismiss()
            thenOpen?()
        }
    }
}

/// Chips that wrap onto as many rows as the words need, in any language and text size.
struct ReportChipFlow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let rows = arrange(width: width, subviews: subviews)
        let height = rows.last.map { $0.y + $0.height } ?? 0
        let used = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? used, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = arrange(width: bounds.width, subviews: subviews)
        for row in rows {
            var x = bounds.minX
            for index in row.items {
                let size = subviews[index].sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
                subviews[index].place(at: CGPoint(x: x, y: bounds.minY + row.y),
                                      proposal: ProposedViewSize(width: min(size.width, bounds.width), height: size.height))
                x += min(size.width, bounds.width) + spacing
            }
        }
    }

    private struct Row {
        var items: [Int] = []
        var y: CGFloat = 0
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(ProposedViewSize(width: width, height: nil))
            let w = min(size.width, width)
            let extra = current.items.isEmpty ? w : current.width + spacing + w
            if !current.items.isEmpty && extra > width {
                rows.append(current)
                current = Row(items: [], y: current.y + current.height + spacing, width: 0, height: 0)
            }
            current.width = current.items.isEmpty ? w : current.width + spacing + w
            current.height = max(current.height, size.height)
            current.items.append(index)
        }
        if !current.items.isEmpty { rows.append(current) }
        return rows
    }
}
