import SwiftUI

struct CalendarView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.colorScheme) private var scheme
    @State private var selected = dayString(Date())
    @State private var editing: AgendaItem?
    @State private var checked: [Int: UUID] = [:]  // ticked, waiting to be marked done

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
        .onChange(of: state.calendarDay) { _, d in if let d { withAnimation(Theme.spring) { selected = d } } }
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
            let tasks = rows.filter(\.isTask), allDay = rows.filter { !$0.isTask }
            // what's due: the same ring rows as today's plan, the first one's time in orange
            if !tasks.isEmpty { VStack(spacing: 0) { ForEach(Array(tasks.enumerated()), id: \.element.id) { i, it in
                taskRow(it, first: i == 0)
            } } }
            // all day events: the timeline's block style, above the hours
            ForEach(allDay) { it in
                tappable(it) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(it.title).font(.geist(size: 13)).foregroundStyle(Theme.title).lineLimit(1)
                        Text("all day").font(.geist(size: 11)).foregroundStyle(Theme.tertiary)
                    }
                    .padding(.horizontal, 11).padding(.vertical, 7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card2))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.hair, lineWidth: 0.5))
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

    /// Like Reminders: tap fills the ring, and after a beat it's marked done and slides away.
    /// Tap again before then to take it back. Hold to edit.
    private func taskRow(_ it: AgendaItem, first: Bool) -> some View {
        let on = checked[it.backendId] != nil
        return HStack(spacing: 12) {
            ZStack {
                Circle().strokeBorder(on ? Theme.act : Theme.tertiary, lineWidth: 1.2)
                    .background(Circle().fill(on ? Theme.act : .clear))
                if on { Text("✓").font(.geist(size: 11)).foregroundStyle(Theme.actInk) }
            }
            .frame(width: 20, height: 20).frame(width: 22)
            Text(it.title).font(.geist(size: 15.5)).lineLimit(1)
                .foregroundStyle(on ? Theme.tertiary : Theme.title)
                .strikethrough(on, color: Theme.tertiary)
            Spacer(minLength: 8)
            Text(it.timeText).font(.geist(size: 12)).monospacedDigit().lineLimit(1)
                .foregroundStyle(it.isFirst && !on ? Theme.accent : Theme.tertiary)
        }
        .frame(minHeight: 36)
        .overlay(alignment: .top) { if !first { Rectangle().fill(Theme.hair).frame(height: 0.5) } }
        .contentShape(Rectangle())
        .onTapGesture { toggle(it.backendId) }
        .onLongPressGesture { editing = it }
        .sensoryFeedback(.selection, trigger: on)
        .accessibilityElement(children: .combine)
        .accessibilityValue(on ? "done" : "not done")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: "edit") { editing = it }
    }

    private func toggle(_ id: Int) {
        if checked[id] != nil { withAnimation(Theme.spring) { _ = checked.removeValue(forKey: id) }; return }
        let tick = UUID()
        withAnimation(Theme.spring) { checked[id] = tick }
        Task {
            try? await Task.sleep(for: .seconds(2.5))
            guard checked[id] == tick else { return }  // taken back, or ticked again later
            checked[id] = nil
            await state.done(id)  // drops the row with a spring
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

/// "add anything": one line, read as you type into kind, title, day and time (like the preview).
struct AddItemSheet: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    let day: String
    @State private var text = ""
    @State private var failed = false
    @State private var saving = false
    @FocusState private var focused: Bool

    private var parsed: QuickAdd { parseQuickAdd(text) }
    private var canSave: Bool { !saving && !text.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            sheetTitle("add anything")
            TextField("physics hw 9 due thu 11:59", text: $text)
                .font(.geist(size: 16)).foregroundStyle(Theme.title)
                .focused($focused).submitLabel(.done).onSubmit { Task { await save() } }
                .padding(.horizontal, 16).padding(.vertical, 14)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.card2))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(focused ? Theme.title : .clear, lineWidth: 1.5))
            HStack(spacing: 8) {
                if text.trimmingCharacters(in: .whitespaces).isEmpty {
                    Text("the agent reads it as you type")
                        .font(.geist(size: 12)).foregroundStyle(Theme.tertiary)
                } else {
                    ForEach(tags, id: \.self) { t in
                        Text(t).font(.geist(size: 12.5)).foregroundStyle(Theme.title).lineLimit(1)
                            .padding(.horizontal, 12).padding(.vertical, 6).background(Capsule().fill(Theme.card2))
                            .transition(.scale(scale: 0.6).combined(with: .opacity))
                    }
                }
            }
            .frame(minHeight: 30).animation(Theme.spring, value: tags)
            if failed { Text("could not save. check the connection.").font(.geist(size: 12)).foregroundStyle(Theme.accent) }
            PillButton(label: saving ? "saving" : "save", primary: true, enabled: canSave, wide: true, feedback: .success) {
                Task { await save() }
            }
            .padding(.top, 6)
        }
        .padding(.horizontal, 22).padding(.top, 26).padding(.bottom, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .presentationDetents([.height(280)]).presentationCornerRadius(34).presentationDragIndicator(.visible)
        .presentationBackground(Theme.card)
        .onAppear { focused = true }
    }

    /// kind, title, day, time: what the agent understood so far.
    private var tags: [String] {
        let q = parsed
        var out = [q.kind, q.title]
        if let d = q.date {
            let cal = Calendar.current
            out.append(cal.isDateInToday(d) ? "today" : cal.isDateInTomorrow(d) ? "tomorrow"
                       : text(d, cal.dateComponents([.day], from: Date(), to: d).day ?? 0 < 7 ? "EEE" : "MMM d"))
            if q.hasTime { out.append(shortClock(d)) }
        }
        return out
    }

    private func text(_ d: Date, _ f: String) -> String {
        let df = DateFormatter(); df.locale = Locale(identifier: "en_US_POSIX"); df.dateFormat = f
        return df.string(from: d).lowercased()
    }

    private func save() async {
        guard canSave else { return }
        let q = parsed
        saving = true; failed = false
        defer { saving = false }
        let base = q.date ?? parseDayString(day) ?? Date()
        var body: [String: Any] = ["kind": q.kind, "title": q.title]
        if q.kind == "task" {
            body["due"] = q.hasTime ? isoString(base) : text(base, "yyyy-MM-dd")
        } else {
            let start = q.hasTime ? base : (Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: base) ?? base)
            body["start"] = isoString(start)
            body["end"] = isoString(start.addingTimeInterval(3600))
        }
        if await state.addItem(body) { dismiss() } else { failed = true }
    }

    private func parseDayString(_ s: String) -> Date? {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        return f.date(from: s)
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
    private var synced: Bool { item.source != "manual" }  // spec 25: only the title, and only here

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            sheetTitle(synced ? "Rename task" : item.isTask ? "Edit task" : "Edit event")
            TextField("title", text: $title).font(.geist(size: 16)).foregroundStyle(Theme.title)
                .padding(.horizontal, 18).frame(minHeight: 48).glass(Capsule())
            if synced {
                Text("from \(item.source). the new name stays in the app.").font(.geist(size: 12.5)).foregroundStyle(Theme.tertiary)
            } else if item.isTask {
                DatePicker("due", selection: $when, displayedComponents: [.date, .hourAndMinute])
                    .foregroundStyle(Theme.body)
            } else {
                DatePicker("starts", selection: $when).foregroundStyle(Theme.body)
                DatePicker("ends", selection: $end).foregroundStyle(Theme.body)
            }
            if failed { Text("could not save. check the connection.").font(.geist(size: 12.5)).foregroundStyle(Theme.secondary) }
            PillButton(label: saving ? "saving" : "save", primary: true, enabled: canSave, feedback: .success) { Task { await save() } }
            if !synced { PillButton(label: "delete", feedback: .warning) { confirmDelete = true } }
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
        if synced {
        } else if item.isTask {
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
