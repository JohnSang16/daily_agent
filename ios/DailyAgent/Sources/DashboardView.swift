import SwiftUI

struct DashboardView: View {
    @EnvironmentObject var state: AppState
    @State private var picked: RankedTask?
    @State private var eodForced = false
    @State private var outcomes = false

    private var title: String {
        let d = DateFormatter(); d.locale = Locale(identifier: "en_US_POSIX"); d.dateFormat = "EEEE"
        return d.string(from: Date())
    }

    var body: some View {
        GeometryReader { g in
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                ScreenHeader(title: title, hold: { state.jumpTo = .settings }) {
                    StreakChip(days: CheckinGate.streak)
                } trailing: {
                    RoundButton(icon: "sunrise", tint: CheckinGate.due ? Theme.title : Theme.accent,
                                edge: CheckinGate.due ? Theme.hair : Theme.accent.opacity(0.45), label: "morning check in") {
                        withAnimation(.easeOut(duration: 0.6)) { state.checkinOpen = true }
                    }
                    ThemeToggle()
                }
                .reveal(0)
                WeekStrip().padding(.top, 4).reveal(1)
                if checkinDue(Date(), answered: state.checkin?.today.didTop != nil), state.checkin != nil {
                    CheckinCard(topTitle: state.today?.ranked.first?.title).reveal(2)
                }
                if let t = state.today, let first = t.ranked.first {
                    HeroCard(task: first, block: t.topTask?.id == first.id ? t.topTask?.suggestedBlock : nil,
                             ifThen: state.checkin?.today.ifThen) { picked = first }.reveal(2)
                } else {
                    Text(state.today == nil ? state.waitingText : "nothing due. a good day for deep work.")
                        .font(.geist(size: 13)).foregroundStyle(Theme.secondary).card().reveal(2)
                }
                plan.reveal(3)
                HStack(alignment: .top, spacing: 8) {
                    RepsCard()
                    NeedleCard { outcomes = true }
                }
                .fixedSize(horizontal: false, vertical: true).reveal(4)
                eodSection.reveal(5)
                Spacer(minLength: 4)
                footer.reveal(6)
            }
            // fill the screen: the footer sits just over the tab bar, never floating mid page
            .frame(minHeight: max(g.size.height - 114, 0), alignment: .top)
            .page()
            .animation(Theme.spring, value: state.today)
            .animation(Theme.spring, value: state.checkin)
            .animation(Theme.spring, value: eodForced)
        }
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await state.refresh() }
        }
        .task { if state.isStale { await state.refresh() } }
        .task { await state.loadMoneyGoals() }
        .sheet(item: $picked) { t in TaskSheet(task: t).environmentObject(state) }
        .sheet(isPresented: $outcomes) { OutcomesSheet().environmentObject(state) }
    }

    /// Pops open by itself from 9 pm until answered. Before that, a quiet manual trigger.
    @ViewBuilder
    private var eodSection: some View {
        if let e = state.eod, !e.answered {
            if checkinDue(Date(), answered: false) || eodForced { EodCard(eod: e) }
        }
    }

    /// The plan from the vault: four rows, then "+n more".
    private var plan: some View {
        let items = state.digest?.plan?.items ?? []
        return VStack(alignment: .leading, spacing: 2) {
            cardHead("today's plan", items.isEmpty ? "" : "\(items.filter(\.done).count) of \(items.count)").padding(.bottom, 2)
            if items.isEmpty {
                Text(state.digest?.plan?.logged == false ? "no plan logged, what's the schedule today?" : state.waitingText)
                    .font(.geist(size: 13)).foregroundStyle(Theme.secondary).padding(.vertical, 6)
            }
            ForEach(Array(items.prefix(4).enumerated()), id: \.offset) { i, item in
                HStack(spacing: 12) {
                    ZStack {
                        Circle().strokeBorder(item.done ? Theme.act : Theme.tertiary, lineWidth: 1.2)
                            .background(Circle().fill(item.done ? Theme.act : .clear))
                        if item.done { Text("✓").font(.geist(size: 11)).foregroundStyle(Theme.actInk) }
                    }
                    .frame(width: 20, height: 20).frame(width: 22)
                    Text(item.text).font(.geist(size: 15.5)).lineLimit(1)
                        .foregroundStyle(item.done ? Theme.tertiary : Theme.title)
                        .strikethrough(item.done, color: Theme.tertiary)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 36)
                .overlay(alignment: .top) { if i > 0 { Rectangle().fill(Theme.hair).frame(height: 0.5) } }
                .accessibilityElement(children: .combine).accessibilityValue(item.done ? "done" : "not done")
            }
            if items.count > 4 {
                Text("+\(items.count - 4) more").font(.geist(size: 12)).foregroundStyle(Theme.tertiary).padding(.leading, 34).padding(.vertical, 2)
            }
        }
        .card(padding: EdgeInsets(top: 14, leading: 16, bottom: 8, trailing: 16))
    }

    /// One quiet line: log today, sync issues (opens settings), and when it last updated.
    private var footer: some View {
        let showLog = state.eod.map { !$0.answered } == true && !eodForced && !checkinDue(Date(), answered: false)
        let issues = state.syncLines.count
        return VStack(spacing: 2) {
            HStack(spacing: 6) {
                if showLog {
                    Button("log today") { withAnimation(Theme.spring) { eodForced = true } }.foregroundStyle(Theme.secondary)
                    Text("·")
                }
                if issues > 0 {
                    Button("\(issues) sync \(issues == 1 ? "issue" : "issues")") { state.jumpTo = .settings }.foregroundStyle(Theme.accent)
                    Text("·")
                }
                if let at = state.lastUpdated { Text((state.offline ? "offline, " : "updated ") + timeText(at)) }
            }
            .buttonStyle(.plain)
            if let p = state.problem, state.today != nil { Text(p).lineLimit(1) }
        }
        .font(.geist(size: 12)).foregroundStyle(Theme.tertiary)
        .frame(maxWidth: .infinity, minHeight: 32)
    }

    private func timeText(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = Calendar.current.isDateInToday(d) ? "h:mm a" : "MMM d, h:mm a"
        return f.string(from: d).lowercased()
    }
}

/// This week, Monday first: each day's ring fills with the share of reps done. Today is raised.
struct WeekStrip: View {
    @EnvironmentObject var state: AppState
    @Environment(\.colorScheme) private var scheme
    private var light: Bool { scheme == .light }
    private let letters = ["m", "t", "w", "t", "f", "s", "s"]

    var body: some View {
        let days = mondayWeek(Date()), cal = Calendar.current, today = cal.startOfDay(for: Date())
        let strip = HStack(spacing: 2) {
            ForEach(Array(days.enumerated()), id: \.offset) { i, d in
                let isToday = d == today, future = d > today
                Button { state.calendarDay = dayKey(d); state.jumpTo = .calendar } label: {
                    VStack(spacing: 4) {
                        Text(letters[i]).font(.geist(size: 11.5, weight: .medium)).foregroundStyle(isToday ? Theme.accent : Theme.tertiary)
                        Ring(size: 30, stroke: 1.6, fraction: future ? 0 : repShare(d), label: String(cal.component(.day, from: d)), labelSize: 11)
                            .opacity(future ? 0.75 : 1)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 5)
                    .background {
                        if isToday {
                            RoundedRectangle(cornerRadius: 16, style: .continuous).fill(light ? Theme.card2 : Theme.card)
                                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(light ? .clear : Theme.hair, lineWidth: 0.5))
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("\(letters[i]) \(cal.component(.day, from: d))")
            }
        }
        if light { strip.card(padding: EdgeInsets(top: 8, leading: 6, bottom: 8, trailing: 6)) } else { strip }
    }

    /// Share of input goals hit that day, from each goal's last seven days (last entry is today).
    private func repShare(_ d: Date) -> Double {
        let inputs = state.goals.filter(\.isInput)
        let back = Calendar.current.dateComponents([.day], from: d, to: Calendar.current.startOfDay(for: Date())).day ?? 99
        guard !inputs.isEmpty, back >= 0, back < 7 else { return 0 }
        let hit = inputs.filter { g in
            guard let l = g.last7, l.count == 7 else { return false }
            return l[6 - back] >= g.target
        }.count
        return Double(hit) / Double(inputs.count)
    }

    private func dayKey(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }
}

/// The #1 task. Start block runs a local timer: the ring counts the block down, then mark done or end.
struct HeroCard: View {
    @EnvironmentObject var state: AppState
    let task: RankedTask
    let block: TimeBlock?
    let ifThen: String?
    let open: () -> Void
    @State private var started: Date?

    private var length: TimeInterval {
        guard let b = block, let s = parseISO(b.start), let e = parseISO(b.end) else { return 3600 }
        return max(e.timeIntervalSince(s), 900)
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { ctx in
            let left = started.map { max(length - ctx.date.timeIntervalSince($0), 0) }
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(started != nil ? "in block" : task.atRisk ? "first · at risk" : "first")
                        .font(.geist(size: 13, weight: .medium))
                        .foregroundStyle(started == nil && task.atRisk ? Theme.accent : Theme.title)
                    Spacer()
                    // obvious target for done, snooze and the rest
                    Button(action: open) {
                        Image(systemName: "ellipsis").font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.title)
                            .frame(width: 34, height: 30)
                            .background(Capsule().fill(Theme.card2))
                            .overlay(Capsule().strokeBorder(Theme.hair, lineWidth: 0.5))
                            .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle()).accessibilityLabel("options for \(task.title)")
                }
                .frame(height: 30)
                Text(task.title).font(.geist(size: 20, weight: .medium)).tracking(-0.4).lineSpacing(2)
                    .foregroundStyle(Theme.title).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 14) {
                    Ring(size: 68, stroke: 3.5, fraction: left.map { 1 - $0 / length } ?? 0,
                         label: left.map(durationLabel) ?? (block == nil ? "—" : durationLabel(length)),
                         caption: started != nil ? "left" : block == nil ? "no block" : "block", labelSize: 15)
                    stat(started != nil ? "ends" : "due",
                         started != nil ? shortClock(started!.addingTimeInterval(length)) : shortWhen(task.dueAt))
                    stat(started != nil ? "if it gets hard" : "block",
                         started != nil ? (ifThen?.isEmpty == false ? ifThen! : "phone away") : (blockSpan(block) ?? "not set"))
                }
                HStack(spacing: 10) {
                    PillButton(label: started != nil ? "mark done" : "start block", primary: true, wide: true,
                               feedback: started != nil ? .success : .impact(weight: .light)) {
                        if started != nil { Task { await state.done(task.id) } } else { withAnimation(Theme.spring) { started = Date() } }
                    }
                    PillButton(label: started != nil ? "end" : "snooze") {
                        if started != nil { withAnimation(Theme.spring) { started = nil } } else { open() }
                    }
                }
            }
            // tapping the card (not its buttons) opens the calendar on the day the task lives
            .contentShape(Rectangle())
            .onTapGesture {
                state.calendarDay = localDay(task.dueAt) ?? dayString(Date())
                state.jumpTo = .calendar
            }
            .accessibilityAction(named: "show in calendar") {
                state.calendarDay = localDay(task.dueAt) ?? dayString(Date())
                state.jumpTo = .calendar
            }
        }
        .card()
    }

    private func stat(_ k: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(k).font(.geist(size: 12)).foregroundStyle(Theme.tertiary)
            Text(v).font(.geist(size: 16, weight: .medium)).tracking(-0.24).foregroundStyle(Theme.title).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Input goals as three small rings: tap one to log a rep (tap a full one to undo), press and hold to take one off or remove it.
struct RepsCard: View {
    @EnvironmentObject var state: AppState
    @State private var adding = false
    @State private var removing: GoalItem?
    private var inputs: [GoalItem] { state.goals.filter(\.isInput) }
    private let colors = [Theme.goal, Theme.goal2, Theme.goal3]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            cardHead("reps", "\(inputs.filter { ($0.today ?? 0) >= $0.target }.count)/\(inputs.count)")
            HStack(spacing: 4) {
                ForEach(Array(inputs.prefix(3).enumerated()), id: \.element.id) { i, g in
                    let done = (g.today ?? 0) >= g.target
                    // tap again once it's full to take it back
                    Button { Task { await state.logInput(g, count: (g.today ?? 0) + (done ? -1 : 1)) } } label: {
                        VStack(spacing: 4) {
                            Ring(size: 34, stroke: 2, fraction: Double(g.today ?? 0) / Double(max(g.target, 1)), color: colors[i], label: done ? "✓" : "")
                            Text(g.name.split(separator: " ").first.map(String.init) ?? g.name).font(.geist(size: 10.5)).foregroundStyle(Theme.tertiary)
                                .lineLimit(1).fixedSize()
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PressStyle())
                    .sensoryFeedback(.impact(weight: .light), trigger: g.today)
                    .accessibilityLabel(done ? "undo \(g.name)" : "log \(g.name)")
                    .contextMenu {
                        Button("take one off", systemImage: "minus") { Task { await state.logInput(g, count: (g.today ?? 0) - 1) } }
                        Button("remove", systemImage: "trash", role: .destructive) { removing = g }
                    }
                }
                if inputs.count < 3 {
                    Button { adding = true } label: {
                        VStack(spacing: 4) {
                            Ring(size: 34, stroke: 2, fraction: 0, label: "+")
                            Text("add").font(.geist(size: 10.5)).foregroundStyle(Theme.tertiary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PressStyle()).accessibilityLabel("add a rep")
                }
            }
        }
        .card(spacing: 8)
        .frame(maxHeight: .infinity)
        .sheet(isPresented: $adding) { GoalSheet().environmentObject(state) }
        .confirmationDialog("remove \(removing?.name ?? "")? its history is kept.", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
            Button("remove", role: .destructive) { if let g = removing { Task { await state.deleteGoal(g.id) } } }
        }
    }
}

/// Outcome goals in one number: the average share done. Opens the full list.
struct NeedleCard: View {
    @EnvironmentObject var state: AppState
    let open: () -> Void
    private var outcomes: [GoalItem] { state.goals.filter { !$0.isInput } }

    var body: some View {
        let share = outcomes.isEmpty ? 0 : outcomes.map(outcomeFraction).reduce(0, +) / Double(outcomes.count)
        Button(action: open) {
            VStack(alignment: .leading, spacing: 6) {
                sectionLabel("moving the needle")
                Text("\(Int((share * 100).rounded()))%").font(.geist(size: 24)).tracking(-0.72).monospacedDigit().foregroundStyle(Theme.title)
                Bar(fraction: share, strong: true)
                Text(outcomes.isEmpty ? "add a goal" : "\(outcomes.count) goal\(outcomes.count == 1 ? "" : "s")")
                    .font(.geist(size: 12)).foregroundStyle(Theme.tertiary).lineLimit(1)
            }
            .card(spacing: 6)
            .frame(maxHeight: .infinity)
        }
        .buttonStyle(PressStyle())
    }
}

/// The outcome goals, in a sheet from the needle card.
struct OutcomesSheet: View {
    var body: some View {
        ScrollView { MailboxSection().padding(24).padding(.top, 8) }.sheetChrome()
    }
}

struct TaskSheet: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    let task: RankedTask

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    sheetTitle(task.title)
                    Text("due " + dueLine(task.dueAt)).font(.geist(size: 14.5)).foregroundStyle(Theme.secondary)
                    if !task.reasons.isEmpty {
                        Text(task.reasons.joined(separator: ", ").lowercased().replacingOccurrences(of: "_", with: " "))
                            .font(.geist(size: 13.5)).foregroundStyle(Theme.secondary)
                    }
                    if task.atRisk { Text("at risk. give it your first free block.").font(.geist(size: 13.5)).foregroundStyle(Theme.body) }
                }
                // the sheet closes at once, the agent catches up behind it
                PillButton(label: "mark done", primary: true, feedback: .success) {
                    dismiss(); Task { await state.done(task.id) }
                }
                sectionLabel("snooze")
                ForEach(SnoozeOption.allCases) { o in
                    PillButton(label: o.rawValue) { dismiss(); Task { await state.snooze(task.id, o) } }
                }
            }
            .padding(24).padding(.top, 8).frame(maxWidth: .infinity, alignment: .leading)
        }
        .sheetChrome()
    }
}



/// From 9 pm until answered: did #1 happen, why not, and one thing to let go of.
struct CheckinCard: View {
    @EnvironmentObject var state: AppState
    let topTitle: String?
    @State private var answer: Bool?
    @State private var whyNot = ""
    @State private var letGo = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionLabel("tonight")
            Text("did #1 happen?").font(.geist(size: 22)).tracking(-0.3).foregroundStyle(Theme.title)
            if let t = topTitle { Text(t).font(.geist(size: 13)).foregroundStyle(Theme.secondary) }
            HStack(spacing: 10) {
                PillButton(label: "yes", primary: answer == true, feedback: .success) { withAnimation(Theme.spring) { answer = true } }
                PillButton(label: "no", primary: answer == false) { withAnimation(Theme.spring) { answer = false } }
            }
            if answer == false {
                field("what got in the way?", $whyNot)
            }
            if answer != nil {
                field("one thing outside your control to let go of", $letGo)
                PillButton(label: "done for today", primary: true) { save() }
            }
        }
        .card()
    }

    private func field(_ prompt: String, _ text: Binding<String>) -> some View {
        TextField(prompt, text: text, axis: .vertical).font(.geist(size: 15)).foregroundStyle(Theme.title)
            .lineLimit(1...3).padding(.horizontal, 16).padding(.vertical, 14)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.card2))
            .onChange(of: text.wrappedValue) { _, v in if v.count > 200 { text.wrappedValue = String(v.prefix(200)) } }
    }

    private func save() {
        guard let a = answer else { return }
        var body: [String: Any] = ["did_top": a]
        if let t = topTitle { body["top_task_title"] = String(t.prefix(200)) }
        if !a, !whyNot.isEmpty { body["why_not"] = whyNot }
        if !letGo.isEmpty { body["let_go"] = letGo }
        if a { state.celebrate("you did what you said.") }
        Task { await state.saveCheckin(body) }
    }
}

/// Closes the day: a few bullets in my own words, written into the vault alongside
/// what the app already knows (tasks finished, today's goal).
struct EodCard: View {
    @EnvironmentObject var state: AppState
    let eod: Eod
    @State private var bullets = ""
    @State private var saving = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionLabel("log today")
            Text("how'd it go?").font(.geist(size: 22)).tracking(-0.3).foregroundStyle(Theme.title)
            Text("\(eod.tasksDoneToday) task\(eod.tasksDoneToday == 1 ? "" : "s") done" + (eod.goal.map { ", goal: \($0)" } ?? ""))
                .font(.geist(size: 13)).foregroundStyle(Theme.secondary)
            TextField("a few bullets, high level", text: $bullets, axis: .vertical)
                .font(.geist(size: 15)).foregroundStyle(Theme.title)
                .lineLimit(3...8).padding(.horizontal, 16).padding(.vertical, 14)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.card2))
                .onChange(of: bullets) { _, v in if v.count > 4000 { bullets = String(v.prefix(4000)) } }
            PillButton(label: saving ? "logging" : "log it", primary: true,
                       enabled: !saving && !bullets.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
                saving = true
                Task { await state.saveEod(bullets); saving = false }
            }
        }
        .card()
    }
}




/// Outcome goals: set them, then stop checking. Quiet bars at the bottom of the page.
struct MailboxSection: View {
    @EnvironmentObject var state: AppState
    @State private var editing: GoalItem?
    @State private var adding = false
    private var outcomes: [GoalItem] { state.goals.filter { !$0.isInput } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                sectionLabel("moving the needle")
                Spacer()
                Button("add") { adding = true }.font(.geist(size: 13)).foregroundStyle(Theme.secondary).frame(minHeight: 44)
            }
            if outcomes.isEmpty {
                Text("outcome goals go here. set them, then put your attention on the reps.")
                    .font(.geist(size: 13)).foregroundStyle(Theme.tertiary)
            }
            ForEach(outcomes) { g in
                Button { editing = g } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(g.name).font(.geist(size: 14.5)).foregroundStyle(Theme.body)
                            Spacer()
                            Text("\(g.current ?? 0) of \(g.target)" + (g.unit.isEmpty ? "" : " " + g.unit))
                                .font(.geist(size: 12.5)).monospacedDigit().foregroundStyle(Theme.tertiary)
                        }
                        Bar(fraction: outcomeFraction(g), strong: false)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.buttonStyle(PressStyle())
            }
        }
        .sheet(isPresented: $adding) { GoalSheet(kind: "outcome").environmentObject(state) }
        .sheet(item: $editing) { g in OutcomeSheet(goal: g).environmentObject(state) }
    }
}

struct GoalSheet: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    @State var kind = "input"
    @State private var name = ""
    @State private var unit = ""
    @State private var target = "1"
    @State private var current = ""
    @State private var saving = false
    @FocusState private var nameFocused: Bool

    private let suggestions = [("leetcode problems", "problems"), ("recorded speaking take", "take"),
                               ("one hard thing", "thing"), ("applications", "apps")]
    private var targetValue: Int? { Int(target.filter(\.isNumber)).flatMap { $0 > 0 ? $0 : nil } }
    private var canSave: Bool { !saving && !name.trimmingCharacters(in: .whitespaces).isEmpty && targetValue != nil }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                sheetTitle(kind == "input" ? "New rep" : "New outcome").contentTransition(.opacity)
                Picker("", selection: $kind.animation(Theme.spring)) {
                    Text("reps a day").tag("input"); Text("total to reach").tag("outcome")
                }.pickerStyle(.segmented)
                Text(kind == "input"
                     ? "something you control, counted daily. ask: how many reps would make missing the result unreasonable?"
                     : "the result you want. it sits in the mailbox, you update it now and then.")
                    .font(.geist(size: 13)).foregroundStyle(Theme.secondary)
                if kind == "input" {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(suggestions, id: \.0) { s in
                                Button { name = s.0; unit = s.1 } label: {
                                    Text(s.0).font(.geist(size: 13)).foregroundStyle(Theme.body)
                                        .padding(.horizontal, 14).frame(minHeight: 36).glass(Capsule())
                                }.buttonStyle(PressStyle())
                            }
                        }
                    }
                }
                input("name", $name).focused($nameFocused)
                HStack(spacing: 10) {
                    input(kind == "input" ? "a day" : "target", $target, numbers: true)
                    input("unit", $unit)
                }
                if kind == "outcome" { input("where you are now", $current, numbers: true) }
                PillButton(label: saving ? "saving" : "save", primary: true, enabled: canSave, feedback: .success) { save() }
            }
            .padding(24).padding(.top, 8).frame(maxWidth: .infinity, alignment: .leading)
        }
        .sheetChrome([.large])
        .onAppear { nameFocused = true }
    }

    private func input(_ prompt: String, _ text: Binding<String>, numbers: Bool = false) -> some View {
        TextField(prompt, text: text).font(.geist(size: 16)).foregroundStyle(Theme.title)
            #if os(iOS)
            .keyboardType(numbers ? .numberPad : .default)
            #endif
            .padding(.horizontal, 18).frame(minHeight: 48).glass(Capsule())
    }

    private func save() {
        guard let t = targetValue, canSave else { return }
        saving = true
        var body: [String: Any] = ["name": String(name.trimmingCharacters(in: .whitespaces).prefix(60)), "kind": kind,
                                   "unit": String(unit.prefix(20)), "target": t]
        if kind == "outcome", let c = Int(current.filter(\.isNumber)) { body["current"] = c }
        Task {
            if await state.addGoal(body) { dismiss() }
            saving = false
        }
    }
}

struct OutcomeSheet: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    let goal: GoalItem
    @State private var current = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            sheetTitle(goal.name)
            Text("target \(goal.target)" + (goal.unit.isEmpty ? "" : " " + goal.unit)).font(.geist(size: 14)).foregroundStyle(Theme.secondary)
            TextField("where you are now", text: $current).font(.geist(size: 22)).foregroundStyle(Theme.title)
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
                .padding(.horizontal, 18).frame(minHeight: 48).glass(Capsule())
            HStack(spacing: 10) {
                PillButton(label: "save", primary: true, enabled: Int(current.filter(\.isNumber)) != nil, feedback: .success) {
                    guard let c = Int(current.filter(\.isNumber)) else { return }
                    dismiss(); Task { await state.updateGoal(goal.id, ["current": c]) }
                }
                PillButton(label: "remove", feedback: .warning) { dismiss(); Task { await state.deleteGoal(goal.id) } }
            }
            Spacer()
        }
        .padding(24).padding(.top, 8).frame(maxWidth: .infinity, alignment: .leading)
        .sheetChrome([.medium])
        .onAppear { current = String(goal.current ?? 0) }
    }
}


/// Check in streak, warmer the longer it runs so a long one is worth protecting.
struct StreakChip: View {
    let days: Int

    var body: some View {
        let tier = streakTier(days)
        HStack(spacing: 5) {
            if tier >= 2 { Image(systemName: "flame.fill").font(.system(size: 11)) }
            Text("\(days) day streak" + (tier == 4 ? " · best yet" : "")).font(.geist(size: 13, weight: .medium)).monospacedDigit()
        }
        .foregroundStyle(tier >= 3 ? Color.white : tier >= 1 ? Theme.accent : Theme.title)
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background {
            switch tier {
            case 4: Capsule().fill(LinearGradient(colors: [Theme.accent, Theme.hex(0x8a1f05)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .padding(-0.5).overlay(Capsule().stroke(Theme.accent.opacity(0.24), lineWidth: 3).padding(-1.5))
            case 3: Capsule().fill(Theme.accent)
            case 2: Capsule().fill(Theme.card).overlay(Capsule().fill(Theme.accent.opacity(0.16)))
            case 1: Capsule().fill(Theme.card).overlay(Capsule().strokeBorder(Theme.accent.opacity(0.45), lineWidth: 0.5))
            default: Capsule().fill(Theme.card).overlay(Capsule().strokeBorder(Theme.hair, lineWidth: 0.5))
            }
        }
        .accessibilityElement(children: .combine)
    }
}
