import SwiftUI

/// One rhythm for the whole app: things glide and settle, nothing wobbles.
enum Motion {
    static let move = Animation.spring(response: 0.46, dampingFraction: 0.84)
    static let quick = Animation.spring(response: 0.28, dampingFraction: 0.86)
    static let stagger = 0.05
}

struct Press: ButtonStyle {
    var scale: CGFloat = 0.96
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(Motion.quick, value: configuration.isPressed)
    }
}

/// A vinyl record. The disc turns; the light on it stays put, as it would on a real one.
struct Vinyl<Label: View>: View {
    let diameter: CGFloat
    /// Degrees per second; zero holds it still.
    let speed: Double
    @ViewBuilder let label: Label
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        ZStack {
            TimelineView(.animation(paused: speed == 0 || still)) { context in
                ZStack {
                    Circle().fill(Color(white: 0.06))
                    ForEach([0.94, 0.86, 0.78, 0.70, 0.62, 0.54], id: \.self) {
                        Circle().stroke(.white.opacity(0.07), lineWidth: 0.8).scaleEffect($0)
                    }
                    label.frame(width: diameter * 0.46, height: diameter * 0.46).clipShape(Circle())
                }
                .rotationEffect(.degrees(still ? 0 : (context.date.timeIntervalSinceReferenceDate * speed)
                    .truncatingRemainder(dividingBy: 360)))
            }
            Circle()
                .fill(AngularGradient(colors: [.clear, .white.opacity(0.16), .clear, .clear, .white.opacity(0.1), .clear, .clear],
                                      center: .center, angle: .degrees(-30)))
            Circle().fill(Color(white: 0.85)).frame(width: diameter * 0.045, height: diameter * 0.045)
        }
        .frame(width: diameter, height: diameter)
        .overlay(Circle().stroke(.white.opacity(0.18), lineWidth: 0.8))
    }
}

/// Pieces surface one after another, from below when opening and from the side when switching.
struct Surface: ViewModifier {
    let order: Int
    let from: CGFloat
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var still

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(x: shown || still ? 0 : from * 36, y: shown || still || from != 0 ? 0 : 22)
            .scaleEffect(shown || still ? 1 : 0.95)
            .blur(radius: shown || still ? 0 : 8)
            .onAppear {
                withAnimation(Motion.move.delay(Double(min(order, 8)) * Motion.stagger)) { shown = true }
            }
    }
}

private struct Haze: ViewModifier {
    let amount: Double
    let lift: CGFloat
    let scale: CGFloat
    func body(content: Content) -> some View {
        content.scaleEffect(1 + scale * amount).offset(y: lift * amount).blur(radius: 14 * amount).opacity(1 - amount)
    }
}

extension AnyTransition {
    /// A new song comes down into focus; a leaving one evaporates upwards.
    static var song: AnyTransition {
        .asymmetric(insertion: .modifier(active: Haze(amount: 1, lift: -34, scale: 0.07),
                                         identity: Haze(amount: 0, lift: -34, scale: 0.07)),
                    removal: .modifier(active: Haze(amount: 1, lift: -26, scale: -0.08),
                                       identity: Haze(amount: 0, lift: -26, scale: -0.08)))
    }
}

/// Two outlines spreading from a cover, like something dropped in water.
struct Ripple: View {
    @State private var out = false

    var body: some View {
        ZStack {
            ForEach(0..<2, id: \.self) { i in
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(.white, lineWidth: out ? 0.5 : 2.5)
                    .scaleEffect(out ? 1.12 : 1)
                    .opacity(out ? 0 : 0.8)
                    .animation(.easeOut(duration: 0.9).delay(Double(i) * 0.18), value: out)
            }
        }
        .allowsHitTesting(false)
        .onAppear { out = true }
    }
}

private struct Tick: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX + r.width * 0.12, y: r.midY + r.height * 0.05))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.4, y: r.maxY - r.height * 0.2))
        p.addLine(to: CGPoint(x: r.maxX - r.width * 0.1, y: r.minY + r.height * 0.22))
        return p
    }
}

/// The message pill: a spinner while adding, then a tick that draws itself.
struct Toast: View {
    let message: String
    @State private var drawn = false

    var body: some View {
        HStack(spacing: 7) {
            if message == "Adding…" {
                ProgressView().controlSize(.small).scaleEffect(0.8).frame(width: 12, height: 12)
            } else if message.hasPrefix("Added") {
                Tick().trim(from: 0, to: drawn ? 1 : 0)
                    .stroke(Color.mint, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                    .frame(width: 12, height: 12)
                    .onAppear { withAnimation(.easeOut(duration: 0.35).delay(0.1)) { drawn = true } }
            }
            Text(message).multilineTextAlignment(.center).lineLimit(3)
        }
        .font(.system(size: 11, weight: .medium))
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(.white.opacity(0.18), lineWidth: 0.8))
    }
}
