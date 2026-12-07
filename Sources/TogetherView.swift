import CoreImage
import SwiftUI
import UIKit

/// Blaze Together. Out of a room: an orbit header, the link status in one line,
/// a Host/Join switch with your name (and the code when joining) and a short
/// guide to how rooms work. In a room: the code letter by letter with copy,
/// share and QR, what the room is playing, requests and suggestions for the
/// host, and everyone listening.
///
/// Everyone follows the host's playback. Same server and protocol as Blazify on
/// Android, so an iPhone and an Android phone can share a room.
struct TogetherView: View {
    @Environment(\.palette) private var palette
    @ObservedObject private var lt = ListenTogether.shared
    @Environment(\.dismiss) private var dismiss

    @State private var joinCode = ""
    @State private var name = ListenTogether.shared.username
    @State private var joinMode = false
    @State private var copied = false
    @State private var showSettings = false
    @State private var showQR = false
    @State private var managing: ListenTogether.Member?

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 18) {
                        Color.clear.frame(height: 0).id("top")
                        if lt.state == .inRoom {
                            HStack { Spacer(); statusPill; Spacer() }
                            roomCard
                            if lt.isHost, !lt.pendingJoins.isEmpty { joinRequests }
                            if lt.isHost, !lt.pendingSuggestions.isEmpty { suggestions }
                            nowPlaying
                            listeners
                            leaveButton
                        } else {
                            TogetherOrbit()
                            titleBlock
                            HStack { Spacer(); statusPill; Spacer() }
                            startOrJoin
                            howRoomsWork
                        }
                        settingsLink
                    }
                    .padding(20)
                    .playerBottomPadding()
                }
                .onChange(of: lt.state == .inRoom) { proxy.scrollTo("top") }
            }
            .background(palette.scaffold.ignoresSafeArea())
            .navigationTitle("Blaze Together")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }.tint(palette.accent)
                }
            }
            .navigationDestination(isPresented: $showSettings) { TogetherSettingsView() }
            .sheet(isPresented: $showQR) {
                TogetherQRSheet(code: lt.roomCode).environment(\.palette, palette)
            }
            .confirmationDialog(managing?.name ?? "", isPresented: managingBinding, titleVisibility: .visible) {
                if let member = managing {
                    Button("Make \(member.name) the host") { lt.transferHost(to: member) }
                    Button("Remove from room", role: .destructive) { lt.kick(member) }
                    Button("Remove and block", role: .destructive) {
                        lt.block(member.name)
                        lt.kick(member, reason: "Blocked by host")
                    }
                    Button("Cancel", role: .cancel) {}
                }
            }
        }
    }

    private var managingBinding: Binding<Bool> {
        Binding(get: { managing != nil }, set: { if !$0 { managing = nil } })
    }

    // MARK: Out of a room

    private var titleBlock: some View {
        VStack(spacing: 6) {
            Text("Blaze Together")
                .font(.blaze(26, .bold))
                .foregroundStyle(palette.onSurface)
            Text("Hear the same song at the same moment as your friends, wherever they are.")
                .font(.blaze(14))
                .foregroundStyle(palette.onSurfaceVariant)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)
        }
    }

    private var statusPill: some View {
        let (label, colour): (String, Color) = {
            switch lt.state {
            case .inRoom: return ("Connected", .green)
            case .connecting: return ("Connecting…", palette.accent)
            case .failed(let why): return (why.isEmpty ? "Connection error" : why, .red)
            case .idle: return ("Not in a room", palette.onSurfaceVariant)
            }
        }()
        return HStack(spacing: 8) {
            if lt.state == .connecting {
                ProgressView().controlSize(.mini).tint(colour)
            } else {
                Circle().fill(colour).frame(width: 9, height: 9)
            }
            Text(LocalizedStringKey(label))
                .font(.blaze(13, .semibold))
                .foregroundStyle(palette.onSurface)
                .lineLimit(1)
        }
        .padding(.horizontal, 16)
        .frame(height: 38)
        .background(palette.surface)
        .clipShape(Capsule())
    }

    private var startOrJoin: some View {
        let trimmedName = name.trimmingCharacters(in: .whitespaces)
        let busy = lt.state == .connecting
        let ready = !trimmedName.isEmpty && !busy && (!joinMode || joinCode.count == 8)
        return card {
            VStack(alignment: .leading, spacing: 14) {
                modeSwitch

                Text(LocalizedStringKey(joinMode
                     ? "Ask the host for their code, or paste the invite link they sent."
                     : "You pick the music. You get a code, a link and a QR code to share."))
                    .font(.blaze(12.5))
                    .foregroundStyle(palette.onSurfaceVariant)

                VStack(alignment: .leading, spacing: 6) {
                    field(icon: "person", placeholder: "Your name", text: $name)
                        .onChange(of: name) { lt.saveUsername(name) }
                    Text("Friends see this name in the room")
                        .font(.blaze(11.5))
                        .foregroundStyle(palette.onSurfaceVariant)
                        .padding(.leading, 14)
                }

                if joinMode {
                    HStack(spacing: 10) {
                        Image(systemName: "person.2")
                            .foregroundStyle(palette.accent)
                        TextField("8-letter code", text: $joinCode)
                            .textFieldStyle(.plain)
                            .font(.system(size: 17, weight: .semibold, design: .monospaced))
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .foregroundStyle(palette.onSurface)
                            .tint(palette.accent)
                            .onChange(of: joinCode) {
                                // A whole invite link pasted in becomes its code.
                                let cleaned = joinCode.count > 8
                                    ? (ListenTogether.roomCode(in: joinCode) ?? String(joinCode.prefix(8)))
                                    : joinCode.uppercased()
                                let code = String(cleaned.filter { $0.isLetter || $0.isNumber }.prefix(8))
                                if code != joinCode { joinCode = code }
                            }
                        if joinCode.isEmpty {
                            Button {
                                if let code = ListenTogether.roomCode(in: UIPasteboard.general.string ?? "") {
                                    joinCode = code
                                }
                            } label: {
                                Label("Paste", systemImage: "doc.on.clipboard")
                                    .font(.blaze(13, .semibold))
                                    .foregroundStyle(palette.accent)
                            }
                            .buttonStyle(.plain)
                        } else {
                            Button { joinCode = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(palette.onSurfaceVariant)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 12).padding(.horizontal, 14)
                    .background(palette.onSurface.opacity(0.06))
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }

                if case .failed(let why) = lt.state, !why.isEmpty {
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.circle.fill")
                        Text(why).font(.blaze(13, .medium))
                    }
                    .foregroundStyle(.red)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.red.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }

                Button {
                    lt.saveUsername(trimmedName)
                    if joinMode { lt.joinRoom(code: joinCode) } else { lt.createRoom() }
                } label: {
                    HStack(spacing: 10) {
                        if busy {
                            ProgressView().tint(palette.onAccent)
                        } else {
                            Image(systemName: joinMode ? "arrow.right.circle" : "plus")
                        }
                        Text(LocalizedStringKey(joinMode ? "Join room" : "Start a room"))
                    }
                    .font(.blaze(16, .semibold))
                    .foregroundStyle(palette.onAccent)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(palette.accent.opacity(ready || busy ? 1 : 0.35))
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(!ready)
            }
            .animation(.easeInOut(duration: 0.22), value: joinMode)
        }
    }

    private var modeSwitch: some View {
        HStack(spacing: 0) {
            segment("Host", selected: !joinMode) { joinMode = false }
            segment("Join", selected: joinMode) { joinMode = true }
        }
        .padding(4)
        .background(palette.onSurface.opacity(0.06))
        .clipShape(Capsule())
    }

    @Namespace private var thumb

    private func segment(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(LocalizedStringKey(title))
                .font(.blaze(15, .semibold))
                .foregroundStyle(selected ? palette.onAccent : palette.onSurfaceVariant)
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .background {
                    if selected {
                        Capsule().fill(palette.accent).matchedGeometryEffect(id: "thumb", in: thumb)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var howRoomsWork: some View {
        card {
            VStack(alignment: .leading, spacing: 16) {
                Text("How rooms work")
                    .font(.blaze(17, .bold))
                    .foregroundStyle(palette.onSurface)
                howRow("arrow.triangle.2.circlepath", "Always in step",
                       "Everyone hears the same second of the same song. Play, pause and skips follow the host.")
                howRow("qrcode", "Invite your way",
                       "Share the code, a link or a QR code. The host lets each guest in, or lets everyone in automatically from settings.")
                howRow("music.note.list", "Everyone adds songs",
                       "Guests suggest songs from any song menu, and the host chooses what goes in the queue.")
                howRow("person", "Free, no account",
                       "Just pick a name. No sign-in and nothing to pay.")
                Divider().overlay(palette.separator)
                Text("When you're connected but not in a room, Blaze Together disconnects after 30 minutes in the background to save battery.")
                    .font(.blaze(12))
                    .foregroundStyle(palette.onSurfaceVariant)
            }
        }
    }

    private func howRow(_ icon: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(palette.accent)
                .frame(width: 40, height: 40)
                .background(palette.accent.opacity(0.14))
                .clipShape(Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(title))
                    .font(.blaze(15, .semibold))
                    .foregroundStyle(palette.onSurface)
                Text(LocalizedStringKey(text))
                    .font(.blaze(12.5))
                    .foregroundStyle(palette.onSurfaceVariant)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: In a room

    private var roomCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Room code")
                    .font(.blaze(13, .semibold))
                    .foregroundStyle(palette.onAccent.opacity(0.85))
                Spacer()
                Label(LocalizedStringKey(lt.isHost ? "You are the host" : "You are a guest"),
                      systemImage: lt.isHost ? "crown.fill" : "person.fill")
                    .font(.blaze(12, .semibold))
                    .foregroundStyle(palette.onAccent)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(palette.onAccent.opacity(0.18))
                    .clipShape(Capsule())
            }

            Button { copyCode() } label: {
                HStack(spacing: 5) {
                    ForEach(Array(lt.roomCode.enumerated()), id: \.offset) { _, letter in
                        Text(String(letter))
                            .font(.system(size: 22, weight: .bold, design: .monospaced))
                            .foregroundStyle(palette.onAccent)
                            .frame(maxWidth: .infinity)
                            .aspectRatio(0.78, contentMode: .fit)
                            .background(palette.onAccent.opacity(0.16))
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
            }
            .buttonStyle(.plain)

            Text("Listeners · \(lt.members.filter(\.isConnected).count)")
                .font(.blaze(14))
                .foregroundStyle(palette.onAccent.opacity(0.85))

            HStack(spacing: 8) {
                glassAction(copied ? "Copied" : "Copy code", copied ? "checkmark" : "doc.on.doc") { copyCode() }
                glassAction("Share", "square.and.arrow.up") {
                    share(String(localized: "Listen with me on Blazify. Room \(lt.roomCode): \(ListenTogether.inviteLink(lt.roomCode))"))
                }
                glassAction("QR code", "qrcode") { showQR = true }
            }
        }
        .padding(20)
        .background(palette.heroGradient)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private func glassAction(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 17, weight: .semibold))
                Text(LocalizedStringKey(title)).font(.blaze(12, .semibold)).lineLimit(1)
            }
            .foregroundStyle(palette.onAccent)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(palette.onAccent.opacity(0.18))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var nowPlaying: some View {
        card {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Now playing")
                        .font(.blaze(17, .bold))
                        .foregroundStyle(palette.onSurface)
                    Spacer()
                    if lt.currentTrack != nil {
                        Label(lt.roomPlaying ? "Playing" : "Paused",
                              systemImage: lt.roomPlaying ? "waveform" : "pause.fill")
                            .font(.blaze(12, .semibold))
                            .foregroundStyle(lt.roomPlaying ? palette.accent : palette.onSurfaceVariant)
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .background((lt.roomPlaying ? palette.accent : palette.onSurfaceVariant).opacity(0.15))
                            .clipShape(Capsule())
                    }
                }
                if let track = lt.currentTrack {
                    HStack(spacing: 14) {
                        RemoteImage(url: URL(string: track.thumbnail), size: 56) {
                            palette.onSurface.opacity(0.08)
                        }
                        .frame(width: 56, height: 56)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.title)
                                .font(.blaze(15, .semibold))
                                .foregroundStyle(palette.onSurface)
                                .lineLimit(1)
                            Text(track.artist)
                                .font(.blaze(13))
                                .foregroundStyle(palette.onSurfaceVariant)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    if lt.upNext > 0 {
                        Text("\(lt.upNext) up next")
                            .font(.blaze(12))
                            .foregroundStyle(palette.onSurfaceVariant)
                    }
                } else {
                    HStack(spacing: 14) {
                        Image(systemName: "music.note")
                            .font(.system(size: 20))
                            .foregroundStyle(palette.onSurfaceVariant)
                            .frame(width: 56, height: 56)
                            .background(palette.onSurface.opacity(0.06))
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Nothing playing yet")
                                .font(.blaze(15, .medium))
                                .foregroundStyle(palette.onSurface)
                            Text(LocalizedStringKey(lt.isHost ? "Play any song and everyone in the room hears it."
                                           : "The host hasn't picked a song yet."))
                                .font(.blaze(12.5))
                                .foregroundStyle(palette.onSurfaceVariant)
                        }
                    }
                }
            }
        }
    }

    private var listeners: some View {
        let sorted = lt.members.sorted { a, b in
            if a.isHost != b.isHost { return a.isHost }
            return a.isConnected && !b.isConnected
        }
        return card {
            VStack(alignment: .leading, spacing: 10) {
                Text("Listeners · \(lt.members.filter(\.isConnected).count)")
                    .font(.blaze(17, .bold))
                    .foregroundStyle(palette.onSurface)
                if lt.isHost, lt.members.count > 1 {
                    Text("Tap a listener to manage them")
                        .font(.blaze(12))
                        .foregroundStyle(palette.onSurfaceVariant)
                }
                ForEach(sorted) { member in
                    let isMe = member.id == lt.userId
                    let canManage = lt.isHost && !member.isHost
                    Button { if canManage { managing = member } } label: {
                        HStack(spacing: 12) {
                            avatar(member.name, online: member.isConnected)
                            Text(member.name)
                                .font(.blaze(15, isMe ? .semibold : .regular))
                                .foregroundStyle(member.isConnected ? palette.onSurface : palette.onSurfaceVariant)
                                .lineLimit(1)
                            if member.isHost { badge("Host", palette.accent) }
                            if isMe { badge("You", palette.onSurfaceVariant) }
                            if !member.isConnected { badge("Away", palette.onSurfaceVariant) }
                            Spacer(minLength: 0)
                            if canManage {
                                Image(systemName: "ellipsis")
                                    .foregroundStyle(palette.onSurfaceVariant)
                            }
                        }
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!canManage)
                }
            }
        }
    }

    private var joinRequests: some View {
        card {
            VStack(alignment: .leading, spacing: 12) {
                sectionTitle("Join requests", count: lt.pendingJoins.count)
                ForEach(lt.pendingJoins) { member in
                    HStack(spacing: 12) {
                        avatar(member.name, online: true)
                        Text(member.name)
                            .font(.blaze(15, .medium))
                            .foregroundStyle(palette.onSurface)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        approveReject(approve: { lt.approve(member) }, reject: { lt.reject(member) })
                    }
                }
            }
        }
    }

    private var suggestions: some View {
        card {
            VStack(alignment: .leading, spacing: 12) {
                sectionTitle("Song suggestions", count: lt.pendingSuggestions.count)
                ForEach(lt.pendingSuggestions) { suggestion in
                    HStack(spacing: 12) {
                        RemoteImage(url: URL(string: suggestion.track.thumbnail), size: 44) {
                            palette.onSurface.opacity(0.08)
                        }
                        .frame(width: 44, height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(suggestion.track.title)
                                .font(.blaze(14, .medium))
                                .foregroundStyle(palette.onSurface)
                                .lineLimit(1)
                            Text("Suggested by \(suggestion.fromName)")
                                .font(.blaze(12))
                                .foregroundStyle(palette.onSurfaceVariant)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        approveReject(approve: { lt.approveSuggestion(suggestion) },
                                      reject: { lt.rejectSuggestion(suggestion) })
                    }
                }
            }
        }
    }

    private var leaveButton: some View {
        Button { lt.leave() } label: {
            HStack(spacing: 8) {
                Image(systemName: "rectangle.portrait.and.arrow.right")
                Text("Leave room").font(.blaze(16, .semibold))
            }
            .foregroundStyle(.red)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .overlay(Capsule().stroke(Color.red.opacity(0.6), lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var settingsLink: some View {
        Button { showSettings = true } label: {
            HStack(spacing: 14) {
                Image(systemName: "gearshape")
                    .foregroundStyle(palette.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Together settings")
                        .font(.blaze(15, .semibold))
                        .foregroundStyle(palette.onSurface)
                    Text("Server, auto-approve, blocked people")
                        .font(.blaze(12))
                        .foregroundStyle(palette.onSurfaceVariant)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13))
                    .foregroundStyle(palette.onSurface.opacity(0.35))
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.surface)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: Bits

    private func copyCode() {
        UIPasteboard.general.string = lt.roomCode
        copied = true
        Task {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            copied = false
        }
    }

    private func field(icon: String, placeholder: String, text: Binding<String>) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).foregroundStyle(palette.accent)
            TextField(LocalizedStringKey(placeholder), text: text)
                .textFieldStyle(.plain)
                .foregroundStyle(palette.onSurface)
                .tint(palette.accent)
            if !text.wrappedValue.isEmpty {
                Button { text.wrappedValue = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(palette.onSurfaceVariant)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 12).padding(.horizontal, 14)
        .background(palette.onSurface.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func sectionTitle(_ title: String, count: Int) -> some View {
        HStack {
            Text(LocalizedStringKey(title))
                .font(.blaze(17, .bold))
                .foregroundStyle(palette.onSurface)
            Spacer()
            badge("\(count)", palette.accent)
        }
    }

    private func approveReject(approve: @escaping () -> Void, reject: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Button(action: reject) {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.red)
                    .frame(width: 36, height: 36)
                    .background(Color.red.opacity(0.15))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            Button(action: approve) {
                Image(systemName: "checkmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(palette.onAccent)
                    .frame(width: 36, height: 36)
                    .background(palette.accent)
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
        }
    }

    private func badge(_ text: String, _ colour: Color) -> some View {
        Text(LocalizedStringKey(text))
            .font(.blaze(11, .semibold))
            .foregroundStyle(colour)
            .padding(.horizontal, 8).padding(.vertical, 2)
            .background(colour.opacity(0.15))
            .clipShape(Capsule())
    }

    /// A steady colour per name, so each listener keeps the same badge colour.
    private func avatarColour(_ name: String) -> Color {
        let colours: [Color] = [palette.accent, .teal, .indigo, .pink, .orange, .purple]
        let sum = name.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        return colours[sum % colours.count]
    }

    private func avatar(_ name: String, online: Bool) -> some View {
        let colour = avatarColour(name)
        return Circle()
            .fill(colour.opacity(0.2))
            .frame(width: 42, height: 42)
            .overlay(
                Text(String(name.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased())
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(colour),
            )
            .overlay(alignment: .bottomTrailing) {
                if online {
                    Circle().fill(.green).frame(width: 9, height: 9)
                        .padding(2).background(palette.surface).clipShape(Circle())
                }
            }
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.surface)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private func share(_ text: String) {
        let sheet = UIActivityViewController(activityItems: [text], applicationActivities: nil)
        guard let root = UIApplication.shared.connectedScenes
            .compactMap({ ($0 as? UIWindowScene)?.keyWindow })
            .first?.rootViewController else { return }
        // We're inside a sheet, so present from whatever is on top.
        var top = root
        while let next = top.presentedViewController { top = next }
        top.present(sheet, animated: true)
    }
}

/// Friends circling one song: two faint rings round a gradient disc, with dots
/// travelling them. The turn is a single repeating rotation the system animates,
/// so the page is not redrawn frame by frame; it stands still with Reduce Motion.
private struct TogetherOrbit: View {
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var spin = false

    var body: some View {
        ZStack {
            Circle().stroke(palette.onSurface.opacity(0.12), lineWidth: 1).frame(width: 180, height: 180)
            Circle().stroke(palette.onSurface.opacity(0.18), lineWidth: 1).frame(width: 122, height: 122)
            Circle().fill(palette.accent.opacity(0.10)).frame(width: 106, height: 106)

            ZStack {
                dot(14, palette.accent).offset(y: -90)
                dot(10, palette.accent.opacity(0.6)).offset(y: 90)
            }
            .rotationEffect(.degrees(spin ? 360 : 0))

            ZStack {
                dot(9, palette.accent.opacity(0.8)).offset(x: 61)
                dot(8, palette.onSurface.opacity(0.35)).offset(x: -61)
            }
            .rotationEffect(.degrees(spin ? -360 : 0))

            Circle()
                .fill(palette.heroGradient)
                .frame(width: 84, height: 84)
                .overlay(
                    Image(systemName: "person.2.fill")
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(palette.onAccent),
                )
        }
        .frame(width: 196, height: 196)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: 14).repeatForever(autoreverses: false)) { spin = true }
        }
        .accessibilityHidden(true)
    }

    private func dot(_ size: CGFloat, _ colour: Color) -> some View {
        Circle().fill(colour).frame(width: size, height: size)
    }
}

/// The room's invite as a QR code: a phone camera opens the link and joins.
private struct TogetherQRSheet: View {
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    let code: String
    @State private var image: UIImage?
    @State private var copied = false

    var body: some View {
        VStack(spacing: 16) {
            Text("Scan to join")
                .font(.blaze(22, .bold))
                .foregroundStyle(palette.onSurface)
                .padding(.top, 28)
            Group {
                if let image {
                    Image(uiImage: image).interpolation(.none).resizable().scaledToFit()
                } else {
                    Color.white
                }
            }
            .frame(width: 220, height: 220)
            .padding(12)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            Text(code)
                .font(.system(size: 24, weight: .bold, design: .monospaced))
                .tracking(4)
                .foregroundStyle(palette.accent)
            Text("Point a phone camera at this code to open the invite.")
                .font(.blaze(13))
                .foregroundStyle(palette.onSurfaceVariant)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            HStack(spacing: 12) {
                Button {
                    UIPasteboard.general.string = ListenTogether.inviteLink(code)
                    copied = true
                } label: {
                    Text(LocalizedStringKey(copied ? "Copied" : "Copy link"))
                        .font(.blaze(15, .semibold))
                        .foregroundStyle(palette.onSurface)
                        .frame(maxWidth: .infinity).frame(height: 48)
                        .background(palette.onSurface.opacity(0.08))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                Button { dismiss() } label: {
                    Text("Done")
                        .font(.blaze(15, .semibold))
                        .foregroundStyle(palette.onAccent)
                        .frame(maxWidth: .infinity).frame(height: 48)
                        .background(palette.accent)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 24)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
        .background(palette.scaffold.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .task {
            let link = ListenTogether.inviteLink(code)
            image = await Task.detached { Self.qr(link) }.value
        }
    }

    nonisolated private static func qr(_ text: String) -> UIImage? {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(text.utf8), forKey: "inputMessage")
        filter.setValue("L", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)),
              let cg = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

/// Listen Together settings, — reachable
/// both from the Together sheet and from Settings > Connections.
struct TogetherSettingsView: View {
    @Environment(\.palette) private var palette
    @ObservedObject private var lt = ListenTogether.shared

    @AppStorage("ltAutoApproveJoins") private var autoApproveJoins = false
    @AppStorage("ltAutoApproveSuggestions") private var autoApproveSuggestions = false
    @AppStorage("ltServerURL") private var serverURL = ListenTogether.defaultServer

    @State private var name = ListenTogether.shared.username
    @State private var showLogs = false
    @State private var showBlocked = false

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                group {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Username")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(palette.onSurface)
                        Text(LocalizedStringKey(lt.state == .inRoom
                             ? "The username can't be changed while you're in a room."
                             : "How you appear to everyone else in the room."))
                            .font(.system(size: 12))
                            .foregroundStyle(palette.onSurfaceVariant)
                        TextField("Username", text: $name)
                            .textFieldStyle(.plain)
                            .foregroundStyle(palette.onSurface)
                            .tint(palette.accent)
                            .disabled(lt.state == .inRoom)
                            .padding(.vertical, 10).padding(.horizontal, 14)
                            .background(palette.onSurface.opacity(0.06))
                            .clipShape(Capsule())
                            .onChange(of: name) { lt.saveUsername(name) }
                    }
                    .padding(16)
                }

                group {
                    toggle("Auto-approve join requests",
                           "Let people in without reviewing each request.",
                           $autoApproveJoins)
                    Divider().overlay(palette.separator)
                    toggle("Auto-approve song suggestions",
                           "Add guests' songs to the queue without asking.",
                           $autoApproveSuggestions)
                }

                group {
                    row("Blocked users",
                        lt.blocked.isEmpty ? "No blocked users" : String(localized: "\(lt.blocked.count) blocked")) {
                        showBlocked = true
                    }
                    Divider().overlay(palette.separator)
                    row("Connection logs",
                        lt.logs.isEmpty ? "No logs yet" : String(localized: "\(lt.logs.count) events")) {
                        showLogs = true
                    }
                }

                group {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Server URL")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(palette.onSurface)
                        Text("Must match your friends' server, or you won't see each other's rooms.")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.onSurfaceVariant)
                        TextField("Server", text: $serverURL)
                            .textFieldStyle(.plain)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .foregroundStyle(palette.onSurface)
                            .tint(palette.accent)
                            .padding(.vertical, 10).padding(.horizontal, 14)
                            .background(palette.onSurface.opacity(0.06))
                            .clipShape(Capsule())
                        Button("Reset to default") { serverURL = ListenTogether.defaultServer }
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(palette.accent)
                    }
                    .padding(16)
                }
            }
            .padding(16)
            .playerBottomPadding()
        }
        .background(palette.scaffold.ignoresSafeArea())
        .navigationTitle("Together settings")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showLogs) { TogetherLogsView() }
        .sheet(isPresented: $showBlocked) { TogetherBlockedView() }
    }

    private func group<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0) { content() }
            .background(palette.surface)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func row(_ title: String, _ value: String,
                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(LocalizedStringKey(title))
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(palette.onSurface)
                    Text(LocalizedStringKey(value))
                        .font(.system(size: 12))
                        .foregroundStyle(palette.onSurfaceVariant)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13))
                    .foregroundStyle(palette.onSurface.opacity(0.35))
            }
            .padding(16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func toggle(_ title: String, _ subtitle: String,
                        _ binding: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(title))
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(palette.onSurface)
                Text(LocalizedStringKey(subtitle))
                    .font(.system(size: 12))
                    .foregroundStyle(palette.onSurfaceVariant)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: binding).labelsHidden().tint(palette.accent)
        }
        .padding(16)
    }
}

/// Connection events, with a copy button.
struct TogetherLogsView: View {
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var lt = ListenTogether.shared

    var body: some View {
        NavigationStack {
            ScrollView {
                if lt.logs.isEmpty {
                    Text("No logs yet")
                        .font(.system(size: 14))
                        .foregroundStyle(palette.onSurfaceVariant)
                        .padding(.top, 60)
                } else {
                    Text(lt.logs.joined(separator: "\n"))
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(palette.onSurface)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                }
            }
            .background(palette.scaffold.ignoresSafeArea())
            .navigationTitle("Connection logs")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("Copy") { UIPasteboard.general.string = lt.logs.joined(separator: "\n") }
                        Button("Clear", role: .destructive) { lt.clearLogs() }
                    } label: {
                        Image(systemName: "ellipsis")
                    }
                }
            }
        }
    }
}

/// The block list, with swipe-to-unblock.
struct TogetherBlockedView: View {
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var lt = ListenTogether.shared

    var body: some View {
        NavigationStack {
            Group {
                if lt.blocked.isEmpty {
                    Text("No blocked users")
                        .font(.system(size: 14))
                        .foregroundStyle(palette.onSurfaceVariant)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        ForEach(lt.blocked, id: \.self) { name in
                            Text(name).foregroundStyle(palette.onSurface)
                                .listRowBackground(palette.surface)
                        }
                        .onDelete { offsets in
                            offsets.map { lt.blocked[$0] }.forEach(lt.unblock)
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .background(palette.scaffold.ignoresSafeArea())
            .navigationTitle("Blocked users")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
    }
}
