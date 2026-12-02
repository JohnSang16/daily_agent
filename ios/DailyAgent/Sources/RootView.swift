import SwiftUI

enum Screen: String, CaseIterable, Identifiable {
    case dashboard, calendar, agent, money, settings
    var id: String { rawValue }
}

struct RootView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("appearance.light") private var light = false
    @State private var screen: Screen = .dashboard
    @State private var adding = false
    @State private var keyboard = false

    private var motion: Animation { reduceMotion ? .easeOut(duration: 0.2) : Theme.spring }

    var body: some View {
        ZStack(alignment: .bottom) {
            Backdrop()
            Group {
                switch screen {
                case .dashboard: DashboardView()
                case .calendar: CalendarView()
                case .agent: AgentView()
                case .money: MoneyView()
                case .settings: SettingsView()
                }
            }
            .transition(.opacity.combined(with: .scale(scale: 0.985)))
            .id(screen)
            if !keyboard { tabBar.transition(.opacity) }  // hidden while typing so it never rides up on the keyboard
        }
        .overlay(alignment: .top) {
            if let t = state.toast {
                WinToast(toast: t).padding(.top, 6)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .onTapGesture { withAnimation(Theme.ease) { state.toast = nil } }
            }
        }
        .sheet(isPresented: $adding) { AddItemSheet(day: screen == .calendar ? (state.calendarDay ?? dayString(Date())) : dayString(Date())).environmentObject(state) }
        .onChange(of: state.configured) { _, ok in if !ok { screen = .settings } }
        .onChange(of: state.jumpTo) { _, s in
            guard let s else { return }
            withAnimation(motion) { screen = s }
            state.jumpTo = nil
        }
        .onChange(of: scenePhase) { _, p in
            if p == .active, state.configured, state.isStale { Task { await state.refresh() } }
            // a new day while the app stayed in memory: the check in opens on the first look, not just a cold launch
            if p == .active, CheckinGate.due, !state.checkinOpen { withAnimation(.easeOut(duration: 0.6)) { state.checkinOpen = true } }
        }
        .onAppear { if !state.configured { screen = .settings } }
        .preferredColorScheme(light ? .light : .dark)
        #if os(iOS)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            withAnimation(.easeOut(duration: 0.15)) { keyboard = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            withAnimation(.easeOut(duration: 0.2)) { keyboard = false }
        }
        #endif
    }

    private var tabBar: some View { TabBar(screen: $screen) { adding = true } }

}

/// Four tabs in one glass capsule with a sliding knob, and quick add in its own glass circle.
struct TabBar: View {
    @Binding var screen: Screen
    let add: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var knob
    private let tabs: [(Screen, String)] = [(.dashboard, "today"), (.calendar, "calendar"), (.agent, "agent"), (.money, "money")]

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 0) {
                ForEach(tabs, id: \.0) { s, name in
                    Button { withAnimation(reduceMotion ? .easeOut(duration: 0.2) : Theme.spring) { screen = s } } label: {
                        VStack(spacing: 3) {
                            TabIcon(name: name).stroke(style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                                .frame(width: 20, height: 20)
                            Text(name).font(.geist(size: 10.5, weight: .medium))
                        }
                        .foregroundStyle(screen == s ? Theme.title : Theme.tertiary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background {
                            if screen == s { Capsule().fill(Theme.tabOn).matchedGeometryEffect(id: "tab", in: knob) }
                        }
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain).accessibilityLabel(name)
                    .accessibilityAddTraits(screen == s ? .isSelected : [])
                }
            }
            .padding(5).frame(height: 60).glass(Capsule())
            Button(action: add) {
                Text("+").font(.geist(size: 28, weight: .light)).foregroundStyle(Theme.title)
                    .frame(width: 60, height: 60).glass(Circle())
            }
            .buttonStyle(PressStyle()).accessibilityLabel("quick add")
        }
        .padding(.horizontal, 16).padding(.bottom, 2)
        .sensoryFeedback(.selection, trigger: screen)
    }
}

/// The four tab icons, drawn on a 24 point grid like the preview's line icons.
struct TabIcon: Shape {
    let name: String
    func path(in r: CGRect) -> Path {
        var p = Path()
        switch name {
        case "today":
            for (x, y) in [(4.0, 4.0), (13, 4), (4, 13), (13, 13)] {
                p.addRoundedRect(in: CGRect(x: x, y: y, width: 7, height: 7), cornerSize: CGSize(width: 2, height: 2))
            }
        case "calendar":
            p.addRoundedRect(in: CGRect(x: 4, y: 5, width: 16, height: 15), cornerSize: CGSize(width: 3, height: 3))
            p.move(to: CGPoint(x: 4, y: 10)); p.addLine(to: CGPoint(x: 20, y: 10))
            p.move(to: CGPoint(x: 9, y: 3)); p.addLine(to: CGPoint(x: 9, y: 7))
            p.move(to: CGPoint(x: 15, y: 3)); p.addLine(to: CGPoint(x: 15, y: 7))
        case "agent":
            p.addLines([CGPoint(x: 12, y: 3), CGPoint(x: 14.2, y: 8.8), CGPoint(x: 20, y: 11), CGPoint(x: 14.2, y: 13.2),
                        CGPoint(x: 12, y: 19), CGPoint(x: 9.8, y: 13.2), CGPoint(x: 4, y: 11), CGPoint(x: 9.8, y: 8.8)])
            p.closeSubpath()
        default:
            for (x, top) in [(5.0, 11.0), (10, 6), (15, 14), (20, 9)] {
                p.move(to: CGPoint(x: x, y: 19)); p.addLine(to: CGPoint(x: x, y: top))
            }
        }
        return p.applying(CGAffineTransform(scaleX: r.width / 24, y: r.height / 24))
    }
}

/// Self talk after a win, in glass at the top: the line, then one identity line under it.
struct WinToast: View {
    let toast: Toast
    var body: some View {
        VStack(spacing: 3) {
            Text(toast.title).font(.geist(size: 15, weight: .medium)).foregroundStyle(Theme.title)
            if let l = toast.line { Text(l).font(.geist(size: 13)).foregroundStyle(Theme.secondary) }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 22).padding(.vertical, 12)
        .glass(Capsule())
        .shadow(color: .black.opacity(0.4), radius: 20, y: 8)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isStaticText)
    }
}
