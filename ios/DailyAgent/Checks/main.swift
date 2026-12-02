// Runs without Xcode: swiftc Sources/Models.swift Sources/Format.swift Checks/main.swift -o /tmp/checks && /tmp/checks
import Foundation

var failures = 0
func check(_ ok: Bool, _ name: String) {
    print(ok ? "ok   \(name)" : "FAIL \(name)")
    if !ok { failures += 1 }
}

let ny = TimeZone(identifier: "America/New_York")!
let todayJSON = """
{"date":"2026-11-19","timezone":"America/New_York","generated_at":"2026-11-19T15:00:00Z",
 "top_task":{"id":4,"title":"OA","due_at":"2026-12-02T22:17:00Z","reasons":["due_soon"],"at_risk":false,"suggested_block":null},
 "ranked":[{"id":4,"rank":1,"title":"OA","due_at":"2026-12-02T22:17:00Z","source":"obsidian","reasons":["due_soon"],"at_risk":false,"needs_review":false},
           {"id":9,"rank":2,"title":"Project","due_at":"2026-12-05T04:59:59Z","source":"icollege","reasons":[],"at_risk":true,"needs_review":false}],
 "events":[{"id":1,"source":"manual","title":"Class","start":"2026-11-19T16:00:00Z","end":"2026-11-19T17:00:00Z","all_day":false}],
 "free_blocks":[],"explanation":{"text":"Start with OA.","source":"llm"},
 "warnings":[{"code":"SOURCE_STALE","source":"obsidian","detail":"last success 3h ago"},{"code":"NEEDS_REVIEW","source":null,"detail":"1 to review"}],
 "needs_review_count":1}
"""
let t = try! makeDecoder().decode(Today.self, from: Data(todayJSON.utf8))
check(t.ranked.count == 2 && t.ranked[1].atRisk, "decodes /today ranked list")
check(t.topTask?.id == 4 && t.explanation.source == "llm", "decodes top task and explanation")
check(t.warnings.count == 2 && t.warnings[1].source == nil, "decodes warnings with null source")
check(t.events[0].allDay == false, "decodes events")

let txnJSON = """
{"demo":false,"note":null,"next_cursor":"2026-11-18:7","transactions":[
 {"id":12,"date":"2026-11-19","merchant":"Shell Gas","amount":"60.10","direction":"out","bank":"Bank","category":"TRANSPORTATION","pending":false},
 {"id":"demo-0","date":"2026-11-18","merchant":"Payroll","amount":"+1200.00","direction":"in","bank":"Demo Bank","category":null,"pending":true}]}
"""
let page = try! makeDecoder().decode(TxnPage.self, from: Data(txnJSON.utf8))
check(page.transactions[0].id == "12" && page.transactions[1].id == "demo-0", "txn id decodes as int or string")
check(page.nextCursor == "2026-11-18:7" && page.transactions[1].pending, "decodes cursor and pending")

let now = parseISO("2026-11-19T15:00:00Z")!
check(dueLine("2026-12-02T22:17:00Z", tz: ny) == "wed dec 2, 5:17 pm", "due line with a time (got \(dueLine("2026-12-02T22:17:00Z", tz: ny)))")
check(dueLine("2026-12-05T04:59:59Z", tz: ny) == "fri dec 4", "date only due shows just the day (got \(dueLine("2026-12-05T04:59:59Z", tz: ny)))")
check(dueLine(nil, tz: ny) == "no due date", "no due date")
check(clock("2026-11-19T16:00:00Z", tz: ny) == "11:00 am", "clock time")

check(dayHeading("2026-11-19", now: now, tz: ny) == "today", "heading today")
check(dayHeading("2026-11-18", now: now, tz: ny) == "yesterday", "heading yesterday")
check(dayHeading("2026-11-10", now: now, tz: ny) == "tuesday nov 10", "heading older day (got \(dayHeading("2026-11-10", now: now, tz: ny)))")
let groups = groupByDay(page.transactions + [page.transactions[1]], now: now, tz: ny)
check(groups.count == 2 && groups[1].items.count == 2, "groups transactions by day, newest first")

let tonight = SnoozeOption.tonight.date(from: now, tz: ny)  // 10 am New York
check(isoString(tonight, tz: ny) == "2026-11-19T19:00:00-05:00", "snooze tonight is 7 pm local (got \(isoString(tonight, tz: ny)))")
let late = parseISO("2026-11-20T02:30:00Z")!  // 9:30 pm New York, tonight 7 pm already passed
check(SnoozeOption.tonight.date(from: late, tz: ny) == late.addingTimeInterval(3600), "snooze tonight after 7 pm falls back to an hour")
check(isoString(SnoozeOption.tomorrow.date(from: now, tz: ny), tz: ny) == "2026-11-20T09:00:00-05:00", "snooze tomorrow is 9 am local")
check(SnoozeOption.oneHour.date(from: now, tz: ny) == now.addingTimeInterval(3600), "snooze one hour")

var dateOnly = DateComponents(); dateOnly.year = 2026; dateOnly.month = 11; dateOnly.day = 25
check(reminderDue(dateOnly, tz: ny) == "2026-11-25", "reminder date only")
var timed = dateOnly; timed.hour = 9; timed.minute = 30
check(reminderDue(timed, tz: ny) == "2026-11-25T09:30:00-05:00", "reminder with time has an offset (got \(reminderDue(timed, tz: ny) ?? "nil"))")
check(reminderDue(nil, tz: ny) == nil, "reminder with no due date")

// calendar agenda
let wk = weekDays(from: now, tz: ny)
check(wk.count == 7 && wk[0] == "2026-11-19" && wk[6] == "2026-11-25", "week strip starts today and runs seven days (got \(wk.first ?? "") to \(wk.last ?? ""))")
check(localDay("2026-12-05T04:59:59Z", tz: ny) == "2026-12-04", "date only due belongs to the local day before its UTC date")
let evs = [EventItem(id: 1, source: "manual", title: "Class", start: "2026-11-19T16:00:00Z", end: "2026-11-19T17:15:00Z", allDay: false),
           EventItem(id: 2, source: "manual", title: "Holiday", start: "2026-11-19T05:00:00Z", end: "2026-11-20T05:00:00Z", allDay: true),
           EventItem(id: 3, source: "manual", title: "Dinner", start: "2026-11-19T23:30:00Z", end: "2026-11-20T00:30:00Z", allDay: false)]
let tks = [RankedTask(id: 4, rank: 1, title: "OA", dueAt: "2026-11-19T20:00:00Z", source: "obsidian", reasons: [], atRisk: false, needsReview: false),
           RankedTask(id: 9, rank: 2, title: "Project", dueAt: "2026-11-20T04:59:59Z", source: "icollege", reasons: [], atRisk: false, needsReview: false),
           RankedTask(id: 7, rank: 3, title: "Other day", dueAt: "2026-11-22T20:00:00Z", source: "obsidian", reasons: [], atRisk: false, needsReview: false)]
let ag = buildAgenda(day: "2026-11-19", events: evs, tasks: tks, firstTaskId: 4, tz: ny)
check(ag.allDay.map { $0.title } == ["Holiday", "Project"], "all day holds all day events and date only tasks (got \(ag.allDay.map { $0.title }))")
check(ag.morning.map { $0.title } == ["Class"] && ag.morning[0].timeText == "11:00 am to 12:15 pm", "morning event with a time range (got \(ag.morning.map { $0.timeText }))")
check(ag.afternoon.map { $0.title } == ["OA"] && ag.afternoon[0].isTask && ag.afternoon[0].isFirst, "afternoon task is marked first")
check(ag.evening.map { $0.title } == ["Dinner"], "evening event")
check(!ag.allDay.contains { $0.title == "Other day" } && !ag.afternoon.contains { $0.title == "Other day" }, "tasks from another day are left out")
check(buildAgenda(day: "2026-11-21", events: [], tasks: tks, firstTaskId: nil, tz: ny).isEmpty, "empty day is empty")

// digest
let digestJSON = """
{"date":"2026-11-19","generated_at":"2026-11-19T21:00:00Z","mantra":"Keep pushing.","vision":"FAANG next summer.",
 "why":{"date":"2026-11-18","text":"Because I am tired of almost."},
 "deadlines":[{"id":4,"title":"OA","due_at":"2026-12-02T22:17:00Z","due_local":"Wed Dec 2 at 5:17 PM"}],
 "identity":["I'm a Googler.","Fear is not real."],"plan":{"logged":true,"items":[{"text":"Do the lab (2 pm)","done":false}]},
 "overflow":3,"overflow_after":"Thu Nov 26","notes":["google calendar is out of date"]}
"""
let dg = try! makeDecoder().decode(Digest.self, from: Data(digestJSON.utf8))
check(dg.deadlines[0].dueLocal == "Wed Dec 2 at 5:17 PM" && dg.overflow == 3 && dg.why?.date == "2026-11-18", "decodes the digest")
check(dg.identity == ["I'm a Googler.", "Fear is not real."] && dg.plan?.items[0].text == "Do the lab (2 pm)" && dg.overflowAfter == "Thu Nov 26", "decodes identity, plan and overflow date")
let bare = """
{"date":"2026-11-19","generated_at":null,"mantra":null,"vision":null,"why":null,"deadlines":[],"overflow":0,"notes":[]}
"""
let dg2 = try! makeDecoder().decode(Digest.self, from: Data(bare.utf8))
check(dg2.mantra == nil && dg2.why == nil && dg2.deadlines.isEmpty, "decodes an empty digest with null lines")
check(dg2.identity == nil && dg2.plan == nil, "an older agent without the new fields still decodes")

// money
check(dollars(286100) == "$2,861" && dollars(0) == "$0" && dollars(-5000) == "-$50" && dollars(99) == "$1", "whole dollar formatting (got \(dollars(286100)), \(dollars(-5000)), \(dollars(99)))")
check(monthShort("2026-11") == "nov" && monthLong("2026-02") == "february" && monthShort("") == "", "month names")
check(categoryLabel("FOOD_AND_DRINK") == "food & dining" && categoryLabel("MEDICAL") == "medical" && categoryLabel("TOTAL") == "all spending", "category labels")
check(centsFromDisplay("+2100.00") == 210000 && centsFromDisplay("12.50") == 1250 && centsFromDisplay("4.5") == 450 && centsFromDisplay("7") == 700, "display amount back to cents")
let acc: [BankAccountInfo] = [
    BankAccountInfo(id: 1, itemId: 1, bank: "Chase", nickname: "Checking", mask: "0001", enabled: true, kind: "depository", subtype: "checking", balanceCents: 100000),
    BankAccountInfo(id: 2, itemId: 1, bank: "Chase", nickname: "Card", mask: "0002", enabled: true, kind: "credit", subtype: "credit card", balanceCents: 30000),
    BankAccountInfo(id: 3, itemId: 2, bank: "Fidelity", nickname: "Brokerage", mask: "0003", enabled: true, kind: "investment", subtype: "brokerage", balanceCents: 500000),
    BankAccountInfo(id: 4, itemId: 2, bank: "Fidelity", nickname: "Off", mask: "0004", enabled: false, kind: "depository", subtype: "savings", balanceCents: 999900)]
let gb = groupBanks(acc)
check(gb.count == 2 && gb[0].bank == "Chase" && gb[0].totalCents == 70000, "bank total is assets minus what is owed (got \(gb[0].totalCents))")
check(gb[1].totalCents == 500000, "a turned off account does not count toward the bank total")
check(accountKindLabel(acc[1]) == "credit card" && accountKindLabel(acc[2]) == "brokerage" && isOwed(acc[1]) && !isOwed(acc[0]), "account kind labels and owed")
check(goalProgress(spent: 250, limit: 500).fraction == 0.5 && !goalProgress(spent: 250, limit: 500).over, "goal halfway")
check(goalProgress(spent: 900, limit: 500).fraction == 1 && goalProgress(spent: 900, limit: 500).over, "goal over reads full and over")
check(goalProgress(spent: 10, limit: 0).fraction == 0, "goal with no limit")
let sumJSON = """
{"months":[{"month":"2026-10","income_cents":184500,"spend_cents":264900},{"month":"2026-11","income_cents":12400,"spend_cents":286100}],
 "this_month":{"month":"2026-11","income_cents":12400,"spend_cents":286100,"net_cents":-273700},
 "categories":[{"category":"FOOD_AND_DRINK","spend_cents":36000}],
 "holdings":{"cash_cents":24200,"savings_cents":280200,"invested_cents":137000,"credit_owed_cents":21400,"loans_owed_cents":0,"net_cents":420000},
 "daily":[{"date":"2026-11-01","cumulative_spend_cents":286100}]}
"""
let ms = try! makeDecoder().decode(MoneySummary.self, from: Data(sumJSON.utf8))
check(ms.months.count == 2 && ms.thisMonth.netCents == -273700 && ms.holdings.investedCents == 137000, "decodes the money summary")
let bg = try! makeDecoder().decode([BudgetGoal].self, from: Data(#"[{"category":"TOTAL","limit_cents":300000,"spent_cents":286100}]"#.utf8))
check(bg[0].limitCents == 300000 && bg[0].id == "TOTAL", "decodes budget goals")
let oldBank = try! makeDecoder().decode(Banks.self, from: Data(#"{"chip":"banks: all","accounts":[{"id":1,"item_id":1,"bank":"B","nickname":"N","mask":"1","enabled":true}]}"#.utf8))
check(oldBank.accounts[0].balanceCents == nil && oldBank.accounts[0].kind == nil, "an older agent without balances still decodes")
let newBank = try! makeDecoder().decode(Banks.self, from: Data(#"{"chip":"banks: all","accounts":[{"id":1,"item_id":1,"bank":"B","nickname":"N","mask":"1","enabled":true,"kind":"credit","subtype":"credit card","balance_cents":30000}]}"#.utf8))
check(newBank.accounts[0].balanceCents == 30000 && newBank.accounts[0].kind == "credit", "decodes balances and kinds")

// settings and warnings
check(normalizedAddress(" 100.1.2.3:8000/ ") == "http://100.1.2.3:8000", "address gets a scheme and loses the trailing slash")
check(normalizedAddress("https://mac.ts.net") == "https://mac.ts.net" && normalizedAddress("") == "", "a full address is left alone")
check(warningLine(Warning(code: "SOURCE_STALE", source: "google_calendar", detail: nil)) == "google calendar is out of date", "stale warning in words")
check(warningLine(Warning(code: "LLM_BUDGET_EXHAUSTED", source: nil, detail: "Daily token budget reached")) == "daily token budget reached", "other warnings are lowercase detail")
check(warningLine(Warning(code: "SOME_NEW_CODE", source: nil, detail: nil)) == "some new code", "an unknown code with no detail reads as words")

// follow through (spec 18)
check(blockLine(TimeBlock(start: "2026-11-19T19:00:00Z", end: "2026-11-19T21:00:00Z"), tz: ny) == "deep work, 2:00 to 4:00 pm", "block line drops the repeated pm (got \(blockLine(TimeBlock(start: "2026-11-19T19:00:00Z", end: "2026-11-19T21:00:00Z"), tz: ny)))")
check(blockLine(TimeBlock(start: "2026-11-19T16:00:00Z", end: "2026-11-19T18:00:00Z"), tz: ny) == "deep work, 11:00 am to 1:00 pm", "block line keeps am when it crosses noon")
check(blockLine(nil, tz: ny) == "", "no block, no line")
check(!checkinDue(parseISO("2026-11-20T01:59:00Z")!, answered: false, tz: ny) && checkinDue(parseISO("2026-11-20T02:00:00Z")!, answered: false, tz: ny), "check-in shows from 9 pm")
check(!checkinDue(parseISO("2026-11-20T03:00:00Z")!, answered: true, tz: ny), "an answered check-in stays hidden")
check(sayDoLine(SayDo(kept: 9, of: 11)) == "kept your word 9 of 11 days" && sayDoLine(SayDo(kept: 0, of: 0)) == "" && sayDoLine(SayDo(kept: 1, of: 1)) == "kept your word 1 of 1 day", "say do line")
let reps = GoalItem(id: 1, name: "leetcode", kind: "input", unit: "problems", target: 2, current: nil, today: 1, last7: [0,1,1,0,0,2,1], hit7: 1, missedTwice: false, total30: 9)
check(repsLine(reps) == "1 of 2 problems", "reps line")
check(identityLine(["a", "b"], turn: 3) == "b" && identityLine(nil, turn: 0) == nil && identityLine([], turn: 1) == nil, "identity line rotates")
let roth = GoalItem(id: 2, name: "Roth IRA", kind: "outcome", unit: "dollars", target: 7500, current: 1450, today: nil, last7: nil, hit7: nil, missedTwice: nil, total30: nil)
check(abs(outcomeFraction(roth) - 0.1933) < 0.001, "outcome fraction")
let ck = try! makeDecoder().decode(CheckinDay.self, from: Data(#"{"date":"2026-11-19","today":{"obstacle":"scrolling","if_then":null,"top_task_title":null,"did_top":null,"why_not":null,"let_go":null},"yesterday":{"top_task_title":"OA","did_top":false,"why_not":"slept in"},"say_do":{"kept":3,"of":4}}"#.utf8))
check(ck.today.obstacle == "scrolling" && ck.yesterday.didTop == false && ck.sayDo.of == 4, "decodes the check-in")
let gl = try! makeDecoder().decode([GoalItem].self, from: Data(#"[{"id":1,"name":"lc","kind":"input","unit":"","target":1,"today":0,"last7":[0,0,0,0,0,0,0],"hit7":0,"missed_twice":true,"total30":0},{"id":2,"name":"Roth","kind":"outcome","unit":"dollars","target":7500,"current":1450}]"#.utf8))
check(gl[0].missedTwice == true && gl[1].current == 1450 && !gl[1].isInput, "decodes both goal kinds")
let td = try! makeDecoder().decode(Today.self, from: Data(todayJSON.utf8))
check(td.doneToday == nil && td.topTask?.suggestedBlock == nil, "an older /today without done_today still decodes")

// agent screen (spec 19)
check(AskContext.all.sources == ["vault", "calendar", "money"] && AskContext.notes.sources == ["vault"] && AskContext.tasks.sources == ["calendar"], "context chip maps to what ask may read")
check(noteName("career/school/os-lecture-notes.md") == "os lecture notes" && noteName("a_b") == "a b", "note names for sources")
check(courseLabel("OPERATING SYSTEMS") == "operating systems" && courseLabel(String(repeating: "A", count: 40)).count == 28, "course chip label")
let ar = try! makeDecoder().decode(AskReply.self, from: Data(#"{"answer":"x","sources":[{"path":"a.md","heading":"H","excerpt":"e"}],"used_llm":true,"route":"vault"}"#.utf8))
check(ar.usedLlm && ar.sources[0].id == "a.md#H", "decodes an ask reply")
let cs = try! makeDecoder().decode([Course].self, from: Data(#"[{"course":"OS","assignments":[{"id":1,"title":"HW 3","due_at":"2026-11-22T04:59:00+00:00"}]}]"#.utf8))
check(cs[0].assignments[0].title == "HW 3" && parseISO(cs[0].assignments[0].dueAt) != nil, "decodes courses and their due dates parse")

// homework sessions (spec 13)
let hs = try! makeDecoder().decode(HomeworkSession.self, from: Data(#"{"id":1,"title":"HW 3","site":"icollege","status":"needs_approval","reason":"clicking submit could hand in work.","steps":[{"at":"2026-11-20T15:00:00+00:00","kind":"click","summary":"clicked next on gastate.view.usg.edu"}],"approval":{"id":4,"label":"Submit","expires_at":"2026-11-20T15:10:00+00:00"},"live_view_url":"https://x","usage":{"steps":3,"input_tokens":3000,"output_tokens":150}}"#.utf8))
check(hs.approval?.label == "Submit" && hs.isActive && hs.usage.steps == 3 && hs.liveViewUrl != nil, "decodes a homework session")
let ended = try! makeDecoder().decode(HomeworkSession.self, from: Data(#"{"id":1,"title":"HW 3","site":"icollege","status":"ended","reason":null,"steps":[],"approval":null,"live_view_url":null,"usage":{"steps":0,"input_tokens":0,"output_tokens":0}}"#.utf8))
check(!ended.isActive && ended.liveViewUrl == nil && sessionStatusLine("takeover") == "you have control", "an ended session has no live view")

// money overview redesign
let dailyMs = try! makeDecoder().decode(MoneySummary.self, from: Data(#"{"months":[{"month":"2026-11","income_cents":100,"spend_cents":50}],"this_month":{"month":"2026-11","income_cents":100,"spend_cents":50,"net_cents":50},"categories":[],"holdings":{"cash_cents":0,"savings_cents":0,"invested_cents":0,"credit_owed_cents":0,"loans_owed_cents":0,"net_cents":0},"daily":[{"date":"2026-11-01","cumulative_spend_cents":0},{"date":"2026-11-02","cumulative_spend_cents":50}]}"#.utf8))
check(dailyMs.daily.count == 2 && dailyMs.daily[1].cumulativeSpendCents == 50, "decodes money summary with the daily series")
let sixCats = [
    CategorySpend(category: "FOOD_AND_DRINK", spendCents: 500),
    CategorySpend(category: "TRANSPORTATION", spendCents: 400),
    CategorySpend(category: "GENERAL_MERCHANDISE", spendCents: 300),
    CategorySpend(category: "TRAVEL", spendCents: 200),
    CategorySpend(category: "MEDICAL", spendCents: 100),
    CategorySpend(category: "BANK_FEES", spendCents: 50),
]
let bucketed = topCategoriesWithOther(sixCats)
check(bucketed.count == 6 && bucketed.last?.category == "OTHER" && bucketed.last?.spendCents == 50, "buckets categories past the limit into OTHER")
check(topCategoriesWithOther(Array(sixCats.prefix(3))).count == 3, "fewer categories than the limit are left alone")
check(averageComparisonLine(current: 30000, others: [50000, 40000]) == "$150 below average", "below average line")
check(averageComparisonLine(current: 50000, others: [30000, 40000]) == "$150 above average", "above average line")
check(averageComparisonLine(current: 30000, others: []) == nil, "no other months means no comparison line")

// money tabs redesign
let shares = holdingShares(Holdings(cashCents: 25000, savingsCents: 50000, investedCents: 25000, creditOwedCents: 9000, loansOwedCents: 0, netCents: 91000))
check(shares.cash == 0.25 && shares.savings == 0.5 && shares.invested == 0.25, "holding shares ignore what is owed")
check(holdingShares(Holdings(cashCents: 0, savingsCents: 0, investedCents: 0, creditOwedCents: 0, loansOwedCents: 0, netCents: 0)).cash == 0, "no holdings means no shares, not a divide by zero")
check(dollarsAndCents(2340) == "$23.40" && dollarsAndCents(-6418) == "-$64.18" && dollarsAndCents(8850, signed: true) == "+$88.50" && dollarsAndCents(123456) == "$1,234.56", "dollars and cents")
let acts = [
    Txn(id: "1", date: "2026-11-23", merchant: "Chick-fil-A", amount: "11.20", direction: "out", bank: "Chase", category: "FOOD_AND_DRINK", pending: true),
    Txn(id: "2", date: "2026-11-23", merchant: "Zelle from Mom", amount: "+100.00", direction: "in", bank: "Chase", category: "INCOME", pending: false),
    Txn(id: "3", date: "2026-11-22", merchant: "Target", amount: "52.18", direction: "out", bank: "Freedom", category: "GENERAL_MERCHANDISE", pending: false),
]
check(netCents(acts) == 10000 - 1120 - 5218, "net is money in minus money out")
check(filterTxns(acts, filter: .spending).map(\.id) == ["1", "3"], "spending filter keeps money out")
check(filterTxns(acts, filter: .income).map(\.id) == ["2"], "income filter keeps money in")
check(filterTxns(acts, filter: .pending).map(\.id) == ["1"], "pending filter")
check(filterTxns(acts, filter: .all, day: "2026-11-22").map(\.id) == ["3"], "picking a day keeps only that day")
check(filterTxns(acts, filter: .income, day: "2026-11-22").isEmpty, "day and kind combine")
let ds = dailySpend([DailyPoint(date: "2026-11-01", cumulativeSpendCents: 0), DailyPoint(date: "2026-11-02", cumulativeSpendCents: 500),
                     DailyPoint(date: "2026-11-03", cumulativeSpendCents: 400), DailyPoint(date: "2026-11-04", cumulativeSpendCents: 1000)])
check(ds.map(\.cents) == [0, 500, 0, 600], "daily spend from the running total, refund day reads 0")
check(leadingBlanks("2026-11-01") == 6 && leadingBlanks("2026-12-01") == 1 && leadingBlanks("2026-06-01") == 0, "monday first calendar offset")
check(shortDay("2026-11-04") == "nov 4", "short day")
let pd = plainDate("2026-11-14")!
check(Calendar(identifier: .gregorian).dateComponents(in: TimeZone(identifier: "UTC")!, from: pd).day == 14, "plain date parses a bare day")
check(plainDate("2026-11") != nil && Calendar(identifier: .gregorian).dateComponents(in: TimeZone(identifier: "UTC")!, from: plainDate("2026-11")!).day == 1, "plain date treats a month key as its first day")
let rec = try! makeDecoder().decode(Recurring.self, from: Data(#"{"items":[{"merchant":"Netflix","amount_cents":1549,"category":"ENTERTAINMENT","last_date":"2026-11-03","next_date":"2026-12-03","paid_this_month":true}],"monthly_cents":1549}"#.utf8))
check(rec.items[0].nextDate == "2026-12-03" && rec.items[0].paidThisMonth && rec.monthlyCents == 1549, "decodes recurring")
check(categoryIcon("FOOD_AND_DRINK") == "line.food" && categoryIcon(nil) == "circle.dashed", "category icons")

check(streamPrefix("start the **physics retake** tonight", words: 2) == "start the" + " ", "types in by word")
check(streamPrefix("start the **physics retake** tonight", words: 3) == "start the **physics**", "closes half typed bold")
check(streamPrefix("a b", words: 9) == "a b" && wordCount("a\nb  c") == 3, "full reply once every word is in")
check(noteFolder("career/school/physics-test2-100.md") == "school" && noteFolder("root.md") == "", "note folder")
let day = Date(timeIntervalSince1970: 1_795_000_000), cal = Calendar(identifier: .gregorian)
check(chatGroup(day, now: day, calendar: cal) == "today" && chatGroup(day, now: day + 86_400, calendar: cal) == "yesterday"
      && chatGroup(day, now: day + 5 * 86_400, calendar: cal) == "previous 7 days" && chatGroup(day, now: day + 90 * 86_400, calendar: cal) == "older", "chat day groups")
check(nextStreak(last: "d2", today: "d3", yesterday: "d2", count: 4) == 5 && nextStreak(last: "d3", today: "d3", yesterday: "d2", count: 5) == 5
      && nextStreak(last: "d1", today: "d3", yesterday: "d2", count: 9) == 1 && nextStreak(last: nil, today: "d3", yesterday: "d2", count: 0) == 1, "streak counts days in a row")
check(liveStreak(last: "d1", today: "d3", yesterday: "d2", count: 9) == 0 && liveStreak(last: "d2", today: "d3", yesterday: "d2", count: 9) == 9, "missed day shows no streak")
check(streakTier(2) == 0 && streakTier(3) == 1 && streakTier(7) == 2 && streakTier(14) == 3 && streakTier(30) == 4, "streak tiers")
check(monthlyNeedCents(remaining: 60_000, daysLeft: 122) == 15_000 && monthlyNeedCents(remaining: 5_050, daysLeft: 10) == 5_100
      && monthlyNeedCents(remaining: -10, daysLeft: 30) == 0, "monthly need to hit a goal")
check(onTrack(fraction: 0.5, elapsed: 0.4) && !onTrack(fraction: 0.2, elapsed: 0.6) && onTrack(fraction: 0, elapsed: -1), "goal on track")
check(brandMark("SPOTIFY USA") == "brand-spotify" && brandMark("Shell Oil 123") == "brand-shell" && brandMark("Kroger") == nil && brandMark("Supabase") == "brand-supabase", "brand marks")
let nyc = TimeZone(identifier: "America/New_York")!
let noon = parseISO("2026-12-01T17:00:00Z")!
check(shortWhen("2026-12-03T14:30:00Z", now: noon, tz: nyc) == "thu 9:30 am" && shortWhen("2026-12-02T04:59:00Z", now: noon, tz: nyc) == "today 11:59 pm", "short when")
check(blockSpan(TimeBlock(start: "2026-12-01T19:00:00Z", end: "2026-12-01T21:00:00Z"), tz: nyc) == "2 to 4 pm"
      && blockSpan(TimeBlock(start: "2026-12-01T16:00:00Z", end: "2026-12-01T18:30:00Z"), tz: nyc) == "11 am to 1:30 pm", "block span")
check(durationLabel(7200) == "2h" && durationLabel(4800) == "1h 20" && durationLabel(2700) == "45m", "duration label")
var gcal = Calendar(identifier: .gregorian); gcal.timeZone = nyc
let mw = mondayWeek(noon, calendar: gcal)
check(mw.count == 7 && gcal.component(.weekday, from: mw[0]) == 2 && gcal.component(.day, from: mw[0]) == 30 && gcal.component(.day, from: mw[1]) == 1, "monday first week")
let grid = monthGrid(noon, calendar: gcal)
check(grid.count == 35 && grid[0] == nil && gcal.component(.day, from: grid[1]!) == 1 && grid.compactMap { $0 }.count == 31, "december grid starts on tuesday")
let split = periodSplit([10, 30, 30, 60, 100, 150], days: 3)
check(split.now == [30, 70, 120] && split.before == [10, 30, 30], "splits now from the period before")
check(periodSplit([5, 9], days: 3).before.isEmpty && periodSplit([5, 9], days: 3).now == [5, 9], "short series has no before")
let jan1 = parseISO("2026-01-01T12:00:00Z")!, jul2 = parseISO("2026-07-02T12:00:00Z")!, dec31 = parseISO("2026-12-31T12:00:00Z")!
let pace = goalPace(current: 100_000, target: 730_000, start: jan1, due: dec31, now: jul2)!
check(abs(pace.elapsed - 0.5) < 0.01 && abs(pace.underCents - 265_000) < 2_500, "goal pace")
check(goalPace(current: 900_000, target: 730_000, start: jan1, due: dec31, now: jul2)!.underCents == 0 && goalPace(current: 0, target: 1, start: nil, due: dec31) == nil, "goal pace ahead or unknown")

// quick add: wednesday dec 2 2026, 10 am new york
let qtz = TimeZone(identifier: "America/New_York")!
var qcal = Calendar(identifier: .gregorian); qcal.timeZone = qtz
let qnow = qcal.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 10))!
func qparts(_ d: Date?) -> [Int] { d.map { let c = qcal.dateComponents([.month, .day, .hour, .minute], from: $0); return [c.month!, c.day!, c.hour!, c.minute!] } ?? [] }
let q1 = parseQuickAdd("physics hw 9 due thu 11:59", now: qnow, tz: qtz)
check(q1.kind == "task" && q1.title == "physics hw 9" && q1.hasTime && qparts(q1.date) == [12, 3, 23, 59], "quick add task due thu 11:59 pm")
let q2 = parseQuickAdd("meeting with liz tomorrow at 3pm", now: qnow, tz: qtz)
check(q2.kind == "event" && q2.title == "meeting with liz" && qparts(q2.date) == [12, 3, 15, 0], "quick add event tomorrow 3pm, got \(q2.title) \(qparts(q2.date))")
let q3 = parseQuickAdd("buy groceries", now: qnow, tz: qtz)
check(q3.kind == "task" && q3.title == "buy groceries" && q3.date == nil && !q3.hasTime, "quick add with no date")
let q4 = parseQuickAdd("essay due dec 9", now: qnow, tz: qtz)
check(parseQuickAdd("work on essay tomorrow", now: qnow, tz: qtz).title == "work on essay", "quick add keeps words like on")
check(q4.title == "essay" && !q4.hasTime && qparts(q4.date).prefix(2) == [12, 9], "quick add day only")

// reconnect google (spec 22): RFC 7636 appendix B test vector
check(pkceChallenge("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk") == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM", "pkce challenge")
check(googleScheme("123-abc.apps.googleusercontent.com") == "com.googleusercontent.apps.123-abc", "google redirect scheme")
let gurl = googleAuthURL(clientId: "123-abc.apps.googleusercontent.com", scopes: ["a", "b"], challenge: "X", state: "S")!.absoluteString
check(gurl.contains("redirect_uri=com.googleusercontent.apps.123-abc:/oauth2redirect") && gurl.contains("code_challenge_method=S256") && gurl.contains("scope=a%20b"), "google auth url")
let cb = URL(string: "com.googleusercontent.apps.123-abc:/oauth2redirect?state=S&code=4/abc")!
check(oauthCode(cb, state: "S") == "4/abc" && oauthCode(cb, state: "other") == nil, "oauth code needs the same state")

print(failures == 0 ? "all checks passed" : "\(failures) check(s) failed")
exit(failures == 0 ? 0 : 1)
