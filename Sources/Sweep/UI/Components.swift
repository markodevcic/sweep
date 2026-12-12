import SwiftUI

// MARK: Surfaces

struct CardStyle: ViewModifier {
    var padding: CGFloat = 16
    var fill: Color = Theme.card
    var radius: CGFloat = 14

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(fill))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Theme.border))
    }
}

extension View {
    func card(padding: CGFloat = 16, fill: Color = Theme.card, radius: CGFloat = 14) -> some View {
        modifier(CardStyle(padding: padding, fill: fill, radius: radius))
    }

    /// Fades and lifts the view in when it appears.
    func rise(_ delay: Double = 0) -> some View { modifier(Rise(delay: delay)) }
}

struct Rise: ViewModifier {
    var delay: Double
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 8)
            .onAppear { withAnimation(.spring(response: 0.55, dampingFraction: 0.85).delay(delay)) { shown = true } }
    }
}

// MARK: Buttons

struct GradientButton: View {
    var title: String
    var symbol: String? = nil
    var trailingSymbol: String? = nil
    var height: CGFloat = 40
    var pulse = false
    var fullWidth = false
    var fontSize: CGFloat = 13
    var radius: CGFloat = 10
    var padding: CGFloat = 18
    var pulseSpread: CGFloat = 10
    var action: () -> Void
    @State private var phase = false
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let symbol { Image(systemName: symbol).font(.system(size: fontSize, weight: .bold)) }
                Text(title).font(Theme.ui(fontSize, .semibold)).lineLimit(1)
                if let trailingSymbol { Image(systemName: trailingSymbol).font(.system(size: fontSize, weight: .bold)) }
            }
            .foregroundStyle(Theme.bg)
            .padding(.horizontal, padding)
            .frame(height: height)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .background {
                ZStack {
                    if pulse {
                        // Ring that grows out of the button and fades, like the design's box-shadow pulse.
                        RoundedRectangle(cornerRadius: radius + (phase ? pulseSpread : 0), style: .continuous)
                            .fill(Theme.mint.opacity(phase ? 0 : 0.45))
                            .padding(phase ? -pulseSpread : 0)
                    }
                    RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Theme.accent)
                }
            }
            .brightness(hover ? 0.06 : 0)
            .shadow(color: pulse ? (phase ? Theme.violet.opacity(0.35) : Theme.mint.opacity(0.25)) : .clear,
                    radius: phase ? 20 : 15, y: 8)
            .scaleEffect(hover ? 1.015 : 1)
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
        .onAppear {
            guard pulse else { return }
            withAnimation(.easeInOut(duration: 1.3).repeatForever(autoreverses: true)) { phase = true }
        }
    }
}

struct GhostButton: View {
    var title: String
    var symbol: String? = nil
    var height: CGFloat = 32
    var fontSize: CGFloat = 12
    var padding: CGFloat = 12
    var radius: CGFloat = 8
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).font(.system(size: fontSize - 1, weight: .semibold)) }
                Text(title).font(Theme.ui(fontSize, .medium)).lineLimit(1)
            }
            .foregroundStyle(Theme.text)
            .padding(.horizontal, padding)
            .frame(height: height)
            .background(RoundedRectangle(cornerRadius: radius).fill(hover ? Theme.cardHi : .clear))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(Color(hex: 0x2A2F42)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

// MARK: Small pieces

struct RiskPill: View {
    var risk: Risk
    var body: some View {
        Text(risk.label)
            .font(Theme.ui(11, .semibold))
            .foregroundStyle(Theme.riskColor(risk))
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Capsule().fill(Theme.riskFill(risk)))
            .help(risk.explanation)
    }
}

struct Chip: View {
    var text: String
    var color: Color = Theme.amber
    var body: some View {
        Text(text)
            .font(Theme.ui(10, .semibold))
            .foregroundStyle(color == Theme.amber ? Color(hex: 0xFFD38A) : color)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 5).fill(color.opacity(0.12)))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(color.opacity(0.3)))
            .lineLimit(1)
    }
}

struct CheckBox: View {
    var on: Bool
    var disabled = false
    var size: CGFloat = 16
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(on ? AnyShapeStyle(Theme.accentDiag) : AnyShapeStyle(Color.clear))
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .strokeBorder(on ? Color.clear : Color(hex: 0x3A3F55), lineWidth: 1.5)
            if on {
                Image(systemName: "checkmark").font(.system(size: size * 0.5, weight: .black)).foregroundStyle(Theme.bg)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .frame(width: size, height: size)
        .opacity(disabled ? 0.35 : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.6), value: on)
    }
}

struct Segmented<T: Hashable>: View {
    var options: [(T, String)]
    @Binding var selection: T
    var fill: Color = Theme.card
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { value, label in
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { selection = value }
                } label: {
                    Text(label)
                        .font(Theme.ui(12, .semibold))
                        .foregroundStyle(selection == value ? Theme.text : Theme.muted)
                        .padding(.horizontal, 12).frame(height: 26)
                        .background {
                            if selection == value {
                                RoundedRectangle(cornerRadius: 6).fill(Color(hex: 0x232838))
                                    .matchedGeometryEffect(id: "seg", in: ns)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 9).fill(fill))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Theme.border))
    }
}

struct GradientSwitch: View {
    @Binding var on: Bool
    var body: some View {
        Button { withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { on.toggle() } } label: {
            ZStack(alignment: on ? .trailing : .leading) {
                Capsule().fill(on ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color(hex: 0x2A2F42)))
                Circle().fill(.white).frame(width: 16, height: 16).padding(3).shadow(color: .black.opacity(0.4), radius: 2, y: 1)
            }
            .frame(width: 38, height: 22)
        }
        .buttonStyle(.plain)
    }
}

struct SectionLabel: View {
    var text: String
    var body: some View {
        Text(text.uppercased()).font(Theme.ui(10, .semibold)).tracking(1).foregroundStyle(Theme.muted)
    }
}

/// The Sweep mark: a rotating gradient ring around a dot.
struct LogoMark: View {
    var size: CGFloat = 26
    var body: some View {
        TimelineView(.animation) { t in
            let angle = t.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 8) / 8 * 360
            ZStack {
                Circle().trim(from: 0, to: 0.74)
                    .stroke(Theme.accentDiag, style: StrokeStyle(lineWidth: size * 0.1, lineCap: .round))
                    .rotationEffect(.degrees(angle))
                    .padding(size * 0.08)
                Circle().fill(Theme.accentDiag).frame(width: size * 0.3, height: size * 0.3)
            }
            .frame(width: size, height: size)
        }
    }
}

// MARK: Disk ring

/// Usage ring from the design: 250-unit SVG scaled to `size`, linear gradient, glow, dotted
/// inner track and two dots orbiting on it.
struct DiskRing: View {
    var usedFraction: Double
    var size: CGFloat = 230
    @State private var shown = 0.0

    var hot: Bool { usedFraction > 0.9 }
    private var k: CGFloat { size / 250 }
    private var gradient: LinearGradient {
        hot ? LinearGradient(stops: [.init(color: Theme.violet, location: 0), .init(color: Theme.amber, location: 0.55), .init(color: Theme.coral, location: 1)],
                             startPoint: .topLeading, endPoint: .bottomTrailing)
            : LinearGradient(stops: [.init(color: Theme.mint, location: 0), .init(color: Theme.violet, location: 0.6), .init(color: Theme.blue, location: 1)],
                             startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    var body: some View {
        let r = 104 * k, w = 16 * k, inner = 84 * k
        ZStack {
            Circle().stroke(Color(hex: 0x1E2231), lineWidth: w).frame(width: r * 2, height: r * 2)
            arc(r, w).blur(radius: 6 * k).opacity(0.55)
            arc(r, w)
            Circle().stroke(Color(hex: 0x1A1E2B), style: StrokeStyle(lineWidth: 1, dash: [2 * k, 6 * k]))
                .frame(width: inner * 2, height: inner * 2)
            TimelineView(.animation) { t in
                let a = t.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 14) / 14 * 360
                ZStack {
                    Circle().fill(hot ? Theme.amber : Theme.mint).frame(width: 6 * k, height: 6 * k).offset(y: -inner)
                    Circle().fill(Theme.violet.opacity(0.8)).frame(width: 4 * k, height: 4 * k).offset(x: inner)
                }
                .rotationEffect(.degrees(a))
            }
        }
        .frame(width: size, height: size)
        .onAppear { withAnimation(.timingCurve(0.16, 1, 0.3, 1, duration: 1.8)) { shown = max(0.01, usedFraction) } }
        .onChange(of: usedFraction) { _, v in withAnimation(.spring(response: 1, dampingFraction: 0.8)) { shown = max(0.01, v) } }
    }

    private func arc(_ r: CGFloat, _ w: CGFloat) -> some View {
        Circle().trim(from: 0, to: shown)
            .stroke(gradient, style: StrokeStyle(lineWidth: w, lineCap: .round))
            .rotationEffect(.degrees(-90))
            .frame(width: r * 2, height: r * 2)
    }
}

struct GrowBar: View {
    var fraction: Double
    var color: Color
    var delay: Double = 0
    var height: CGFloat = 8
    @State private var shown = 0.0

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color(hex: 0x1C2030))
                Capsule().fill(LinearGradient(colors: [color, color.opacity(0.55)], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(height, g.size.width * shown))
            }
        }
        .frame(height: height)
        .onAppear { withAnimation(.timingCurve(0.16, 1, 0.3, 1, duration: 1).delay(delay)) { shown = fraction } }
        .onChange(of: fraction) { _, v in withAnimation(.spring(response: 0.6)) { shown = v } }
    }
}

/// A number that counts up smoothly.
struct CountingBytes: View, Animatable {
    var value: Double
    var font: Font
    var animatableData: Double {
        get { value }
        set { value = newValue }
    }
    var body: some View {
        Text(Fmt.bytes(Int64(value))).font(font).monospacedDigit()
    }
}

struct ScreenHeader<Trailing: View>: View {
    var title: String
    var subtitle: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .center) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(title).font(Theme.display(18, .semibold))
                if !subtitle.isEmpty { Text(subtitle).font(Theme.ui(12)).foregroundStyle(Theme.muted) }
            }
            Spacer()
            trailing
        }
        .padding(.horizontal, 24)
        .frame(height: 56)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
    }
}

/// A dark pill that opens a menu, for the weekly Quick Clean's day and time.
struct PickerPill<Items: View>: View {
    var label: String
    var help: String
    @ViewBuilder var items: Items

    var body: some View {
        Menu { items } label: {
            HStack(spacing: 5) {
                Text(label).font(Theme.ui(12, .semibold)).monospacedDigit()
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.muted)
            }
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 9).frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 7).fill(Theme.field))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color(hex: 0x2A2F42)))
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(help)
    }
}
