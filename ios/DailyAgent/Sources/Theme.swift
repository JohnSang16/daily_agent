import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// The tokens from the approved redesign preview (specs/21): black and white cards on black,
/// or white cards on a soft gray in light mode, Geist type, and one orange for what is at risk.
enum Theme {
    static let bg = pair(hex(0x000000), hex(0xf2f2f7))
    static let card = pair(hex(0x0d0d0d), hex(0xffffff))
    static let card2 = pair(hex(0x1a1a1a), hex(0xececf0))
    static let hair = pair(.white.opacity(0.09), .black.opacity(0.07))
    static let title = pair(.white, .black)  // t1
    static let secondary = pair(hex(0xc2c2c2), hex(0x45454a))  // t2
    static let tertiary = pair(hex(0x9e9e9e), hex(0x6a6a70))  // t3
    static let accent = pair(hex(0xff6b1f), hex(0xc2410c))  // only for what is at risk, over, or needs you
    static let act = pair(.white, .black)  // the main button fill
    static let actInk = pair(.black, .white)  // text on `act`
    static let actInkSoft = pair(.black.opacity(0.6), .white.opacity(0.7))
    static let goal = pair(hex(0xe6e6e6), hex(0x2c2c2e))
    static let goal2 = pair(hex(0xb0b0b0), hex(0x636366))
    static let goal3 = pair(hex(0x7c7c7c), hex(0xa2a2a8))
    static let track = pair(.white.opacity(0.14), .black.opacity(0.1))
    static let glassFill = pair(Color(red: 40 / 255, green: 40 / 255, blue: 44 / 255).opacity(0.6), .white.opacity(0.72))
    static let glassEdge = pair(.white.opacity(0.16), .black.opacity(0.08))
    static let glassHi = pair(.white.opacity(0.16), .white.opacity(0.9))
    static let tabOn = pair(.white.opacity(0.12), .black.opacity(0.06))
    static let shadow = pair(.clear, .black.opacity(0.05))

    // older names, kept so the sheets read the same tokens
    static let body = title
    static let surface = card
    static let raised = card2
    static let line = hair
    static let ink = act
    static let paper = actInk
    static let toggle = pair(hex(0x9e9e9e), hex(0x6a6a70))  // switch track: the iOS knob is white

    /// A gray given by its dark mode value, mirrored in light mode.
    static func gray(_ dark: Double) -> Color { pair(Color(white: dark), Color(white: 1 - dark)) }

    static func hex(_ v: UInt32) -> Color {
        Color(red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255)
    }

    static func pair(_ dark: Color, _ light: Color) -> Color {
        #if os(iOS)
        let d = UIColor(dark), l = UIColor(light)
        return Color(UIColor { $0.userInterfaceStyle == .light ? l : d })
        #else
        let d = NSColor(dark), l = NSColor(light)
        return Color(NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .aqua ? l : d })
        #endif
    }

    static let ease = Animation.easeOut(duration: 0.38)
    static let spring = Animation.spring(response: 0.46, dampingFraction: 0.82)  // sheets, selection
    static let snap = Animation.spring(response: 0.3, dampingFraction: 0.72)  // presses
}

extension Font {
    /// Geist everywhere (bundled variable font), weights top out at medium.
    static func geist(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .custom("Geist", size: size).weight(weight)
    }
}

// MARK: surfaces

extension View {
    /// Frosted glass: blur, a translucent fill, a hairline edge and a thin top highlight.
    func glass<S: InsettableShape>(_ shape: S) -> some View {
        self.background {
            shape.fill(.ultraThinMaterial).overlay(shape.fill(Theme.glassFill))
                .overlay(shape.strokeBorder(Theme.glassEdge, lineWidth: 0.5))
                .overlay(shape.inset(by: 0.5).stroke(LinearGradient(colors: [Theme.glassHi, .clear], startPoint: .top, endPoint: .center), lineWidth: 0.6))
                .shadow(color: .black.opacity(0.18), radius: 15, y: 10)
        }
    }

    /// The card every section sits in: 22 radius, hairline edge, soft shadow in light mode.
    func card(spacing: CGFloat = 10, padding: EdgeInsets = EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16)) -> some View {
        self.padding(padding).frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.card)
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Theme.hair, lineWidth: 0.5))
                    .shadow(color: Theme.shadow, radius: 9, y: 4)
            }
    }

    /// Fades and rises in, one after another. Plain fade when Reduce Motion is on.
    func reveal(_ index: Int = 0) -> some View { modifier(Reveal(index: index)) }
}

struct Reveal: ViewModifier {
    let index: Int
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 12)
            .onAppear {
                withAnimation((reduceMotion ? Animation.easeOut(duration: 0.2) : Theme.spring).delay(reduceMotion ? 0 : Double(index) * 0.05)) {
                    shown = true
                }
            }
    }
}

/// Springy press: shrinks a little under the finger, bounces back on release.
struct PressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.965 : 1)
            .animation(Theme.snap, value: configuration.isPressed)
    }
}

/// The screen title: 34 light, tight tracking.
struct BigTitle: View {
    let text: String
    var body: some View {
        Text(text).font(.geist(size: 34, weight: .light)).tracking(-1.2).foregroundStyle(Theme.title)
            .lineLimit(1).contentTransition(.opacity)
            .padding(.vertical, -3)  // the preview sets this title at a 1.05 line height
    }
}

/// Title on the left with an optional line under it, round buttons on the right, bottoms aligned.
struct ScreenHeader<Under: View, Trailing: View>: View {
    let title: String
    /// Long press on the title, Today uses it for settings so the header matches the preview.
    var hold: (() -> Void)? = nil
    @ViewBuilder var under: Under
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 8) {
                BigTitle(text: title)
                    .onLongPressGesture { hold?() }
                    .accessibilityActions { if let hold { Button("settings", action: hold) } }
                under
            }
            Spacer(minLength: 8)
            HStack(spacing: 8) { trailing }
        }
        .padding(.horizontal, 2)
    }
}

/// A 34 point round button on a card: the sun, moon, sunrise and chats buttons in every header.
struct RoundButton: View {
    let icon: String
    var tint: Color = Theme.title
    var edge: Color = Theme.hair
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 15, weight: .light)).foregroundStyle(tint)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 34, height: 34)
                .background(Circle().fill(Theme.card)).overlay(Circle().strokeBorder(edge, lineWidth: 0.5))
                .shadow(color: Theme.shadow, radius: 9, y: 4)
                .contentShape(Rectangle().inset(by: -5))  // a 44 point target without moving the 34 point circle
        }
        .buttonStyle(PressStyle()).accessibilityLabel(label)
    }
}

/// Light or dark, remembered on the phone. Sits in every screen's header.
struct ThemeToggle: View {
    @AppStorage("appearance.light") private var light = false
    var body: some View {
        RoundButton(icon: light ? "moon" : "sun.max", label: light ? "switch to dark mode" : "switch to light mode") {
            withAnimation(.easeOut(duration: 0.35)) { light.toggle() }
        }
    }
}

/// Small rounded label: 13 medium on a card.
struct Chip: View {
    let text: String
    var body: some View {
        Text(text).font(.geist(size: 13, weight: .medium)).foregroundStyle(Theme.title).lineLimit(1)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Capsule().fill(Theme.card)).overlay(Capsule().strokeBorder(Theme.hair, lineWidth: 0.5))
            .shadow(color: Theme.shadow, radius: 9, y: 4)
    }
}

/// Segmented switch: a card colored knob slides over a card2 track.
struct Segmented: View {
    let options: [String]
    @Binding var selection: Int
    @Namespace private var knob

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(options.enumerated()), id: \.offset) { i, o in
                Button { withAnimation(Theme.spring) { selection = i } } label: {
                    Text(o).font(.geist(size: 13, weight: .medium))
                        .foregroundStyle(selection == i ? Theme.title : Theme.secondary)
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .background {
                            if selection == i {
                                Capsule().fill(Theme.card).shadow(color: Theme.shadow, radius: 9, y: 4)
                                    .matchedGeometryEffect(id: "knob", in: knob)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == i ? .isSelected : [])
            }
        }
        .padding(3).background(Capsule().fill(Theme.card2))
        .sensoryFeedback(.selection, trigger: selection)
    }
}

/// The two button looks: `primary` is the solid fill, the other sits on card2.
struct PillButton: View {
    let label: String
    var primary = false
    var enabled = true
    var wide = false
    var feedback: SensoryFeedback = .impact(weight: .light)
    let action: () -> Void
    @State private var taps = 0
    var body: some View {
        Button { taps += 1; action() } label: {
            Text(label).font(.geist(size: 16, weight: .medium)).lineLimit(1)
                .padding(.horizontal, 22).frame(maxWidth: wide ? .infinity : nil, minHeight: 44)
                .foregroundStyle(primary ? Theme.actInk : Theme.title)
                .background(Capsule().fill(primary ? Theme.act : Theme.card2))
        }
        .buttonStyle(PressStyle())
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
        .animation(Theme.ease, value: enabled)
        .sensoryFeedback(feedback, trigger: taps)
    }
}

/// A thin ring: track, then the filled share, with an optional label and caption in the middle.
struct Ring: View {
    let size: CGFloat
    let stroke: CGFloat
    let fraction: Double
    var color: Color = Theme.act
    var label: String?
    var caption: String?
    var labelSize: CGFloat = 12
    @State private var shown = false

    var body: some View {
        ZStack {
            Circle().inset(by: stroke / 2 + 1).stroke(Theme.track, lineWidth: stroke)
            Circle().inset(by: stroke / 2 + 1).trim(from: 0, to: shown ? min(max(fraction, 0), 1) : 0)
                .stroke(color, style: StrokeStyle(lineWidth: stroke, lineCap: .round))
                .rotationEffect(.degrees(-90)).opacity(fraction > 0 ? 1 : 0)
            VStack(spacing: 1) {
                if let label { Text(label).font(.geist(size: labelSize, weight: .medium)).monospacedDigit().foregroundStyle(Theme.title) }
                if let caption { Text(caption).font(.geist(size: 10.5)).foregroundStyle(Theme.secondary) }
            }
        }
        .frame(width: size, height: size)
        .animation(.easeOut(duration: 1), value: fraction)
        .onAppear { withAnimation(.easeOut(duration: 1).delay(0.1)) { shown = true } }
    }
}

/// The page behind every screen.
struct Backdrop: View {
    var body: some View { Theme.bg.ignoresSafeArea() }
}

/// A small "first" tag, outlined, beside the top priority.
struct FirstTag: View {
    var body: some View {
        Text("first").font(.geist(size: 11)).foregroundStyle(Theme.secondary)
            .padding(.horizontal, 7).padding(.vertical, 2).overlay(Capsule().stroke(Theme.tertiary, lineWidth: 0.8))
    }
}

/// A sheet title: 22 medium, the one place besides the big titles that is not lowercase.
func sheetTitle(_ s: String) -> some View {
    Text(s).font(.geist(size: 22, weight: .medium)).tracking(-0.44).foregroundStyle(Theme.title)
}

extension View {
    /// Every sheet shares one look: frosted, rounded, with a grabber.
    func sheetChrome(_ detents: Set<PresentationDetent> = [.medium, .large]) -> some View {
        self.presentationBackground(.regularMaterial).presentationDetents(detents)
            .presentationCornerRadius(34).presentationDragIndicator(.visible)
    }

    /// Shared page layout: 16 point gutters, 8 between cards, room over the tab bar.
    func page() -> some View {
        self.padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 110)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A card's label: 13 medium, t2.
func sectionLabel(_ s: String) -> some View {
    Text(s).font(.geist(size: 13, weight: .medium)).foregroundStyle(Theme.secondary)
}

/// A card's top row: the label on the left, a caption on the right.
func cardHead(_ label: String, _ right: String = "") -> some View {
    HStack {
        sectionLabel(label)
        Spacer()
        Text(right).font(.geist(size: 12)).monospacedDigit().foregroundStyle(Theme.tertiary)
    }
    .frame(minHeight: 26)
}

/// The 38 point rounded tile a list row starts with: a brand mark when we have one, else the category symbol.
struct Tile: View {
    var merchant: String = ""
    var logo: String? = nil
    var symbol: String
    var body: some View {
        Group {
            if let l = logo, l.hasPrefix("https://"), let u = URL(string: l) {
                // Plaid's merchant logo, the drawn icon while it loads or if it fails
                AsyncImage(url: u) { img in
                    img.resizable().scaledToFill()
                } placeholder: { fallback }
                .frame(width: 38, height: 38).clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            } else {
                fallback
            }
        }
        .frame(width: 38, height: 38)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Theme.card2))
        .accessibilityHidden(true)
    }

    @ViewBuilder private var fallback: some View {
        Group {
            if let b = brandMark(merchant) {
                Image(b).resizable().scaledToFit().frame(width: 21, height: 21)
            } else if symbol.hasPrefix("line.") {
                LineIcon(name: String(symbol.dropFirst(5)))
                    .stroke(Theme.title, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)).frame(width: 19, height: 19)
            } else {
                Image(systemName: symbol).font(.system(size: 15, weight: .light)).foregroundStyle(Theme.title)
            }
        }
        .frame(width: 38, height: 38)
    }
}

/// A row inside a list card: 58 tall, with a hairline above it that starts after the tile.
struct ListRow<Content: View>: View {
    var first = false
    var inset: CGFloat = 50
    @ViewBuilder var content: Content
    var body: some View {
        HStack(spacing: 12) { content }
            .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
            .overlay(alignment: .top) {
                if !first { Rectangle().fill(Theme.hair).frame(height: 0.5).padding(.leading, inset) }
            }
    }
}

/// The preview's thin line icons for categories and goals, on a 24 point grid.
struct LineIcon: Shape {
    let name: String
    func path(in r: CGRect) -> Path {
        var p = Path()
        func m(_ x: CGFloat, _ y: CGFloat) { p.move(to: CGPoint(x: x, y: y)) }
        func l(_ x: CGFloat, _ y: CGFloat) { p.addLine(to: CGPoint(x: x, y: y)) }
        switch name {
        case "food":
            m(7, 3); l(7, 11); m(5, 3); l(5, 8)
            p.addArc(center: CGPoint(x: 7, y: 8), radius: 2, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: true)
            l(9, 3); m(7, 11); l(7, 21)
            m(17, 3); p.addCurve(to: CGPoint(x: 14, y: 8), control1: CGPoint(x: 15, y: 3), control2: CGPoint(x: 14, y: 5))
            p.addCurve(to: CGPoint(x: 17, y: 12), control1: CGPoint(x: 14, y: 11), control2: CGPoint(x: 15, y: 12)); l(17, 21)
        case "bag":
            m(6, 8); l(18, 8); l(17, 20); l(7, 20); p.closeSubpath()
            m(9, 8); p.addArc(center: CGPoint(x: 12, y: 8), radius: 3, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
        case "transport":
            p.addRoundedRect(in: CGRect(x: 5, y: 4, width: 14, height: 13), cornerSize: CGSize(width: 3, height: 3))
            m(5, 11); l(19, 11); m(8, 20); l(9, 17); m(16, 20); l(15, 17)
        case "income":
            m(12, 4); l(12, 15); m(7, 10); l(12, 15); l(17, 10); m(5, 20); l(19, 20)
        case "roth":
            m(4, 18); l(9, 13); l(13, 16); l(20, 8); m(15, 8); l(20, 8); l(20, 13)
        case "plane":
            m(3, 13); l(21, 5); l(15, 21); l(12, 14); p.closeSubpath()
        case "shield":
            m(12, 3); l(19, 6); l(19, 12)
            p.addCurve(to: CGPoint(x: 12, y: 21), control1: CGPoint(x: 19, y: 16), control2: CGPoint(x: 16, y: 19))
            p.addCurve(to: CGPoint(x: 5, y: 12), control1: CGPoint(x: 8, y: 19), control2: CGPoint(x: 5, y: 16))
            l(5, 6); p.closeSubpath()
        case "fun":
            p.addEllipse(in: CGRect(x: 4, y: 4, width: 16, height: 16))
            m(9, 15); p.addQuadCurve(to: CGPoint(x: 15, y: 15), control: CGPoint(x: 12, y: 17))
            p.addEllipse(in: CGRect(x: 8.6, y: 9.6, width: 0.8, height: 0.8)); p.addEllipse(in: CGRect(x: 14.6, y: 9.6, width: 0.8, height: 0.8))
        default:
            p.addEllipse(in: CGRect(x: 5, y: 5, width: 14, height: 14))
        }
        return p.applying(CGAffineTransform(scaleX: r.width / 24, y: r.height / 24))
    }
}
