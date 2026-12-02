import SwiftUI

struct CalendarView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.colorScheme) private var scheme
    @State private var selected = dayString(Date())
    @State private var editing: AgendaItem?

    private let hour: CGFloat = 44  // points per hour on the timeline
    private var todayKey: String { dayString(Date()) }

    private func date(_ day: String) -> Date {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        return f.date(from: day) ?? Date()
    }

    private func text(_ day: String, _ pattern: String) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = pattern
        return f.string(from: date(day))
    }

    private func agenda(_ day: String) -> AgendaSections {
        buildAgenda(day: day, events: state.weekEvents[day] ?? [], tasks: state.weekTasks, firstTaskId: state.firstTaskId)
    }

    private func load(_ day: String) -> Int { (state.weekEvents[day] ?? []).filter { !$0.allDay }.count }
    private func due(_ day: String) -> Bool { state.weekTasks.contains { localDay($0.dueAt) == day } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                ScreenHeader(title: text(todayKey, "MMMM")) {
                    Color.clear.frame(height: 12)  // the preview keeps an empty subtitle line here
                } trailing: {
                    Button { withAnimation(Theme.spring) { selected = todayKey } } label: { Chip(text: "today") }
                        .buttonStyle(PressStyle())
                    ThemeToggle()
                }
                month.reveal(0)
                dayCard.reveal(1)
                if let p = state.problem, state.weekLoaded { Text(p).font(.geist(size: 12)).foregroundStyle(Theme.tertiary) }
            }
            .page()
        }
        .refreshable { await state.loadWeek() }
        .task { await state.loadWeek() }
        .onAppear { if let d = state.calendarDay { selected = d } }
        .onChange(of: selected) { _, d in state.calendarDay = d }
        .sheet(item: $editing) { it in EditItemSheet(item: it).environmentObject(state) }
    }

    /// The month as a heatmap: shade is how busy, an outline is something due, today in orange.
    private var month: some View {
        let cells = monthGrid(Date())
        return VStack(spacing: 6) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 6) {
                ForEach(Array(["m", "t", "w", "t", "f", "s", "s"].enumerated()), id: \.offset) { _, l in
                    Text(l).font(.geist(size: 11)).foregroundStyle(Theme.tertiary).padding(.bottom, 2)
                }
                ForEach(Array(cells.enumerated()), id: \.offset) { _, d in
                    if let d { cell(dayString(d)) } else { Color.clear.frame(height: 42) }
                }
            }
            HStack(spacing: 16) {
                Text("shade = how busy"); Text("outline = something due")
            }
            .font(.geist(size: 12)).foregroundStyle(Theme.tertiary).padding(.top, 4)
        }
        .card(padding: EdgeInsets(top: 12, leading: 8, bottom: 12, trailing: 8))
        .sensoryFeedback(.selection, trigger: selected)
    }

    private func cell(_ day: String) -> some View {
        let n = min(load(day), 4), sel = day == selected, isToday = day == todayKey
        let shade = scheme == .dark ? Color.white.opacity(0.03 + Double(n) * 0.07) : Color.black.opacity(0.025 + Double(n) * 0.05)
        return Button { withAnimation(Theme.spring) { selected = day } } label: {
            Text(text(day, "d")).font(.geist(size: 14.5, weight: sel || isToday ? .medium : .regular)).monospacedDigit()
                .foregroundStyle(sel ? Theme.actInk : isToday ? Theme.accent : n > 2 ? Theme.title : Theme.secondary)
                .frame(width: 42, height: 42)
                .background(Circle().fill(sel ? Theme.act : shade))
                .overlay { if due(day) && !sel { Circle().strokeBorder(Theme.tertiary, lineWidth: 1) } }
                .scaleEffect(sel ? 1.04 : 1)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(text(day, "EEEE MMMM d") + (due(day) ? ", something due" : ""))
        .accessibilityAddTraits(sel ? .isSelected : [])
    }

    /// The selected day: what's due, then a timeline of its events with a now line on today.
    private var dayCard: some View {
        let a = agenda(selected)
        let rows = (a.allDay + a.morning + a.afternoon + a.evening).filter { $0.isTask || $0.rawEnd == nil }
        let blocks = (a.morning + a.afternoon + a.evening).filter { !$0.isTask && $0.rawEnd != nil }
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(text(selected, "EEEE, MMMM d").lowercased()).font(.geist(size: 16, weight: .medium)).tracking(-0.24).foregroundStyle(Theme.title)
                Spacer()
                if due(selected) { Text("something due").font(.geist(size: 12)).foregroundStyle(Theme.tertiary) }
            }
            if !state.weekLoaded {
                Text(state.waitingText).font(.geist(size: 13)).foregroundStyle(Theme.secondary)
            } else if rows.isEmpty && blocks.isEmpty {
                Text("nothing booked. a good day for deep work.").font(.geist(size: 13)).foregroundStyle(Theme.secondary).padding(.vertical, 8).padding(.horizontal, 2)
            }
            ForEach(rows) { it in
                tappable(it) {
                    HStack(spacing: 10) {
                        Circle().fill(it.isTask ? Theme.title : .clear).overlay(Circle().stroke(Theme.title, lineWidth: 1.2)).frame(width: 7, height: 7)
                        Text(it.title).font(.geist(size: 15)).foregroundStyle(Theme.title).lineLimit(1)
                        if it.isFirst { FirstTag() }
                        Spacer(minLength: 0)
                        Text(it.timeText).font(.geist(size: 12)).monospacedDigit().foregroundStyle(Theme.tertiary)
                    }
                    .frame(minHeight: 32)
                }
            }
            if !blocks.isEmpty { timeline(blocks) }
        }
        .card(spacing: 12)
        .id(selected)
    }

    private func timeline(_ blocks: [AgendaItem]) -> some View {
        let cal = Calendar.current
        let start = min(8, blocks.map { cal.component(.hour, from: $0.sort) }.min() ?? 8)
        let end = max(17, blocks.compactMap { $0.rawEnd }.map { cal.component(.hour, from: $0) + 1 }.max() ?? 17)
        let hours = Array(start...end)
        func y(_ d: Date) -> CGFloat {
            CGFloat(cal.component(.hour, from: d) - start) * hour + CGFloat(cal.component(.minute, from: d)) / 60 * hour
        }
        return HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(hours, id: \.self) { h in
                    Text(h == 12 ? "12p" : h > 12 ? "\(h - 12)p" : "\(h)a").font(.geist(size: 10.5)).monospacedDigit()
                        .foregroundStyle(Theme.tertiary).frame(height: hour, alignment: .top).offset(y: -7)
                }
            }
            .frame(width: 34, alignment: .leading)
            ZStack(alignment: .topLeading) {
                ForEach(Array(hours.enumerated()), id: \.offset) { i, _ in
                    Rectangle().fill(Theme.hair).frame(height: 0.5).offset(y: CGFloat(i) * hour)
                }
                ForEach(blocks) { it in
                    let top = y(it.sort), h = max((it.rawEnd.map(y) ?? top + hour) - top, 22)
                    tappable(it) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(it.title).font(.geist(size: 13)).foregroundStyle(Theme.title).lineLimit(1)
                            if h >= hour - 4 { Text(it.timeText).font(.geist(size: 11)).foregroundStyle(Theme.tertiary).lineLimit(1) }
                        }
                        .padding(.horizontal, 11).padding(.vertical, 7)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card2))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.hair, lineWidth: 0.5))
                    }
                    .frame(height: h - 4).padding(.leading, 8).offset(y: top + 2)
                }
                if selected == todayKey {
                    let now = y(Date())
                    if now >= 0 && now <= CGFloat(hours.count) * hour {
                        Rectangle().fill(Theme.accent).frame(height: 1.5).offset(y: now)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .frame(height: CGFloat(hours.count) * hour, alignment: .top)
            .overlay(alignment: .leading) { Rectangle().fill(Theme.hair).frame(width: 0.5) }
        }
    }

    /// Items the app itself added open the edit sheet, everything else is read only here.
    @ViewBuilder
    private func tappable<C: View>(_ it: AgendaItem, @ViewBuilder _ content: () -> C) -> some View {
        if it.source == "manual" {
            Button { editing = it } label: { content().contentShape(Rectangle()) }
                .buttonStyle(PressStyle()).accessibilityHint("edit")
        } else {
            content()
        }
    }
}

struct AddItemSheet: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    let day: String
    @State private var kind = "task"
    @State private var title = ""
    @State private var when = Date()
    @State private var end = Date().addingTimeInterval(3600)
    @State private var withTime = false
    @State private var failed = false
    @State private var saving = false
    @FocusState private var titleFocused: Bool

    private var canSave: Bool { !saving && !title.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            sheetTitle(kind == "task" ? "New task" : "New event").contentTransition(.opacity)
            Picker("", selection: $kind.animation(Theme.spring)) {
                Text("task").tag("task"); Text("event").tag("event")
            }.pickerStyle(.segmented)
            TextField("title", text: $title).font(.geist(size: 16)).foregroundStyle(Theme.title)
                .focused($titleFocused).submitLabel(.done)
                .padding(.horizontal, 18).frame(minHeight: 48).glass(Capsule())
            if kind == "task" {
                Toggle("set a time", isOn: $withTime.animation(Theme.spring)).tint(Theme.toggle).foregroundStyle(Theme.body)
                DatePicker("due", selection: $when, displayedComponents: withTime ? [.date, .hourAndMinute] : [.date])
                    .foregroundStyle(Theme.body)
            } else {
                DatePicker("starts", selection: $when).foregroundStyle(Theme.body)
                DatePicker("ends", selection: $end).foregroundStyle(Theme.body)
            }
            Text("saved in the agent only. it is never written to google calendar or reminders.")
                .font(.geist(size: 12.5)).foregroundStyle(Theme.tertiary)
            if failed { Text("could not save. check the connection.").font(.geist(size: 12.5)).foregroundStyle(Theme.secondary) }
            PillButton(label: saving ? "saving" : "save", primary: true, enabled: canSave, feedback: .success) { Task { await save() } }
            Spacer()
        }
        .padding(24).padding(.top, 8).frame(maxWidth: .infinity, alignment: .leading)
        .sheetChrome([.large])
        .onAppear {
            if let d = parseDay(day) { when = d; end = d.addingTimeInterval(3600) }
            titleFocused = true
        }
        .onChange(of: when) { old, new in
            // moving the start drags the end along so the event keeps its length
            if kind == "event" { end = new.addingTimeInterval(max(end.timeIntervalSince(old), 60)) }
        }
    }

    private func parseDay(_ s: String) -> Date? {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: s) else { return nil }
        return Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: d)
    }

    private func save() async {
        let name = title.trimmingCharacters(in: .whitespaces)
        guard canSave else { return }
        saving = true; failed = false
        defer { saving = false }
        var body: [String: Any] = ["kind": kind, "title": name]
        if kind == "task" {
            if withTime {
                body["due"] = isoString(when)
            } else {
                let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
                body["due"] = f.string(from: when)
            }
        } else {
            body["start"] = isoString(when)
            body["end"] = isoString(max(end, when.addingTimeInterval(60)))
        }
        if await state.addItem(body) { dismiss() } else { failed = true }
    }
}

struct EditItemSheet: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    let item: AgendaItem
    @State private var title: String
    @State private var when: Date
    @State private var end: Date
    @State private var failed = false
    @State private var saving = false
    @State private var confirmDelete = false

    init(item: AgendaItem) {
        self.item = item
        _title = State(initialValue: item.title)
        _when = State(initialValue: item.sort)
        _end = State(initialValue: item.rawEnd ?? item.sort.addingTimeInterval(3600))
    }

    private var canSave: Bool { !saving && !title.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            sheetTitle(item.isTask ? "Edit task" : "Edit event")
            TextField("title", text: $title).font(.geist(size: 16)).foregroundStyle(Theme.title)
                .padding(.horizontal, 18).frame(minHeight: 48).glass(Capsule())
            if item.isTask {
                DatePicker("due", selection: $when, displayedComponents: [.date, .hourAndMinute])
                    .foregroundStyle(Theme.body)
            } else {
                DatePicker("starts", selection: $when).foregroundStyle(Theme.body)
                DatePicker("ends", selection: $end).foregroundStyle(Theme.body)
            }
            if failed { Text("could not save. check the connection.").font(.geist(size: 12.5)).foregroundStyle(Theme.secondary) }
            PillButton(label: saving ? "saving" : "save", primary: true, enabled: canSave, feedback: .success) { Task { await save() } }
            PillButton(label: "delete", feedback: .warning) { confirmDelete = true }
            Spacer()
        }
        .padding(24).padding(.top, 8).frame(maxWidth: .infinity, alignment: .leading)
        .sheetChrome([.large])
        .confirmationDialog("delete this \(item.isTask ? "task" : "event")?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("delete", role: .destructive) { Task { await remove() } }
        }
        .onChange(of: when) { old, new in
            if !item.isTask { end = new.addingTimeInterval(max(end.timeIntervalSince(old), 60)) }
        }
    }

    private var itemId: String { (item.isTask ? "task-" : "event-") + "\(item.backendId)" }

    private func save() async {
        let name = title.trimmingCharacters(in: .whitespaces)
        guard canSave else { return }
        saving = true; failed = false
        defer { saving = false }
        var body: [String: Any] = ["title": name]
        if item.isTask {
            body["due"] = isoString(when)
        } else {
            body["start"] = isoString(when)
            body["end"] = isoString(max(end, when.addingTimeInterval(60)))
        }
        if await state.patchItem(itemId, body) { dismiss() } else { failed = true }
    }

    private func remove() async {
        if await state.deleteItem(itemId) { dismiss() }
    }
}
