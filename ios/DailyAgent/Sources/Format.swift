import Foundation
import CryptoKit

// Pure helpers (no UI) so they can be checked from the command line.

private let isoPlain: ISO8601DateFormatter = {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime]
    return f
}()

func parseISO(_ s: String?) -> Date? {
    guard let s else { return nil }
    return isoPlain.date(from: s)
}

func isoString(_ d: Date, tz: TimeZone = .current) -> String {
    let f = ISO8601DateFormatter()
    f.timeZone = tz
    f.formatOptions = [.withInternetDateTime, .withTimeZone, .withColonSeparatorInTimeZone]
    return f.string(from: d)
}

private func fmt(_ pattern: String, _ tz: TimeZone) -> DateFormatter {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = tz
    f.dateFormat = pattern
    return f
}

/// "tue dec 2, 5:17 pm", or just "tue dec 8" when the due moment is the end of a day (date only).
func dueLine(_ iso: String?, tz: TimeZone = .current) -> String {
    guard let d = parseISO(iso) else { return "no due date" }
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = tz
    let c = cal.dateComponents([.hour, .minute], from: d)
    let day = fmt("EEE MMM d", tz).string(from: d).lowercased()
    if c.hour == 23 && c.minute == 59 { return day }
    return day + ", " + fmt("h:mm a", tz).string(from: d).lowercased()
}

func clock(_ iso: String, tz: TimeZone = .current) -> String {
    guard let d = parseISO(iso) else { return "" }
    return fmt("h:mm a", tz).string(from: d).lowercased()
}

func dayHeading(_ isoDate: String, now: Date, tz: TimeZone = .current) -> String {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = tz
    let f = fmt("yyyy-MM-dd", tz)
    guard let d = f.date(from: isoDate) else { return isoDate }
    if cal.isDate(d, inSameDayAs: now) { return "today" }
    if let y = cal.date(byAdding: .day, value: -1, to: now), cal.isDate(d, inSameDayAs: y) { return "yesterday" }
    return fmt("EEEE MMM d", tz).string(from: d).lowercased()
}

func groupByDay(_ txns: [Txn], now: Date, tz: TimeZone = .current) -> [(heading: String, items: [Txn])] {
    var out: [(heading: String, items: [Txn])] = []
    for t in txns {  // already newest first from the backend
        let h = dayHeading(t.date, now: now, tz: tz)
        if let last = out.last, last.heading == h { out[out.count - 1].items.append(t) } else { out.append((h, [t])) }
    }
    return out
}

enum SnoozeOption: String, CaseIterable, Identifiable {
    case oneHour = "in an hour", tonight = "tonight, 7 pm", tomorrow = "tomorrow, 9 am"
    var id: String { rawValue }

    func date(from now: Date, tz: TimeZone = .current) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        switch self {
        case .oneHour:
            return now.addingTimeInterval(3600)
        case .tonight:
            let t = cal.date(bySettingHour: 19, minute: 0, second: 0, of: now) ?? now
            return t > now ? t : now.addingTimeInterval(3600)
        case .tomorrow:
            let next = cal.date(byAdding: .day, value: 1, to: now) ?? now
            return cal.date(bySettingHour: 9, minute: 0, second: 0, of: next) ?? next.addingTimeInterval(3600)
        }
    }
}

/// Reminder due parts -> what POST /ingest/reminders accepts: a date, or a date time with an offset.
func reminderDue(_ comps: DateComponents?, tz: TimeZone = .current) -> String? {
    guard var c = comps, let y = c.year, let m = c.month, let d = c.day else { return nil }
    if c.hour == nil {
        return String(format: "%04d-%02d-%02d", y, m, d)
    }
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = tz
    c.calendar = cal
    c.timeZone = tz
    guard let date = c.date else { return nil }
    return isoString(date, tz: tz)
}

// MARK: calendar agenda

struct AgendaItem: Identifiable, Equatable {
    let id: String
    let backendId: Int
    let source: String  // "manual" is editable in the app
    let title: String
    let timeText: String
    let isTask: Bool
    let isFirst: Bool
    let sort: Date
    let rawEnd: Date?  // events only, nil for tasks
}

struct AgendaSections: Equatable {
    var allDay: [AgendaItem] = []
    var morning: [AgendaItem] = []
    var afternoon: [AgendaItem] = []
    var evening: [AgendaItem] = []
    var isEmpty: Bool { allDay.isEmpty && morning.isEmpty && afternoon.isEmpty && evening.isEmpty }
}

/// yyyy-MM-dd of an instant in the given time zone.
func localDay(_ iso: String?, tz: TimeZone = .current) -> String? {
    guard let d = parseISO(iso) else { return nil }
    return fmt("yyyy-MM-dd", tz).string(from: d)
}

/// The next seven days starting today, as yyyy-MM-dd.
func weekDays(from now: Date, tz: TimeZone = .current) -> [String] {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = tz
    let f = fmt("yyyy-MM-dd", tz)
    return (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: now) }.map { f.string(from: $0) }
}

func buildAgenda(day: String, events: [EventItem], tasks: [RankedTask], firstTaskId: Int?,
                 tz: TimeZone = .current) -> AgendaSections {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = tz
    var out = AgendaSections()
    func place(_ item: AgendaItem) {
        let h = cal.component(.hour, from: item.sort)
        if h < 12 { out.morning.append(item) } else if h < 17 { out.afternoon.append(item) } else { out.evening.append(item) }
    }
    for e in events {
        if e.allDay {
            out.allDay.append(AgendaItem(id: "e-\(e.id)", backendId: e.id, source: e.source, title: e.title,
                                         timeText: "all day", isTask: false, isFirst: false,
                                         sort: parseISO(e.start) ?? .distantPast, rawEnd: parseISO(e.end)))
        } else if let s = parseISO(e.start) {
            let end = parseISO(e.end) != nil ? " to " + clock(e.end, tz: tz) : ""
            place(AgendaItem(id: "e-\(e.id)", backendId: e.id, source: e.source, title: e.title,
                             timeText: clock(e.start, tz: tz) + end, isTask: false, isFirst: false,
                             sort: s, rawEnd: parseISO(e.end)))
        }
    }
    for t in tasks where localDay(t.dueAt, tz: tz) == day {
        guard let due = parseISO(t.dueAt) else { continue }
        let c = cal.dateComponents([.hour, .minute], from: due)
        let item = AgendaItem(id: "t-\(t.id)", backendId: t.id, source: t.source, title: t.title,
                              timeText: "due " + (c.hour == 23 && c.minute == 59 ? "end of day" : clock(t.dueAt!, tz: tz)),
                              isTask: true, isFirst: t.id == firstTaskId, sort: due, rawEnd: nil)
        if c.hour == 23 && c.minute == 59 { out.allDay.append(item) } else { place(item) }
    }
    out.morning.sort { $0.sort < $1.sort }
    out.afternoon.sort { $0.sort < $1.sort }
    out.evening.sort { $0.sort < $1.sort }
    return out
}

// MARK: money

/// 286100 -> "$2,861". Whole dollars, for totals.
func dollars(_ cents: Int) -> String {
    let f = NumberFormatter()
    f.numberStyle = .decimal
    f.maximumFractionDigits = 0
    f.usesGroupingSeparator = true
    f.locale = Locale(identifier: "en_US")
    let whole = Int((Double(abs(cents)) / 100).rounded())
    return (cents < 0 ? "-$" : "$") + (f.string(from: NSNumber(value: whole)) ?? "\(whole)")
}

/// "2026-11" -> "nov"
func monthShort(_ key: String) -> String {
    let names = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
    guard key.count >= 7, let m = Int(key.dropFirst(5).prefix(2)), (1...12).contains(m) else { return key }
    return names[m - 1]
}

/// "2026-11" -> "november"
func monthLong(_ key: String) -> String {
    let names = ["january", "february", "march", "april", "may", "june", "july", "august",
                 "september", "october", "november", "december"]
    guard key.count >= 7, let m = Int(key.dropFirst(5).prefix(2)), (1...12).contains(m) else { return key }
    return names[m - 1]
}

/// "FOOD_AND_DRINK" -> "food and drink"
func categoryLabel(_ c: String) -> String {
    switch c {
    case "TOTAL": return "all spending"
    case "FOOD_AND_DRINK": return "food & dining"
    case "GENERAL_MERCHANDISE": return "shopping"
    case "TRANSPORTATION": return "transport"
    case "ENTERTAINMENT": return "fun"
    case "RENT_AND_UTILITIES": return "bills"
    case "GENERAL_SERVICES": return "services"
    default: return c.replacingOccurrences(of: "_", with: " ").lowercased()
    }
}

/// Top N categories by spend (default 5), any remainder bundled into one "OTHER" bucket.
func topCategoriesWithOther(_ categories: [CategorySpend], limit: Int = 5) -> [CategorySpend] {
    guard categories.count > limit else { return categories }
    let sorted = categories.sorted { $0.spendCents > $1.spendCents }
    let other = sorted.dropFirst(limit).reduce(0) { $0 + $1.spendCents }
    return Array(sorted.prefix(limit)) + [CategorySpend(category: "OTHER", spendCents: other)]
}

/// "$150 below average" or "$150 above average"; nil with no other months to compare to.
func averageComparisonLine(current: Int, others: [Int]) -> String? {
    guard !others.isEmpty else { return nil }
    let avg = others.reduce(0, +) / others.count
    let diff = avg - current
    return diff >= 0 ? "\(dollars(diff)) below average" : "\(dollars(-diff)) above average"
}

func accountKindLabel(_ a: BankAccountInfo) -> String {
    switch a.kind ?? "" {
    case "credit": return "credit card"
    case "loan": return "loan"
    case "investment": return (a.subtype ?? "").isEmpty ? "investment" : a.subtype!
    default: return (a.subtype ?? "").isEmpty ? "account" : a.subtype!
    }
}

/// Does this account count against me (card, loan) instead of for me?
func isOwed(_ a: BankAccountInfo) -> Bool { a.kind == "credit" || a.kind == "loan" }

/// One group per bank, keeping the order the agent returned.
func groupBanks(_ accounts: [BankAccountInfo]) -> [(bank: String, accounts: [BankAccountInfo], totalCents: Int)] {
    var out: [(bank: String, accounts: [BankAccountInfo], totalCents: Int)] = []
    for a in accounts {
        let signed = (a.enabled ? 1 : 0) * (isOwed(a) ? -(a.balanceCents ?? 0) : (a.balanceCents ?? 0))
        if let i = out.firstIndex(where: { $0.bank == a.bank }) {
            out[i].accounts.append(a); out[i].totalCents += signed
        } else {
            out.append((a.bank, [a], signed))
        }
    }
    return out
}

/// "+2100.00" or "12.50" -> cents
func centsFromDisplay(_ s: String) -> Int {
    let digits = s.replacingOccurrences(of: "+", with: "").replacingOccurrences(of: ",", with: "")
    let parts = digits.split(separator: ".", omittingEmptySubsequences: false)
    let whole = Int(parts.first ?? "0") ?? 0
    let frac = parts.count > 1 ? Int((String(parts[1]) + "00").prefix(2)) ?? 0 : 0
    return whole * 100 + frac
}

/// How far through a goal: 0 to 1 (a goal that is over reads as 1), and whether it is over.
func goalProgress(spent: Int, limit: Int) -> (fraction: Double, over: Bool) {
    guard limit > 0 else { return (0, false) }
    return (min(1, Double(spent) / Double(limit)), spent > limit)
}

// MARK: settings

/// "100.1.2.3:8000/" -> "http://100.1.2.3:8000". Adds the scheme people forget, drops the trailing slash.
func normalizedAddress(_ raw: String) -> String {
    var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !s.isEmpty else { return s }
    if !s.contains("://") { s = "http://" + s }
    while s.hasSuffix("/") { s.removeLast() }
    return s
}

/// Plain words for a /today warning.
func warningLine(_ w: Warning) -> String {
    let s = (w.source ?? "a source").replacingOccurrences(of: "_", with: " ")
    switch w.code {
    case "SOURCE_STALE": return "\(s) is out of date"
    case "SYNC_ERROR": return "\(s) failed its last sync"
    case "NEEDS_REVIEW": return w.detail ?? "some items need review"
    default: return (w.detail ?? w.code.replacingOccurrences(of: "_", with: " ")).lowercased()
    }
}

// MARK: follow through (spec 18)

/// "deep work, 2:00 to 4:00 pm" for the #1 task's suggested block. Empty when there is none.
func blockLine(_ b: TimeBlock?, tz: TimeZone = .current) -> String {
    guard let b, parseISO(b.start) != nil else { return "" }
    let start = clock(b.start, tz: tz), end = clock(b.end, tz: tz)
    // "2:00 pm to 4:00 pm" reads heavy, drop the first am/pm when both match
    let s = start.hasSuffix(String(end.suffix(2))) ? String(start.dropLast(3)) : start
    return "deep work, \(s) to \(end)"
}

/// The nightly check-in shows from 9 pm until it is answered.
func checkinDue(_ now: Date, answered: Bool, tz: TimeZone = .current) -> Bool {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = tz
    return !answered && cal.component(.hour, from: now) >= 21
}

/// "kept your word 9 of 11 days", or nothing until there is an answer.
func sayDoLine(_ s: SayDo) -> String {
    s.of == 0 ? "" : "kept your word \(s.kept) of \(s.of) day" + (s.of == 1 ? "" : "s")
}

/// "1 of 2 problems", with the unit only when set.
func repsLine(_ g: GoalItem) -> String {
    "\(g.today ?? 0) of \(g.target)" + (g.unit.isEmpty ? "" : " " + g.unit)
}

/// The identity line under the win toast, rotated by a counter so it is not always the first one.
func identityLine(_ lines: [String]?, turn: Int) -> String? {
    guard let lines, !lines.isEmpty else { return nil }
    return lines[abs(turn) % lines.count]
}

/// 0 to 1 for an outcome goal's bar.
func outcomeFraction(_ g: GoalItem) -> Double {
    guard g.target > 0 else { return 0 }
    return min(1, Double(g.current ?? 0) / Double(g.target))
}

// MARK: agent screen (spec 19)

enum AskContext: String, CaseIterable, Identifiable {
    case all, notes, tasks
    var id: String { rawValue }
    /// The short name on the composer's context pill.
    var label: String {
        switch self {
        case .all: return "all"
        case .notes: return "notes"
        case .tasks: return "deadlines"
        }
    }
    /// What POST /ask may read. Email stays off until spec 06 exists.
    var sources: [String] {
        switch self {
        case .all: return ["vault", "calendar", "money"]
        case .notes: return ["vault"]
        case .tasks: return ["calendar"]
        }
    }
}

/// "career/school/os-lecture-notes.md" -> "os lecture notes"
func noteName(_ path: String) -> String {
    let file = path.split(separator: "/").last.map(String.init) ?? path
    let base = file.hasSuffix(".md") ? String(file.dropLast(3)) : file
    return base.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ")
}

/// "OPERATING SYSTEMS XLS Group ACS37 Fall S" -> "operating systems xls group acs37 fall s", trimmed to fit a chip.
func courseLabel(_ c: String, max: Int = 28) -> String {
    let l = c.lowercased().trimmingCharacters(in: .whitespaces)
    return l.count > max ? String(l.prefix(max - 1)).trimmingCharacters(in: .whitespaces) + "…" : l
}

// MARK: homework sessions (spec 13)

/// The status chip in plain words.
func sessionStatusLine(_ status: String) -> String {
    switch status {
    case "starting": return "starting the browser"
    case "running": return "working"
    case "paused": return "paused"
    case "takeover": return "you have control"
    case "needs_approval": return "needs your approval"
    case "ended": return "ended"
    default: return status.replacingOccurrences(of: "_", with: " ")
    }
}

// MARK: money tabs redesign

/// What each part of holdings is as a share of everything owned (cash + savings + invested).
func holdingShares(_ h: Holdings) -> (cash: Double, savings: Double, invested: Double) {
    let total = Double(max(h.cashCents, 0) + max(h.savingsCents, 0) + max(h.investedCents, 0))
    guard total > 0 else { return (0, 0, 0) }
    return (Double(max(h.cashCents, 0)) / total, Double(max(h.savingsCents, 0)) / total, Double(max(h.investedCents, 0)) / total)
}

/// 2340 -> "$23.40", with "+" or "-" in front when signed.
func dollarsAndCents(_ cents: Int, signed: Bool = false) -> String {
    let f = NumberFormatter()
    f.numberStyle = .decimal
    f.minimumFractionDigits = 2
    f.maximumFractionDigits = 2
    f.locale = Locale(identifier: "en_US")
    let body = "$" + (f.string(from: NSNumber(value: Double(abs(cents)) / 100)) ?? "\(abs(cents))")
    return cents < 0 ? "-" + body : (signed ? "+" + body : body)
}

/// Money in minus money out for a set of rows.
func netCents(_ txns: [Txn]) -> Int {
    txns.reduce(0) { $0 + ($1.direction == "in" ? 1 : -1) * centsFromDisplay($1.amount) }
}

enum ActivityFilter: String, CaseIterable, Identifiable {
    case all, spending, income, pending
    var id: String { rawValue }
}

/// Filters the loaded activity page by kind, and to one day when a day is picked.
func filterTxns(_ txns: [Txn], filter: ActivityFilter, day: String? = nil) -> [Txn] {
    txns.filter { t in
        if let day, t.date != day { return false }
        switch filter {
        case .all: return true
        case .spending: return t.direction == "out"
        case .income: return t.direction == "in"
        case .pending: return t.pending
        }
    }
}

/// Spend on each day, from the running total (a refund day reads as 0, not negative).
func dailySpend(_ daily: [DailyPoint]) -> [(date: String, cents: Int)] {
    var prev = 0
    return daily.map { p in
        defer { prev = p.cumulativeSpendCents }
        return (p.date, max(p.cumulativeSpendCents - prev, 0))
    }
}

/// Empty cells before day 1 in a monday first week grid.
func leadingBlanks(_ isoFirst: String) -> Int {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "UTC")!
    guard let d = fmt("yyyy-MM-dd", cal.timeZone).date(from: isoFirst) else { return 0 }
    return (cal.component(.weekday, from: d) + 5) % 7  // sunday 1 -> 6, monday 2 -> 0
}

/// "2026-11-14" -> that date at UTC midnight. A month key like "2026-11" also parses, as day 1.
func plainDate(_ s: String) -> Date? {
    let padded = s.count == 7 ? s + "-01" : s
    return fmt("yyyy-MM-dd", TimeZone(identifier: "UTC")!).date(from: padded)
}

/// "2026-11-14" -> "nov 14"
func shortDay(_ iso: String) -> String {
    guard iso.count >= 10, let d = Int(iso.suffix(2)) else { return iso }
    return "\(monthShort(String(iso.prefix(7)))) \(d)"
}

/// SF Symbol for a Plaid primary category.
func categoryIcon(_ c: String?) -> String {
    switch c ?? "" {
    case "FOOD_AND_DRINK": return "line.food"  // "line." names are drawn by LineIcon
    case "GENERAL_MERCHANDISE": return "line.bag"
    case "TRANSPORTATION": return "line.transport"
    case "TRAVEL": return "line.plane"
    case "ENTERTAINMENT": return "line.fun"
    case "RENT_AND_UTILITIES": return "house"
    case "INCOME": return "line.income"
    case "TRANSFER_IN", "TRANSFER_OUT": return "arrow.left.arrow.right"
    case "LOAN_PAYMENTS": return "creditcard"
    case "MEDICAL": return "cross.case"
    case "PERSONAL_CARE": return "sparkles"
    case "GENERAL_SERVICES": return "wrench.and.screwdriver"
    case "HOME_IMPROVEMENT": return "hammer"
    case "BANK_FEES": return "building.columns"
    case "GOVERNMENT_AND_NON_PROFIT": return "building.2"
    default: return "circle.dashed"
    }
}

/// The folder a note sits in, "" for a note at the vault root.
func noteFolder(_ path: String) -> String {
    let parts = path.split(separator: "/")
    return parts.count > 1 ? String(parts[parts.count - 2]) : ""
}

func wordCount(_ s: String) -> Int { s.split(whereSeparator: \.isWhitespace).count }

/// The first n words of a reply, for typing it in. Keeps the spacing and line breaks, and closes a half
/// typed **bold** so the markdown never flashes raw asterisks.
func streamPrefix(_ s: String, words n: Int) -> String {
    var count = 0, end = s.endIndex, inWord = false
    for i in s.indices {
        let space = s[i].isWhitespace
        if !space && !inWord {
            count += 1
            if count > n { end = i; break }
        }
        inWord = !space
    }
    let out = String(s[..<end])
    let trimmed = out.trimmingCharacters(in: .whitespacesAndNewlines)
    return out.components(separatedBy: "**").count % 2 == 0 ? trimmed + "**" : out
}

let chatGroupOrder = ["today", "yesterday", "previous 7 days", "previous 30 days", "older"]

/// Which day group a chat falls in, like the chat lists in other AI apps.
func chatGroup(_ d: Date, now: Date, calendar: Calendar = .current) -> String {
    let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: d), to: calendar.startOfDay(for: now)).day ?? 0
    switch days {
    case ...0: return "today"
    case 1: return "yesterday"
    case 2...7: return "previous 7 days"
    case 8...30: return "previous 30 days"
    default: return "older"
    }
}

/// Check in streak after checking in today: one more if the last one was yesterday, else back to 1.
func nextStreak(last: String?, today: String, yesterday: String, count: Int) -> Int {
    if last == today { return count }
    return last == yesterday ? count + 1 : 1
}

/// The streak to show: it only counts while the last check in was today or yesterday.
func liveStreak(last: String?, today: String, yesterday: String, count: Int) -> Int {
    last == today || last == yesterday ? count : 0
}

/// 0 under 3 days, 1 at 3, 2 at 7, 3 at 14, 4 at 30.
func streakTier(_ days: Int) -> Int { [3, 7, 14, 30].filter { days >= $0 }.count }

/// What to put away each month to hit a goal on time, rounded up to the dollar.
func monthlyNeedCents(remaining: Int, daysLeft: Int) -> Int {
    guard remaining > 0 else { return 0 }
    let months = max(Double(daysLeft) / 30.44, 1)
    return Int((Double(remaining) / months / 100).rounded(.up)) * 100
}

/// On track while the saved share keeps up with the share of the time gone.
func onTrack(fraction: Double, elapsed: Double) -> Bool { fraction + 0.001 >= min(max(elapsed, 0), 1) }

/// The bundled brand mark for a merchant, when there is one (asset catalog names).
func brandMark(_ merchant: String) -> String? {
    let m = merchant.lowercased()
    if m.contains("spotify") { return "brand-spotify" }
    if m.contains("icloud") { return "brand-icloud" }
    if m.hasPrefix("shell") { return "brand-shell" }
    if m.contains("supabase") { return "brand-supabase" }
    return nil
}

/// "9:30 am" or "2 pm": the minutes only when they aren't zero.
func shortClock(_ d: Date, tz: TimeZone = .current) -> String {
    fmt("h:mm a", tz).string(from: d).lowercased().replacingOccurrences(of: ":00", with: "")
}

/// "thu 9:30 am", or "today 11:59 pm" on the same day.
func shortWhen(_ iso: String?, now: Date = Date(), tz: TimeZone = .current) -> String {
    guard let d = parseISO(iso) else { return "no due date" }
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = tz
    let day = cal.isDate(d, inSameDayAs: now) ? "today" : fmt("EEE", tz).string(from: d).lowercased()
    return day + " " + shortClock(d, tz: tz)
}

/// "2 to 4 pm", or "11 am to 1 pm" when the halves differ.
func blockSpan(_ b: TimeBlock?, tz: TimeZone = .current) -> String? {
    guard let b, let s = parseISO(b.start), let e = parseISO(b.end) else { return nil }
    let start = shortClock(s, tz: tz), end = shortClock(e, tz: tz)
    return (start.suffix(2) == end.suffix(2) ? String(start.dropLast(3)) : start) + " to " + end
}

/// "2h", "1h 20", "45m".
func durationLabel(_ seconds: TimeInterval) -> String {
    let m = max(Int((seconds / 60).rounded()), 0)
    if m < 60 { return "\(m)m" }
    return m % 60 == 0 ? "\(m / 60)h" : "\(m / 60)h \(m % 60)"
}

/// The seven days of the week holding `now`, Monday first.
func mondayWeek(_ now: Date, calendar: Calendar = .current) -> [Date] {
    let start = calendar.startOfDay(for: now)
    let back = (calendar.component(.weekday, from: start) + 5) % 7  // monday is 0
    return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0 - back, to: start) }
}

/// The month holding `now` as Monday first grid cells: nil pads the first week and the last.
func monthGrid(_ now: Date, calendar: Calendar = .current) -> [Date?] {
    guard let first = calendar.date(from: calendar.dateComponents([.year, .month], from: now)),
          let count = calendar.range(of: .day, in: .month, for: first)?.count else { return [] }
    let lead = (calendar.component(.weekday, from: first) + 5) % 7
    var cells: [Date?] = Array(repeating: nil, count: lead)
    cells += (0..<count).compactMap { calendar.date(byAdding: .day, value: $0, to: first) }
    while cells.count % 7 != 0 { cells.append(nil) }
    return cells
}

/// yyyy-MM-dd for a date in the given time zone.
func dayString(_ d: Date, tz: TimeZone = .current) -> String { fmt("yyyy-MM-dd", tz).string(from: d) }

/// A cumulative daily series split into this period and the one before, each starting from zero.
func periodSplit(_ cumulative: [Int], days: Int) -> (now: [Int], before: [Int]) {
    let daily = cumulative.indices.map { cumulative[$0] - ($0 > 0 ? cumulative[$0 - 1] : 0) }
    func run(_ xs: ArraySlice<Int>) -> [Int] { var t = 0; return xs.map { t += $0; return t } }
    let now = daily.suffix(days), before = daily.dropLast(days).suffix(days)
    return (run(now), run(before))
}

/// A savings goal's pace: the share of the time gone, and how far under that pace it sits (0 when on pace).
func goalPace(current: Int, target: Int, start: Date?, due: Date?, now: Date = Date()) -> (elapsed: Double, underCents: Int)? {
    guard let start, let due, due > start else { return nil }
    let e = min(max(now.timeIntervalSince(start) / due.timeIntervalSince(start), 0), 1)
    return (e, max(Int((Double(target) * e).rounded()) - current, 0))
}

// MARK: quick add ("add anything")

struct QuickAdd: Equatable {
    var kind: String  // task or event
    var title: String
    var date: Date?   // nil: no day or time found
    var hasTime: Bool
}

/// "physics hw 9 due thu 11:59" -> task "physics hw 9", thursday 11:59 pm. Reads today, tomorrow,
/// a weekday, "dec 9" or "12/9", and a time where a bare "11:59" or "3" means pm.
func parseQuickAdd(_ raw: String, now: Date = Date(), tz: TimeZone = .current) -> QuickAdd {
    let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    let lower = text.lowercased()
    var cal = Calendar(identifier: .gregorian); cal.timeZone = tz
    let today = cal.startOfDay(for: now)
    let kind = lower.range(of: #"\b(class|lecture|meeting|sync|call)\b"#, options: .regularExpression) != nil ? "event" : "task"
    func find(_ p: String) -> String? { lower.range(of: p, options: .regularExpression).map { String(lower[$0]) } }
    var day: Date?
    let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
    if find(#"\b(today|tonight)\b"#) != nil { day = today }
    else if find(#"\b(tomorrow|tmrw)\b"#) != nil { day = cal.date(byAdding: .day, value: 1, to: today) }
    else if let w = find(#"\b(mon|tue|wed|thu|fri|sat|sun)[a-z]*\b"#) {
        let want = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"].firstIndex(of: String(w.prefix(3)))! + 1
        let ahead = (want - cal.component(.weekday, from: today) + 7) % 7
        day = cal.date(byAdding: .day, value: ahead, to: today)
    } else if let m = find(#"\b(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\.?\s+\d{1,2}\b"#),
              let mo = months.firstIndex(of: String(m.prefix(3))), let d = Int(m.split(separator: " ").last ?? "") {
        day = upcoming(month: mo + 1, day: d, from: today, cal: cal)
    } else if let m = find(#"\b\d{1,2}/\d{1,2}\b"#) {
        let p = m.split(separator: "/").compactMap { Int($0) }
        day = upcoming(month: p[0], day: p[1], from: today, cal: cal)
    }
    var hour: Int?, minute = 0
    if let t = find(#"\b\d{1,2}(:\d{2})?\s?(am|pm)\b|\b\d{1,2}:\d{2}\b"#)?.replacingOccurrences(of: " ", with: "") {
        let n = t.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        if var h = n.first, h <= 23 {
            minute = n.count > 1 ? n[1] : 0
            if t.hasSuffix("pm"), h < 12 { h += 12 } else if t.hasSuffix("am"), h == 12 { h = 0 }
            else if !t.hasSuffix("am"), !t.hasSuffix("pm"), h <= 7 || (h == 11 && minute == 59) { h += 12 }
            hour = h
        }
    }
    if day == nil, hour != nil { day = today }
    var date = day
    if let d = day, let h = hour { date = cal.date(bySettingHour: h, minute: minute, second: 0, of: d) }
    // the title is what's before "due", or before the first date word
    let cut = lower.range(of: #"\s+(due|today|tonight|tomorrow|tmrw)\b|\s+(mon|tue|wed|thu|fri|sat|sun)[a-z]*\b|\s+(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\.?\s+\d|\s+\d{1,2}(/|:|\s?(am|pm))"#, options: .regularExpression)
    let title = (cut.map { String(text[..<$0.lowerBound]) } ?? text)
        .replacingOccurrences(of: #"\s+(on|at|by|next)$"#, with: "", options: [.regularExpression, .caseInsensitive])
        .trimmingCharacters(in: .whitespaces)
    return QuickAdd(kind: kind, title: title.isEmpty ? text : title, date: date, hasTime: hour != nil)
}

/// This year's month/day, or next year's when it already passed.
private func upcoming(month: Int, day: Int, from today: Date, cal: Calendar) -> Date? {
    let y = cal.component(.year, from: today)
    guard let d = cal.date(from: DateComponents(year: y, month: month, day: day)) else { return nil }
    return d < today ? cal.date(byAdding: .year, value: 1, to: d) : d
}

// MARK: reconnect google (spec 22)

/// 123-abc.apps.googleusercontent.com -> com.googleusercontent.apps.123-abc, the iOS client's own scheme.
func googleScheme(_ clientId: String) -> String { clientId.split(separator: ".").reversed().joined(separator: ".") }

/// PKCE S256: base64url of the verifier's sha256, no padding.
func pkceChallenge(_ verifier: String) -> String {
    Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString()
        .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
}

func googleAuthURL(clientId: String, scopes: [String], challenge: String, state: String) -> URL? {
    var c = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")
    c?.queryItems = [
        .init(name: "client_id", value: clientId),
        .init(name: "redirect_uri", value: googleScheme(clientId) + ":/oauth2redirect"),
        .init(name: "response_type", value: "code"),
        .init(name: "scope", value: scopes.joined(separator: " ")),
        .init(name: "code_challenge", value: challenge),
        .init(name: "code_challenge_method", value: "S256"),
        .init(name: "state", value: state),
        .init(name: "access_type", value: "offline"),
        .init(name: "prompt", value: "consent"),  // always hand back a refresh token
    ]
    return c?.url
}

/// The code from Google's redirect, only when the state matches the one we sent.
func oauthCode(_ callback: URL, state: String) -> String? {
    let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
    guard items.first(where: { $0.name == "state" })?.value == state else { return nil }
    return items.first(where: { $0.name == "code" })?.value
}
