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

    private var motion: Animation { reduceMotion ? .easeOut(duration: 0.2) : Theme.spring }
    private let tabs: [(Screen, String, String)] = [
        (.dashboard, "today", "sun.max"), (.calendar, "calendar", "calendar"),
        (.agent, "agent", "sparkle"), (.money, "money", "creditcard"),
    ]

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
            tabBar
        }
        .overlay(alignment: .top) {
            if let t = state.toast {
                WinToast(toast: t).padding(.top, 6)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .onTapGesture { withAnimation(Theme.ease) { state.toast = nil } }
            }
        }
        .sheet(isPresented: $adding) { AddItemSheet(day: weekDays(from: Date())[0]).environmentObject(state) }
        .sensoryFeedback(.selection, trigger: screen)
        .onChange(of: state.configured) { _, ok in if !ok { screen = .settings } }
        .onChange(of: state.jumpTo) { _, s in
            guard let s else { return }
            withAnimation(motion) { screen = s }
            state.jumpTo = nil
        }
        .onChange(of: scenePhase) { _, p in
            if p == .active, state.configured, state.isStale { Task { await state.refresh() } }
        }
        .onAppear { if !state.configured { screen = .settings } }
        .preferredColorScheme(light ? .light : .dark)
    }

    /// Four tabs in one glass capsule, and quick add on its own beside them.
    private var tabBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 0) {
                ForEach(tabs, id: \.0) { s, name, icon in
                    Button { withAnimation(motion) { screen = s } } label: {
                        VStack(spacing: 3) {
                            Image(systemName: icon).font(.system(size: 17, weight: screen == s ? .medium : .light))
                            Text(name).font(.system(size: 10.5))
                        }
                        .foregroundStyle(screen == s ? Theme.title : Theme.tertiary)
                        .frame(maxWidth: .infinity, minHeight: 52).contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle()).accessibilityLabel(name)
                    .accessibilityAddTraits(screen == s ? .isSelected : [])
                }
            }
            .padding(.horizontal, 6).glass(Capsule())
            Button { adding = true } label: {
                Image(systemName: "plus").font(.system(size: 19, weight: .regular)).foregroundStyle(Theme.title)
                    .frame(width: 56, height: 56).glass(Circle())
            }
            .buttonStyle(PressStyle()).accessibilityLabel("quick add")
        }
        .padding(.horizontal, 16).padding(.bottom, 4)
    }
}

/// Self talk after a win, in glass at the top: the line, then one identity line under it.
struct WinToast: View {
    let toast: Toast
    var body: some View {
        VStack(spacing: 3) {
            Text(toast.title).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.title)
            if let l = toast.line { Text(l).font(.system(size: 13)).foregroundStyle(Theme.secondary) }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 22).padding(.vertical, 12)
        .glass(Capsule())
        .shadow(color: .black.opacity(0.4), radius: 20, y: 8)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isStaticText)
    }
}
