# Spec 23: income vs spend, frequent spend, largest purchases (approved by John 2026-12-02)

From the HTML preview John approved, modeled on Rocket Money's Spending screen. All three follow the overview's 7d, 30d, 3m, all toggle.

## Acceptance criteria
* AC23.1 `GET /money/flow?days=` returns periods for income vs spend: 7 is the last 6 seven day windows ending today, 30 the last 6 calendar months, 90 the last 4 calendar quarters, 0 every calendar year with data. Oldest first, the current period last.
* AC23.2 Each period has its income (INCOME category, money in), its spend (same rules as the monthly totals: transfers and card payments never count, a refund takes spending back), its top income sources, and its spend by category, biggest first.
* AC23.3 `frequent` is the merchants charged 2 or more times in the range, most often first, at most 4, with count, total and average. `largest` is the 3 biggest charges in the range. Internal moves never appear in either.
* AC23.4 The app shows each period in its own box with the current one outlined, taps pick a period, income opens its sources, total spend opens its categories with a share, and net has an info line.
