import AppKit
import SwiftUI

let panelSize = NSSize(width: 360, height: 540)
let corner: CGFloat = 28

/// The system Liquid Glass view, looked up at run time because the installed SDK predates it.
struct GlassBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        if let type = NSClassFromString("NSGlassEffectView") as? NSView.Type {
            let glass = type.init(frame: .zero)
            glass.setValue(corner, forKey: "cornerRadius")
            return glass
        }
        let blur = NSVisualEffectView()
        blur.material = .popover
        blur.state = .active
        return blur
    }
    func updateNSView(_ view: NSView, context: Context) {}
}

extension Song {
    var artworkURL: URL? {
        artwork.flatMap { URL(string: $0.replacingOccurrences(of: "100x100bb", with: "600x600bb")
        // YouTube's default thumbnail has black bars baked in; this one is plain 16:9.
        .replacingOccurrences(of: "/hqdefault.jpg", with: "/mqdefault.jpg")) }
    }
    func fractionLeft(at now: Date) -> Double {
        max(0, min(1, 1 - now.timeIntervalSince(addedAt) / lifetime))
    }
}

struct Artwork: View {
    let song: Song
    var body: some View {
        Color.white.opacity(0.08)
            .overlay {
                AsyncImage(url: song.artworkURL) { $0.resizable().scaledToFill() } placeholder: {
                    Image(systemName: "music.note").font(.title).foregroundStyle(.white.opacity(0.4))
                }
            }
            .clipped()
    }
}

/// A short note on a cover, like a speech bubble.
struct NoteBubble: View {
    let text: String
    let large: Bool
    var body: some View {
        Text(text)
            .font(.system(size: large ? 12 : 10.5, weight: .medium, design: .rounded))
            .lineLimit(large ? 2 : 3)
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(Color.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(.white.opacity(0.2), lineWidth: 0.8))
            .frame(maxWidth: large ? 260 : 150, alignment: .leading)
    }
}

/// Offered right after adding a song: say why, or ignore it.
struct NoteBar: View {
    @ObservedObject var bucket: Bucket
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "text.bubble").font(.system(size: 12)).opacity(0.7)
            TextField("Say why you shared it (optional)", text: $text)
                .textFieldStyle(.plain).font(.system(size: 12.5, design: .rounded))
                .focused($focused)
                .onSubmit { bucket.attachNote(text) }
                .onChange(of: text) { _, new in if new.count > Song.noteLimit { text = String(new.prefix(Song.noteLimit)) } }
            if text.count > 60 { Text("\(Song.noteLimit - text.count)").font(.system(size: 10)).opacity(0.6) }
            Button { text.isEmpty ? (bucket.noting = nil) : bucket.attachNote(text) } label: {
                Image(systemName: text.isEmpty ? "xmark" : "arrow.up.circle.fill").font(.system(size: text.isEmpty ? 10 : 16, weight: .semibold))
            }
            .buttonStyle(.plain).opacity(text.isEmpty ? 0.6 : 1)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(.white.opacity(0.25), lineWidth: 0.8))
        .onAppear { focused = true }
        .onExitCommand { bucket.noting = nil }
        // Quietly goes away if ignored.
        .task(id: bucket.noting) {
            try? await Task.sleep(nanoseconds: 20_000_000_000)
            if !Task.isCancelled, text.isEmpty { bucket.noting = nil }
        }
    }
}

/// A friend's little circle: their cover if there is one, their initial otherwise.
struct ChatHead: View {
    let name: String
    let artwork: String?
    var dimmed = false
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var pulse = false

    private var initial: String { String(name.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased() }
    private var colour: Color {
        let hue = Double(name.unicodeScalars.reduce(7) { ($0 &* 31 &+ Int($1.value)) % 360 }) / 360
        return Color(hue: hue, saturation: 0.55, brightness: 0.75)
    }

    var body: some View {
        ZStack {
            Circle().fill(colour)
            if let art = artwork.flatMap(URL.init(string:)) {
                AsyncImage(url: art) { $0.resizable().scaledToFill() } placeholder: { Color.clear }.clipShape(Circle())
            } else {
                Text(initial).font(.system(size: 14, weight: .bold, design: .rounded))
            }
        }
        .frame(width: 30, height: 30)
        .overlay(alignment: .bottomTrailing) {
            if artwork != nil {
                Text(initial).font(.system(size: 8, weight: .heavy, design: .rounded))
                    .frame(width: 14, height: 14).background(colour, in: Circle())
                    .overlay(Circle().stroke(.black.opacity(0.4), lineWidth: 1)).offset(x: 3, y: 3)
            }
        }
        .overlay(Circle().strokeBorder(.white.opacity(dimmed ? 0.2 : 0.7), lineWidth: 1.5))
        // A slow glow says it's playing right now.
        .background(Circle().fill(.white.opacity(pulse ? 0 : 0.25)).scaleEffect(pulse ? 1.45 : 1))
        .opacity(dimmed ? 0.55 : 1)
        .onAppear {
            guard !still, !dimmed else { return }
            withAnimation(.easeOut(duration: 1.8).repeatForever(autoreverses: false)) { pulse = true }
        }
    }
}

/// Friends who are listening right now, and your own switch for going private.
struct ListeningRow: View {
    @ObservedObject var bucket: Bucket
    @State private var hovered: String?

    private var caption: String {
        if let id = hovered {
            if id == "me" {
                if bucket.goPrivate { return "You're private. Tap to share again." }
                if let t = bucket.myTrack { return "You · \(t.title) — \(t.artist). Tap to go private." }
                return "Sharing when you play something. Tap to go private."
            }
            if let l = bucket.listeningNow.first(where: { $0.id == id }) { return "\(l.name) · \(l.title) — \(l.artist)" }
        }
        let n = bucket.listeningNow.count
        if n > 0 { return n == 1 ? "1 listening now" : "\(n) listening now" }
        return bucket.goPrivate ? "You're private" : "Nobody else is listening"
    }

    var body: some View {
        HStack(spacing: 10) {
            if bucket.sharesHere {
                ZStack {
                    ChatHead(name: "You", artwork: bucket.myTrack?.artwork, dimmed: bucket.goPrivate || bucket.myTrack == nil)
                    if bucket.goPrivate { Image(systemName: "eye.slash.fill").font(.system(size: 12)).shadow(radius: 2) }
                }
                .contentShape(Circle())
                .onTapGesture { bucket.togglePrivate() }
                .onHover { hovered = $0 ? "me" : nil }
                .help(bucket.goPrivate ? "Share what you're listening to again" : "Go private")
            }
            ForEach(bucket.listeningNow) { l in
                ChatHead(name: l.name, artwork: l.artwork)
                    .contentShape(Circle())
                    .onTapGesture { bucket.playListening(l) }
                    .onHover { hovered = $0 ? l.id : nil }
                    .contextMenu {
                        if let song = l.song { Button("Add to \(bucket.room?.name ?? "bucket")") { bucket.add(song.webURL?.absoluteString ?? "") } }
                    }
                    .transition(.scale.combined(with: .opacity))
            }
            Text(caption).font(.system(size: 11)).opacity(0.7).lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 6)
        .frame(height: 34)
        .animation(Motion.quick, value: bucket.listeningNow.map(\.id))
        .accessibilityElement(children: .contain)
    }
}

/// Where a song comes from: a small round badge with a simple mark in the service's colour.
/// Mixes get the same badge; hover shows the full name.
struct SourceChip: View {
    let song: Song
    var body: some View {
        ZStack {
            Circle().fill(song.service.badgeColor)
            mark.foregroundStyle(.white)
        }
        .frame(width: 20, height: 20)
        .overlay(Circle().strokeBorder(.white.opacity(0.28), lineWidth: 0.75))
        .shadow(color: .black.opacity(0.3), radius: 3, y: 1)
        .opacity(0.9)
        .help(song.isMix ? "Mix · \(song.service.label)" : song.service.label)
        .accessibilityLabel(song.isMix ? "Mix on \(song.service.label)" : song.service.label)
    }

    @ViewBuilder private var mark: some View {
        if let logo = Logos.image(for: song.service) {
            Image(nsImage: logo).renderingMode(.template).resizable().scaledToFit()
                .frame(width: 11, height: 11)
        }
    }
}

extension Service {
    var badgeColor: Color {
        switch self {
        case .spotify: Color(red: 0.12, green: 0.72, blue: 0.33)
        case .appleMusic: Color(red: 0.98, green: 0.17, blue: 0.33)
        case .youtube: Color(red: 0.93, green: 0.1, blue: 0.1)
        case .deezer: Color(red: 0.55, green: 0.25, blue: 0.9)
        case .tidal: Color.black
        case .soundcloud: Color(red: 1.0, green: 0.4, blue: 0.0)
        case .mixcloud: Color(red: 0.2, green: 0.45, blue: 0.75)
        case .nts: Color(red: 0.12, green: 0.12, blue: 0.12)
        }
    }
}

/// A ring that drains as the song's seven days run out.
struct TimeRing: View {
    let song: Song
    let now: Date
    @State private var wound = false
    var body: some View {
        HStack(spacing: 5) {
            ZStack {
                Circle().stroke(.white.opacity(0.25), lineWidth: 2)
                Circle().trim(from: 0, to: wound ? song.fractionLeft(at: now) : 0)
                    .stroke(.white, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .foregroundStyle(song.fractionLeft(at: now) < 1.0 / 7 ? Color.orange : Color.white)
            .frame(width: 10, height: 10)
            Text(song.timeLeft(at: now).replacingOccurrences(of: " left", with: ""))
                .font(.system(size: 10, weight: .semibold, design: .rounded))
        }
        .padding(.horizontal, 7).padding(.vertical, 4)
        .background(.ultraThinMaterial, in: Capsule())
        .onAppear { withAnimation(.easeOut(duration: 0.9).delay(0.25)) { wound = true } }
    }
}

/// What a cover turns into under the pointer: its record, lifted out and spinning.
struct RecordReveal: View {
    let song: Song
    let diameter: CGFloat
    let shown: Bool
    let launching: Bool
    /// Raises the disc clear of the caption.
    var rise: CGFloat = 0

    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial).opacity(shown ? 1 : 0)
            Color.black.opacity(shown ? 0.25 : 0)
            if shown {
                // Spins up faster once clicked.
                Vinyl(diameter: diameter, speed: launching ? 420 : 110) { Artwork(song: song) }
                    .overlay {
                        Image(systemName: "play.fill")
                            .font(.system(size: diameter * 0.13, weight: .bold))
                            .shadow(color: .black.opacity(0.6), radius: 5)
                            .opacity(launching ? 0 : 1)
                    }
                    .scaleEffect(launching ? 1.07 : 1)
                    .offset(y: -rise)
                    .shadow(color: .black.opacity(0.5), radius: 14, y: 8)
                    .transition(.modifier(active: Lift(amount: 1), identity: Lift(amount: 0)))
            }
        }
        .allowsHitTesting(false)
    }
}

private struct Lift: ViewModifier {
    let amount: Double
    func body(content: Content) -> some View {
        content.scaleEffect(1 - 0.35 * amount).offset(y: 46 * amount)
            .rotationEffect(.degrees(-50 * amount)).opacity(1 - amount)
    }
}

struct Tile: View {
    let song: Song
    let height: CGFloat
    let large: Bool
    @ObservedObject var bucket: Bucket
    @State private var hovering = false
    @State private var launching = false
    @State private var picking = false

    private var captionHeight: CGFloat { large ? 58 : 44 }
    private var revealed: Bool { hovering || launching }

    var body: some View {
        Button(action: play) {
            Artwork(song: song)
                .scaleEffect(revealed ? 1.12 : 1)
                .frame(height: height)
                .frame(maxWidth: .infinity)
                .overlay {
                    RecordReveal(song: song, diameter: (height - captionHeight) * 0.82,
                                 shown: revealed, launching: launching, rise: captionHeight / 2)
                }
                .overlay(alignment: .bottom) { caption }
                .overlay(alignment: .topTrailing) { TimeRing(song: song, now: bucket.now).padding(8) }
                .overlay(alignment: .topLeading) {
                    HStack(spacing: 5) {
                        SourceChip(song: song)
                        // A quiet hint that there's a note to see on hover.
                        if song.note != nil {
                            Image(systemName: "text.bubble.fill").font(.system(size: 9))
                                .frame(width: 20, height: 20)
                                .background(.black.opacity(0.35), in: Circle())
                                .opacity(revealed ? 0 : 0.85)
                        }
                    }.padding(8)
                }
                .overlay(alignment: .bottomLeading) {
                    if let note = song.note {
                        NoteBubble(text: note, large: large)
                            .padding(.leading, 8).padding(.bottom, captionHeight + 8)
                            .opacity(revealed ? 1 : 0)
                            .scaleEffect(revealed ? 1 : 0.85, anchor: .bottomLeading)
                            .offset(y: revealed ? 0 : 6)
                            .allowsHitTesting(false)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(LinearGradient(colors: [.white.opacity(revealed ? 0.8 : 0.45), .white.opacity(0.08)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
                .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .shadow(color: .black.opacity(0.3), radius: revealed ? 16 : 8, y: revealed ? 9 : 5)
        }
        .buttonStyle(Press())
        .opacity(bucket.isPlayed(song) && !revealed ? 0.7 : 1)
        .onHover { hovering = $0; if !$0 { picking = false } }
        .animation(Motion.move, value: revealed)
        .animation(Motion.quick, value: launching)
        .help(song.note.map { "\(song.title), added by \(song.addedBy): \"\($0)\"" } ?? "\(song.title), added by \(song.addedBy)")
        .accessibilityLabel("Play \(song.title) by \(song.artist)")
        .contextMenu {
            Menu("React") { ForEach(Song.reactionEmoji, id: \.self) { e in Button(e) { bucket.react(to: song, with: e) } } }
            Divider()
            Button("Remove") { bucket.remove(song) }
        }
    }

    private func play() {
        launching = true
        bucket.play(song)
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            launching = false
        }
    }

    private var caption: some View {
        HStack(spacing: 6) {
            if picking {
                ReactionPicker(song: song, bucket: bucket, large: large) { picking = false }
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    Text(song.title).font(.system(size: large ? 17 : 12, weight: .semibold)).lineLimit(1)
                    Text(large ? "\(song.artist) · from \(song.addedBy)" : song.artist)
                        .font(.system(size: large ? 12 : 10.5)).opacity(0.75).lineLimit(1)
                }
                Spacer(minLength: 0)
                ReactionChips(song: song, bucket: bucket, large: large, showAdd: revealed) { picking = true }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, large ? 14 : 10).padding(.vertical, large ? 11 : 8)
        .background(.ultraThinMaterial)
        .animation(Motion.quick, value: picking)
    }
}

/// The reactions on a song, and a way to add yours. Tap a reaction to add or take back your own.
struct ReactionChips: View {
    let song: Song
    @ObservedObject var bucket: Bucket
    let large: Bool
    let showAdd: Bool
    let add: () -> Void

    var body: some View {
        let groups = song.reactionSummary(for: bucket.deviceID)
        HStack(spacing: 4) {
            ForEach(groups.prefix(large ? 4 : 1), id: \.emoji) { g in
                Text(g.count > 1 ? "\(g.emoji) \(g.count)" : g.emoji)
                    .lineLimit(1).fixedSize()
                    .font(.system(size: large ? 12 : 11, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .background(.white.opacity(g.mine ? 0.3 : 0.1), in: Capsule())
                    .overlay(Capsule().stroke(.white.opacity(g.mine ? 0.6 : 0.15), lineWidth: 0.8))
                    .contentShape(Capsule())
                    .onTapGesture { bucket.react(to: song, with: g.emoji) }
                    .help(song.reactions?.filter { $0.emoji == g.emoji }.map(\.name).joined(separator: ", ") ?? "")
            }
            if showAdd {
                Image(systemName: "face.smiling").font(.system(size: large ? 14 : 12))
                    .frame(width: 24, height: 22)
                    .background(.white.opacity(0.12), in: Capsule())
                    .contentShape(Capsule())
                    .onTapGesture(perform: add)
                    .help("React")
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(Motion.quick, value: showAdd)
    }
}

struct ReactionPicker: View {
    let song: Song
    @ObservedObject var bucket: Bucket
    let large: Bool
    let done: () -> Void

    var body: some View {
        HStack(spacing: large ? 10 : 3) {
            ForEach(Song.reactionEmoji, id: \.self) { e in
                Text(e).font(.system(size: large ? 22 : 16))
                    .contentShape(Rectangle())
                    .onTapGesture { bucket.react(to: song, with: e); done() }
            }
            Spacer(minLength: 0)
            Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).opacity(0.6)
                .frame(width: large ? 20 : 16, height: 20).contentShape(Rectangle())
                .onTapGesture(perform: done)
        }
        .transition(.opacity)
    }
}

struct RoundIcon: View {
    let name: String
    var body: some View {
        Image(systemName: name)
            .font(.system(size: 12, weight: .semibold))
            .frame(width: 30, height: 30)
            .background(.white.opacity(0.12), in: Circle())
            .overlay(Circle().stroke(.white.opacity(0.2), lineWidth: 0.8))
            .contentShape(Circle())
    }
}

/// Handles drags over the panel. With several buckets, where you let go picks the bucket.
struct SongDrop: DropDelegate {
    let bucket: Bucket

    private func index(_ info: DropInfo) -> Int? {
        let count = bucket.rooms.count
        guard count > 1 else { return nil }
        return max(0, min(count - 1, Int(info.location.y / (panelSize.height / CGFloat(count)))))
    }
    func dropEntered(info: DropInfo) {
        bucket.dropTargeted = true
        bucket.dropIndex = index(info)
    }
    func dropUpdated(info: DropInfo) -> DropProposal? {
        bucket.dropIndex = index(info)
        return DropProposal(operation: .copy)
    }
    func dropExited(info: DropInfo) {
        bucket.dropTargeted = false
        bucket.dropIndex = nil
    }
    func performDrop(info: DropInfo) -> Bool {
        let target = index(info).map { bucket.rooms[$0].code }
        dropExited(info: info)
        guard let p = info.itemProviders(for: [.url, .plainText])
            .first(where: { $0.canLoadObject(ofClass: NSString.self) }) else { return false }
        _ = p.loadObject(ofClass: NSString.self) { value, _ in
            let text = value as? String ?? ""
            Task { @MainActor in bucket.add(text, to: target) }
        }
        return true
    }
}

struct DropTargets: View {
    @ObservedObject var bucket: Bucket

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(bucket.rooms.enumerated()), id: \.element.code) { i, room in
                let over = bucket.dropIndex == i
                Text(over ? "Drop into \(room.name)" : room.name)
                    .font(.system(size: over ? 20 : 17, weight: .bold, design: .rounded)).lineLimit(1)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.white.opacity(over ? 0.25 : 0.06),
                                in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(.white.opacity(over ? 0.9 : 0.25), style: StrokeStyle(lineWidth: 1.5, dash: over ? [] : [6, 5])))
                    .padding(over ? 2 : 6)
            }
        }
        .animation(Motion.quick, value: bucket.dropIndex)
        .padding(6)
        .background(.black.opacity(0.55))
        .background(.ultraThinMaterial)
    }
}

struct ContentView: View {
    @ObservedObject var bucket: Bucket
    @Namespace private var pill
    @State private var ripple: Int?
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        VStack(spacing: 12) {
            header
            if let update = bucket.update { updateBanner(update.version) }
            if bucket.rooms.count > 1 { switcher }
            if bucket.sharesHere || !bucket.listeningNow.isEmpty { ListeningRow(bucket: bucket) }
            if bucket.songs.isEmpty { empty } else { songs }
            if bucket.noting != nil { NoteBar(bucket: bucket).transition(.move(edge: .bottom).combined(with: .opacity)) }
            if !bucket.status.isEmpty {
                Toast(message: bucket.status)
                    .id(bucket.status)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(Motion.quick, value: bucket.status)
        .animation(Motion.quick, value: bucket.noting)
        // Messages tidy themselves away.
        .task(id: bucket.status) {
            let message = bucket.status
            guard !message.isEmpty, message != "Adding…" else { return }
            try? await Task.sleep(nanoseconds: 4_500_000_000)
            if !Task.isCancelled, bucket.status == message { bucket.status = "" }
        }
        .padding(14)
        .frame(width: panelSize.width, height: panelSize.height)
        .background { backdrop }
        .overlay {
            Group {
                if bucket.dropTargeted && bucket.rooms.count > 1 {
                    DropTargets(bucket: bucket).transition(.opacity.combined(with: .scale(scale: 1.04)))
                }
            }
            .animation(Motion.quick, value: bucket.dropTargeted)
        }
        .onChange(of: bucket.added) { _, n in
            guard !still, bucket.panelVisible else { return }
            ripple = n
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_300_000_000)
                if ripple == n { ripple = nil }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: corner, style: .continuous)
            .stroke(bucket.dropTargeted ? Color.white : Color.white.opacity(0.22),
                    lineWidth: bucket.dropTargeted ? 3 : 1))
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .onDrop(of: [.url, .plainText], delegate: SongDrop(bucket: bucket))
    }

    private func updateBanner(_ version: String) -> some View {
        Button { bucket.installUpdate() } label: {
            HStack(spacing: 8) {
                if bucket.updating {
                    ProgressView().controlSize(.small).scaleEffect(0.8)
                } else {
                    Image(systemName: "arrow.down.circle.fill")
                }
                Text(bucket.updating ? "Updating…" : "Version \(version) is ready")
                Spacer()
                if !bucket.updating { Text("Update").fontWeight(.bold) }
            }
            .font(.system(size: 12, weight: .medium, design: .rounded))
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(Press())
        .disabled(bucket.updating)
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    private var switcher: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(bucket.rooms) { room in
                    let selected = room.code == bucket.current
                    Button { withAnimation(Motion.move) { bucket.select(room.code) } } label: {
                        HStack(spacing: 5) {
                            Text(room.name).lineLimit(1)
                            if bucket.hasNew(room.code) {
                                Circle().fill(Color.orange).frame(width: 7, height: 7)
                                    .accessibilityLabel("new songs")
                            }
                        }
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .foregroundStyle(selected ? Color.black : Color.white)
                        .background {
                            // The white pill slides from one bucket to the next.
                            ZStack {
                                Capsule().fill(.white.opacity(0.12))
                                if selected {
                                    Capsule().fill(.white.opacity(0.92)).matchedGeometryEffect(id: "pill", in: pill)
                                }
                            }
                        }
                        .contentShape(Capsule())
                    }
                    .buttonStyle(Press(scale: 0.93))
                }
            }
        }
    }

    /// The newest cover, heavily blurred, tints the glass.
    private var backdrop: some View {
        ZStack {
            GlassBackground()
            if let song = bucket.songs.first {
                Artwork(song: song)
                    .frame(width: panelSize.width, height: panelSize.height)
                    .blur(radius: 60).saturation(1.6).opacity(0.55)
                    .id(song.id)
                    .transition(.opacity)
            }
            Color.black.opacity(0.28)
        }
        .animation(.easeInOut(duration: 0.8), value: bucket.songs.first?.id)
    }

    private var header: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                Text(bucket.room?.name ?? "Bucket")
                    .font(.system(size: 22, weight: .bold, design: .rounded)).lineLimit(1)
                    .contentTransition(.opacity)
                Text((bucket.unplayedCount > 0 ? "\(bucket.songs.count) floating · \(bucket.unplayedCount) unplayed"
                      : bucket.songs.count == 1 ? "1 song floating" : "\(bucket.songs.count) songs floating")
                     + (bucket.isShared ? (bucket.offline ? " · offline" : (bucket.unplayedCount > 0 ? "" : " · shared")) : ""))
                    .font(.system(size: 11)).opacity(0.65).lineLimit(1)
            }
            Spacer()
            Button { bucket.addNowPlaying() } label: { RoundIcon(name: "waveform") }
                .help("Add what's playing in Spotify or Apple Music")
                .accessibilityLabel("Add the song that's playing")
            Button { bucket.paste() } label: { RoundIcon(name: "plus") }
                .help("Add the copied song link (⌘V)")
            Button { bucket.pinned.toggle() } label: { RoundIcon(name: bucket.pinned ? "pin.fill" : "pin") }
                .help(bucket.pinned ? "Unpin" : "Keep open")
            Button { bucket.openSettings() } label: { RoundIcon(name: "gearshape") }
                .help("Settings")
                .accessibilityLabel("Settings")
        }
        .buttonStyle(Press(scale: 0.88))
        .padding(.horizontal, 4)
    }

    private var songs: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 10) {
                Tile(song: bucket.songs[0], height: 250, large: true, bucket: bucket)
                    .overlay { if let n = ripple { Ripple().id(n) } }
                    .modifier(Surface(order: 0, from: bucket.slide))
                    .id(bucket.songs[0].id)
                    .transition(.song)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                    ForEach(Array(bucket.songs.dropFirst().enumerated()), id: \.element.id) { i, song in
                        Tile(song: song, height: 161, large: false, bucket: bucket)
                            .modifier(Surface(order: i + 1, from: bucket.slide))
                            .transition(.song)
                    }
                }
            }
            .padding(.bottom, 4)
            .padding(.top, 2)
            .animation(Motion.move, value: bucket.songs.map(\.id))
        }
        .id("\(bucket.current ?? "")-\(bucket.opens)")
        .transition(.opacity)
    }

    private var empty: some View {
        VStack(spacing: 12) {
            Vinyl(diameter: 116, speed: bucket.panelVisible ? 40 : 0) {
                LinearGradient(colors: [.pink, .orange], startPoint: .top, endPoint: .bottom)
            }
            .shadow(color: .black.opacity(0.4), radius: 16, y: 10)
            .modifier(Surface(order: 0, from: 0))
            Text("Drop a song in").font(.system(size: 18, weight: .semibold, design: .rounded))
            Text("Drag it here or onto the menu bar icon,\nor copy its link and press ⌘V.\nIt floats away after 7 days.")
                .font(.system(size: 12)).multilineTextAlignment(.center).opacity(0.65)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

func settingsSize(sharing: Bool) -> NSSize { NSSize(width: 340, height: sharing ? 725 : 370) }

struct SettingsView: View {
    @ObservedObject var bucket: Bucket
    let firstRun: Bool
    let done: () -> Void
    @State private var name: String
    @State private var player: Service
    @State private var invite = ""
    @State private var title = ""
    /// Names being edited, by bucket code.
    @State private var drafts: [String: String] = [:]
    @State private var problem = ""
    @State private var busy = false
    @State private var updateNote = ""

    init(bucket: Bucket, firstRun: Bool, done: @escaping () -> Void) {
        self.bucket = bucket
        self.firstRun = firstRun
        self.done = done
        _name = State(initialValue: bucket.name)
        _player = State(initialValue: bucket.player)
    }

    private var trimmed: String { name.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        VStack(spacing: 16) {
            VStack(spacing: 4) {
                Text(firstRun ? "Welcome to Bucket" : "Settings")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                Text(firstRun ? "Songs you love, floating for 7 days." : "How you show up in the bucket.")
                    .font(.system(size: 12)).opacity(0.65)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Your name").font(.system(size: 11, weight: .semibold)).opacity(0.65)
                TextField("Name", text: $name)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .onSubmit(save)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Play songs in").font(.system(size: 11, weight: .semibold)).opacity(0.65)
                Picker("Play songs in", selection: $player) {
                    ForEach(Service.players, id: \.self) { Text($0.playerLabel).tag($0) }
                }
                .pickerStyle(.menu).labelsHidden()
            }
            if LoginItem.available {
                HStack {
                    Text("Open Song Bucket when I log in").font(.system(size: 12))
                    Spacer()
                    Toggle("Open at login", isOn: Binding(get: { bucket.opensAtLogin }, set: { bucket.setLogin($0) }))
                        .labelsHidden().toggleStyle(.switch).controlSize(.small)
                }
                .onAppear { bucket.syncLogin() }
            }
            if bucket.canShare {
                HStack {
                    Text("Tell me when friends add songs").font(.system(size: 12))
                    Spacer()
                    Toggle("Notifications", isOn: $bucket.notify).labelsHidden().toggleStyle(.switch).controlSize(.small)
                }
            }
            if bucket.canShare { sharing }
            Spacer(minLength: 0)
            if !firstRun {
                HStack(spacing: 8) {
                    Text("Version \(Update.currentVersion)")
                    if bucket.update != nil {
                        Button(bucket.updating ? "Updating…" : "Update Now") { bucket.installUpdate() }
                            .disabled(bucket.updating)
                    } else {
                        Button("Check for Updates") {
                            Task { @MainActor in updateNote = await bucket.checkForUpdate(announce: true) }
                        }
                    }
                    Text(updateNote).lineLimit(1)
                    Spacer()
                }
                .font(.system(size: 11)).controlSize(.small)
            }
            HStack {
                if !firstRun {
                    Button("Quit Bucket") { NSApp.terminate(nil) }.buttonStyle(.plain).opacity(0.65)
                }
                Spacer()
                Button(firstRun ? "Get Started" : "Done", action: save)
                    .keyboardShortcut(.defaultAction)
                    .controlSize(.large)
                    .disabled(trimmed.isEmpty)
            }
        }
        .padding(24)
        .padding(.top, 8)
        .frame(width: settingsSize(sharing: bucket.canShare).width, height: settingsSize(sharing: bucket.canShare).height)
        .background { ZStack { GlassBackground(); Color.black.opacity(0.35) }.ignoresSafeArea() }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }

    private var sharing: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Your buckets").font(.system(size: 11, weight: .semibold)).opacity(0.65)
            if !bucket.rooms.isEmpty {
                ScrollView {
                    VStack(spacing: 8) { ForEach(bucket.rooms) { row($0) } }
                }
                .frame(maxHeight: .infinity)
            }
            HStack {
                field("Name a new bucket", text: $title)
                Button("Start") {
                    attempt { try await bucket.startBucket(named: title); title = "" }
                }
                .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            HStack {
                field("Or paste a friend's invite", text: $invite)
                Button("Join") {
                    attempt { try await bucket.join(invite); invite = "" }
                }
                .disabled(invite.isEmpty)
            }
            Text(problem).font(.system(size: 11)).foregroundStyle(.orange).lineLimit(2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .disabled(busy)
    }

    private func row(_ room: Room) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("Bucket name", text: Binding(get: { drafts[room.code] ?? room.name },
                                                   set: { drafts[room.code] = $0 }))
                .textFieldStyle(.plain)
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .onSubmit { applyDraft(room.code) }
            Text(Remote.display(room.code))
                .font(.system(size: 11, design: .rounded)).opacity(0.65).textSelection(.enabled)
                .lineLimit(1).minimumScaleFactor(0.7)
            if bucket.canShare {
                Toggle("Share what I'm listening to", isOn: Binding(get: { bucket.isSharing(room.code) },
                                                                     set: { bucket.setSharing(room.code, $0) }))
                    .toggleStyle(.switch).controlSize(.mini).font(.system(size: 11))
                    .help("Friends in this bucket see the Spotify or Apple Music song you're playing. Nothing is kept afterwards.")
            }
            HStack {
                Button("Copy Invite") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(Remote.invite(to: room.name, code: room.code), forType: .string)
                }
                Button("Leave") { confirmLeave(room) }
            }
            .controlSize(.small)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func applyDraft(_ code: String) {
        if let new = drafts.removeValue(forKey: code) { bucket.rename(code, to: new) }
    }

    private func confirmLeave(_ room: Room) {
        let alert = NSAlert()
        alert.messageText = "Leave \(room.name)?"
        alert.informativeText = "You'll need its invite code to come back."
        alert.addButton(withTitle: "Leave")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn { bucket.leave(room.code) }
    }

    private func field(_ prompt: String, text: Binding<String>) -> some View {
        TextField(prompt, text: text)
            .textFieldStyle(.plain)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func attempt(_ work: @escaping () async throws -> Void) {
        busy = true
        problem = ""
        Task { @MainActor in
            do { try await work() } catch { problem = error.localizedDescription }
            busy = false
        }
    }

    private func save() {
        guard !trimmed.isEmpty else { return }
        bucket.name = trimmed
        bucket.player = player
        drafts.keys.forEach(applyDraft)
        done()
    }
}
